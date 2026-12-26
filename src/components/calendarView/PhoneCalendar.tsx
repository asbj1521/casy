import NativeCalendars from "@/components/calendarView/NativeCalendars";
import NativeEvents from "@/components/myEvents/phone/NativeEvents";
import NativePlan from "@/components/planFromCalendar/NativePlan";
import NativeTell from "@/components/tellCasy/NativeTell";
import NativeTrip from "@/components/trips/NativeTrip";
import NativeProfile from "@/components/profile/NativeProfile";
import { useNativeScreen } from "@/hooks/useNativeScreen";
import { CASY_CALENDAR } from "@/lib/homeVotes";
import { useNativeHome } from "@/components/calendarView/useNativeHome";
import { useAppLeaves } from "@/components/calendarView/useAppLeaves";
import {
  lazy,
  Suspense,
  useCallback,
  useEffect,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
  useSyncExternalStore,
} from "react";
import { Link, useLocation, useNavigate } from "react-router-dom";
import { useReducedMotion } from "framer-motion";
import { useQuery } from "@tanstack/react-query";

import type { BlindDate } from "@/api/blindDates";
import { invitationsQuery } from "@/api/groups";
import BlindPill from "@/components/blind/BlindPill";
import AgreedCard from "@/components/calendarView/AgreedCard";
import { readTourSeen, rememberTourSeen, unsortedCalendars } from "@/lib/calendarTour";
import CalendarsSheet from "@/components/calendarView/CalendarsSheet";
import HomeNextStep from "@/components/calendarView/HomeNextStep";
import DayView from "@/components/calendarView/dayView/DayView";
import { useDayCalendar } from "@/components/calendarView/dayView/useDayCalendar";
import { useDaySpan } from "@/components/calendarView/dayView/useDaySpan";
import HomeBar from "@/components/calendarView/HomeBar";
import HomeToolbar from "@/components/calendarView/HomeToolbar";
import HomeVote, { type VoteView } from "@/components/calendarView/HomeVote";
import { useHomeVotes } from "@/components/calendarView/useHomeVotes";
import VotePill from "@/components/calendarView/VotePill";
import AiConsentPrompt from "@/components/ai/AiConsentPrompt";
import CopiedInvite from "@/components/invite/CopiedInvite";
import PhoneCalendarAccess from "@/components/calendarView/PhoneCalendarAccess";
import TopNav from "@/components/TopNav";
import DanishTimeNote from "@/components/time/DanishTimeNote";
import Celebration from "@/components/swipe/Celebration";
import MonthView, { type MonthViewHandle } from "@/components/swipe/MonthView";
import { ZOOM } from "@/components/swipe/morph";
import Notice from "@/components/ui/Notice";
import { useSignedInUser } from "@/context/auth";
import { useEventsBadge } from "@/hooks/useEventsBadge";
import { useAiAllowed } from "@/hooks/useAiAllowed";
import { useCalendarsHome } from "@/hooks/useCalendarsHome";
import { useFillViewport } from "@/hooks/useFillViewport";
import { useGlassTop } from "@/hooks/useGlassTop";
import { useMyCalendarView } from "@/hooks/useMyCalendarView";
import { useStatusTap } from "@/hooks/useStatusTap";
import { askForReview } from "@/lib/appReview";
import { useLabelledEvents } from "@/hooks/useEventLabels";
import { usePhoneImport } from "@/hooks/usePhoneImport";
import { useBlindDates } from "@/hooks/useBlindDates";
import { useFriendsNews } from "@/hooks/useFriendsNews";
import { tripReveal, useGuessStep, useTrips } from "@/hooks/useTrips";
import { eventTitle } from "@/i18n/eventTitle";
import type { VoteEvent } from "@/lib/vote";
import { useLang, useT } from "@/i18n/lang";
import { dayParam, parseDayParam } from "@/lib/dayView";
import { capitalize, monthName } from "@/lib/format";
import { useHomeBarFlight } from "@/lib/homeBar";
import { APP_CALENDAR_MONTHS } from "@/lib/eventSearch";
import type { PlanStart } from "@/hooks/usePlanning";
import { isNativeApp } from "@/lib/nativeApp";
import { askForPush, onPushAskOpenChange, pushAskOpen } from "@/lib/pushAsk";
import { BLIND_JOIN } from "@/lib/blindDates";
import { onVotesAwayChange, votesAway } from "@/lib/voteLater";
import {
  isPending,
  markOn,
  revealDay,
  tripBars,
  tripMarks,
  withoutTripsInCalendar,
  type TripMark,
} from "@/lib/tripView";
import { APP_TIME_ZONE, startOfDay } from "@/lib/zone";
import { HOLIDAY_CALENDAR_ID } from "@/lib/calendarOverview";
import { useOnceTrue } from "@/hooks/useOnceTrue";

// Sheets fetched the first time they open (#157).
const TellCasySheet = lazy(() => import("@/components/tellCasy/TellCasySheet"));
const TripSheet = lazy(() => import("@/components/trips/TripSheet"));
const FriendsNews = lazy(() => import("@/components/groups/FriendsNews"));
const BlindSheet = lazy(() => import("@/components/blind/BlindSheet"));
// The home page's sheets (#169). Each is put on the page, closed, ahead of
// its first press (see below): a lazy component waits for its code on its
// first render, and React then holds back what it shows by up to 300 ms,
// which would leave the press with nothing to grow out of the button.
const EventsSheet = lazy(() => import("@/components/myEvents/phone/EventsSheet"));
const ProfileSheet = lazy(() => import("@/components/profile/ProfileSheet"));

const TZ = APP_TIME_ZONE;

/** The little room the app's pages leave under the clock (PhoneHeader's h-2). */
const APP_TOP_GAP = "0.5rem";

// Planning from here (#126) brings the whole scheduler with it: put on the
// page only once a finger touches Planlæg.
const PlanFromCalendar = lazy(() => import("@/components/planFromCalendar/PlanFromCalendar"));

/**
 * The phone's home page (#169), My calendar: your busy time as Apple
 * Calendar's month view, the same one the swipe screen opens, so it reads as
 * the calendar already on the phone. It fills the screen under the header and
 * scrolls month by month inside itself, with Aftaler, Planlæg and the profile
 * floating along the bottom (HomeBar). A tap on a day zooms into it, drawn as
 * Apple's day view (DayView, #176, in the address as `?day=`);
 * "Kalendere" opens the list of calendars (what counts, its category and how
 * much it matters) in a sheet, instead of leaving it under the month.
 */
/** How long after the home page opens its small sheets are fetched. */
const SHEETS_AFTER_MS = 1500;

/** Blind date's three knocks (index.css, `blind-`). */
const KNOCKS_MS = 15_000;

/** "Not now" on the import card (#132), kept until the app is opened again. */
/** How long after a date flies into the calendar the App Store's rating is asked for (#256). */
const REVIEW_AFTER_MS = 1600;
/** The same after the app's own flight has landed: a moment for the confetti. */
const LANDED_REVIEW_MS = 600;

const phoneImportPutAway = { done: false };
/**
 * The month is seen first; the question about the phone's calendar comes after
 * (#147), once the month has been bare this long: never rising the moment
 * another sheet has shrunk away, which reads as one animation running twice (#230).
 */
const IMPORT_ASK_AFTER_MS = 3000;

export default function PhoneCalendar() {
  const t = useT();
  const { lang } = useLang();
  const words = t.calendarView;
  const calendarsHome = useCalendarsHome();
  // In the app the months scroll under the clock too (the header's glass).
  useGlassTop();
  // Scrolled past the months searched, in the app (#231).
  const [further, setFurther] = useState(false);
  const {
    calendar,
    calendars,
    calendarById,
    entries,
    connectedCount,
    setCalendarsVisible,
    visibilityError,
  } = useMyCalendarView(further);
  // The app offers to import the phone's calendar until this phone is connected (#132).
  // The server's own list (the holidays the page adds aren't in it).
  const phoneImport = usePhoneImport(
    calendar.loading || calendar.error ? null : calendar.calendars,
  );
  // "Not now": until the app is opened again.
  const [importLater, setImportLater] = useState(() => phoneImportPutAway.done);
  // One thing asked at a time (#205): the import card, then the AI question,
  // then the date agreed (AgreedCard). Until the calendars are listed the app
  // can't tell whether the card comes, so the AI question waits for that too.
  const importShown = phoneImport.on && !importLater;
  const importPending = isNativeApp && calendar.loading;
  const [aiAsking, setAiAsking] = useState(false);
  // Before all of those: that people find each other by name (#334), told once.
  const friendsNews = useFriendsNews();
  // An invite copied on the way through the App Store comes first of all (#277).
  const [inviteAsking, setInviteAsking] = useState(isNativeApp);
  // Trips Casy found (#115, the app only): bars on the month, asking until answered.
  const trips = useTrips();
  // An accepted trip already in the calendar as an event is shown once, as that event.
  const marks = useMemo(
    () => withoutTripsInCalendar(tripMarks(trips.detected, lang), calendar.items),
    [trips.detected, lang, calendar.items],
  );
  // Bars of trips Casy is asking about change length with each pulse.
  const step = useGuessStep(marks.some((m) => m.kind === "question"));
  // The first time My calendar opens with something waiting, it glides there
  // (and on to the next one as each is answered); "I dag" stops it.
  const [mayReveal] = useState(() => !tripReveal.done);
  const [todayPressed, setTodayPressed] = useState(false);
  const reveal = mayReveal && !todayPressed ? revealDay(marks) : null;
  useEffect(() => {
    if (reveal !== null) tripReveal.done = true;
  }, [reveal]);
  const [tripMark, setTripMark] = useState<TripMark | null>(null);
  const [tripOpen, setTripOpen] = useState(false);
  const tripWanted = useOnceTrue(tripOpen);
  const openTrip = useCallback((mark: TripMark) => {
    setTripMark(mark);
    setTripOpen(true);
  }, []);
  // pickDay stays stable (see below), so it reads the marks through a ref.
  const marksNow = useRef(marks);
  useEffect(() => {
    marksNow.current = marks;
  }, [marks]);

  // Tell Casy (#116): what is in no calendar, for people AI is on for.
  const aiAllowed = useAiAllowed();
  const [tellOpen, setTellOpen] = useState(false);
  const tellButton = useRef<HTMLButtonElement>(null);
  // The calendars sheet is in the address (?calendars), so the back arrow
  // on "Connected calendars" returns to it, not past it to the bare month.
  const location = useLocation();
  const navigate = useNavigate();
  const params = new URLSearchParams(location.search);
  // Anything over the month in the address; `?lang=en` is none of that (#215).
  // `agreed` is the parity build's (useHomeVotes): nothing over the month.
  const overMonth = [...params.keys()].some((key) => key !== "lang" && key !== "agreed");
  const listOpen = params.has("calendars");
  // The buttons each sheet grows out of and shrinks back into (#169).
  const listButton = useRef<HTMLButtonElement>(null);
  const eventsButton = useRef<HTMLButtonElement>(null);
  const planButton = useRef<HTMLButtonElement>(null);
  const profileButton = useRef<HTMLButtonElement>(null);
  const openList = () => navigate({ search: "?calendars" }, { state: { fromMonth: true } });
  // The sheets already open as the page appears: back from one of their
  // screens (Grupper, Forbundne kalendere) or a link. Shown in place, not
  // grown out of their button again (#169); forgotten once one is closed.
  const [arrived, setArrived] = useState(() => new Set(params.keys()));
  // Back to the bare month: a step back if this page opened it, else in place.
  const closeOverlay = () => {
    if (arrived.size > 0) setArrived(new Set());
    // The steps back include the screens the Profil sheet pushed inside itself (#174).
    const state = location.state as { fromMonth?: boolean; sheetDepth?: number } | null;
    if (state?.fromMonth) navigate(-1 - (state.sheetDepth ?? 0));
    else navigate({ search: "" }, { replace: true });
  };
  // What it has been through stays on the phone; what's left is counted on Kalendere.
  const userId = useSignedInUser().id;
  const [tourSeen, setTourSeen] = useState(() => readTourSeen(userId));
  const toSort = isNativeApp ? unsortedCalendars(calendars, tourSeen).length : 0;
  const seeInTour = (calendarId: string) => {
    const seen = new Set(tourSeen).add(calendarId);
    setTourSeen(seen);
    rememberTourSeen(userId, seen);
  };
  // The app may draw Kalendere itself (#200), its screens and the tour too.
  const nativeCalendars = useNativeScreen("calendars");
  // And Tilføj til kalender.
  const nativeTell = useNativeScreen("tell");
  // And a trip's sheet.
  const nativeTrip = useNativeScreen("trip");
  // Planlæg (#126), in the address too, so the phone's back closes it.
  const planOpen = params.has("plan");
  // Planlæg stays on the page until its sheet has shrunk back into the pill
  // (#169), then goes; a new one each time it opens, as before. (Followed as
  // the address changes, React's pattern for a changed value.)
  const [plan, setPlan] = useState({ shown: planOpen, key: 0, was: planOpen });
  if (planOpen !== plan.was) {
    setPlan({
      shown: plan.shown || planOpen,
      key: planOpen ? plan.key + 1 : plan.key,
      was: planOpen,
    });
  }
  // A finger on Planlæg puts the plan on the page, closed, ready for the press.
  const [planTouched, setPlanTouched] = useState(false);
  const planClosed = useCallback(() => {
    setPlan((p) => (p.was ? p : { ...p, shown: false }));
    setPlanTouched(false);
  }, []);
  const openPlan = () => navigate({ search: "?plan" }, { state: { fromMonth: true } });
  // Blind date (#311): the question's sheet, its date kept while it slides away,
  // and started over each time it opens.
  const blindDates = useBlindDates();
  const [blind, setBlind] = useState<{ date: BlindDate | null; open: boolean; key: number }>({
    date: null,
    open: false,
    key: 0,
  });
  const askBlind = (date: BlindDate) => setBlind((b) => ({ date, open: true, key: b.key + 1 }));
  const openBlindNow = useRef<(day: number) => boolean>(() => false);
  // Planlæg's sent dates bring the buttons back, to fly into Aftaler (#169).
  const flight = useHomeBarFlight();
  // Aftaler and the profile, sheets over the home page (#169), in the address
  // too, so /events and /profile can lead here and the back of their screens
  // returns to them.
  const eventsOpen = params.has("events");
  const openEvents = () => navigate({ search: "?events" }, { state: { fromMonth: true } });
  const profileOpen = params.has("profile");
  // The app may draw the profile list itself (#198); its screens that aren't
  // native yet are still the sheet's, at `?profile=<screen>`.
  const nativeProfile = useNativeScreen("profile");
  // And Aftaler's list (#199); an event's screen is still the sheet's, at `?events=<id>`.
  const nativeEvents = useNativeScreen("events");
  // And Planlæg (#282), from the pill; a vote searched
  // again still opens the page's own, which begins with its group and dates.
  const nativePlan = useNativeScreen("plan");
  const openProfile = () => navigate({ search: "?profile" }, { state: { fromMonth: true } });
  // What pickDay (stable, below) needs to know of the votes (#172), set further down.
  const waitingNow = useRef<VoteEvent[]>([]);
  const openVoteNow = useRef<(id: string) => void>(() => {});
  // The day open in the day view (#176), from the address; kept while it
  // zooms back into the month after the address has let it go.
  const dayInAddress = parseDayParam(params.get("day"));
  const [dayShown, setDayShown] = useState(dayInAddress);
  const pushAsking = useSyncExternalStore(onPushAskOpenChange, pushAskOpen);
  // Put away for now (#241): the pill is gone until the app is opened again.
  const votesPutAway = useSyncExternalStore(onVotesAwayChange, votesAway);
  // Nothing else over the month, for the import card to come after (#230).
  const monthClear = !overMonth && dayShown === null && !pushAsking;
  const [importAskDue, setImportAskDue] = useState(false);
  useEffect(() => {
    if (!monthClear) return;
    const id = window.setTimeout(() => setImportAskDue(true), IMPORT_ASK_AFTER_MS);
    return () => {
      window.clearTimeout(id);
      setImportAskDue(false);
    };
  }, [monthClear]);
  // While a vote is answered, the day view is on its date instead (below).
  const voteId = params.get("vote");
  // The vote's card folds down while the calendar is touched (HomeVote's
  // `folded`); "‹ Oktober" takes the vote out onto the whole month (`month`),
  // its card folded along the bottom, free to look anywhere.
  const [vote, setVote] = useState<{
    id: string | null;
    day: number | null;
    view: VoteView | null;
    clear: number;
    folded: boolean;
    month: boolean;
  }>({ id: voteId, day: null, view: null, clear: 0, folded: false, month: false });
  if (vote.id !== voteId) {
    setVote({ id: voteId, day: null, view: null, clear: 0, folded: false, month: false });
  }
  const onVoteView = useCallback(
    (view: VoteView) =>
      setVote((v) => ({
        ...v,
        view,
        day: view.current ? startOfDay(view.current.start, TZ) : v.day,
      })),
    [setVote],
  );
  const onVoteClear = useCallback((clear: number) => setVote((v) => ({ ...v, clear })), [setVote]);
  const foldVote = useCallback(
    (folded: boolean) => setVote((v) => (v.folded === folded ? v : { ...v, folded })),
    [setVote],
  );
  // Unfolded, it goes back to the day view on the date being answered,
  // from the month or another day looked at meanwhile.
  const unfoldVote = useCallback(
    () =>
      setVote((v) => ({
        ...v,
        folded: false,
        month: false,
        day: v.view?.current ? startOfDay(v.view.current.start, TZ) : v.day,
      })),
    [setVote],
  );
  const voteToMonth = useCallback(
    () => setVote((v) => ({ ...v, month: true, folded: true })),
    [setVote],
  );
  const votingNow = useRef(false);
  const openDayNow = useRef<(day: number) => void>(() => {});
  // Stable, or every month of the view (memoised) would redraw on each tap.
  const pickDay = useCallback(
    (day: number) => {
      // A day of a trip waiting for an answer opens the trip, not the day.
      const mark = markOn(marksNow.current, day);
      if (mark && isPending(mark)) {
        openTrip(mark);
        return;
      }
      // A waiting vote's pencilled date starts answering it; while one is
      // answered, a day opens in the day view, the vote still on.
      const vote = waitingNow.current.find((v) =>
        v.candidates.some((c) => startOfDay(Date.parse(c.start), TZ) === day),
      );
      if (vote && !votingNow.current) {
        openVoteNow.current(vote.id);
        return;
      }
      // A blind date (#311): the question, or what is on without you. One you are on is an event.
      if (!votingNow.current && openBlindNow.current(day)) return;
      openDayNow.current(day);
    },
    [openTrip],
  );
  // The day view's day changes in place: its way back stays one step.
  const showDay = (day: number) =>
    navigate({ search: `?day=${dayParam(day)}` }, { replace: true, state: location.state });
  // Back from a vote answered to the end, the month glides to today once
  // the day view has zoomed back into it.
  const todayAfterDay = useRef(false);
  const dayClosed = useCallback(() => {
    setDayShown(null);
    if (!todayAfterDay.current) return;
    todayAfterDay.current = false;
    months.current?.glideToMonth(Date.now());
  }, []);
  // A day's cell on the month, to zoom out of and back into; brought into
  // view first when the day view closes on a day scrolled out of sight.
  const cellOf = useCallback((day: number, bring: boolean) => {
    const cell = document.querySelector<HTMLElement>(`[data-day="${day}"]`);
    if (!cell) return null;
    if (bring) cell.scrollIntoView({ block: "center" });
    const box = cell.getBoundingClientRect();
    return box.bottom > 0 && box.top < window.innerHeight ? box : null;
  }, []);

  // The month opens on today; "I dag" glides back there, as does a tap at
  // the very top of the screen in the app (#168).
  const [focus] = useState(() => startOfDay(Date.now(), TZ));
  const months = useRef<MonthViewHandle>(null);
  useStatusTap(() => months.current?.glideToTop());
  // Aftaler's and the profile's sheets are small: on the page, closed, once
  // the home page has settled (or a finger touches their button), so they
  // grow out of it at the first press (#169). Planlæg's is big: only on a touch.
  const [settled, setSettled] = useState(false);
  useEffect(() => {
    const id = window.setTimeout(() => setSettled(true), SHEETS_AFTER_MS);
    return () => window.clearTimeout(id);
  }, []);
  const touched = useMemo(
    () => ({
      events: () => setSettled(true),
      plan: () => setPlanTouched(true),
      profile: () => setSettled(true),
    }),
    [],
  );

  // Casy's own events on the month (#172): the waiting votes' dates
  // pencilled in, the decided ones as chips, a date just agreed flying in.
  // Nothing over the month: settled, no sheet, no open day. Only then is
  // something asked (#205), one thing at a time.
  const bare = settled && !overMonth && dayShown === null;
  // The app's own home page says an agreed date itself (#282).
  const nativeHome = useNativeScreen("home");
  // Its buttons open the app's own sheets (#202): what those leave to the page.
  useAppLeaves(nativeHome);
  const homeVotes = useHomeVotes({
    calendar,
    months,
    idle: bare && !importShown && !aiAsking && !friendsNews.due && !nativeHome,
  });
  // A blind date you haven't answered knocks three times once the month is
  // in sight, its day and the pill together, then rests until you come back.
  const unanswered = blindDates.unanswered;
  const [knocks, setKnocks] = useState<"waiting" | "knocking" | "over">("waiting");
  if (knocks === "waiting" && bare && unanswered) setKnocks("knocking");
  useEffect(() => {
    if (knocks !== "knocking") return;
    const id = window.setTimeout(() => setKnocks("over"), KNOCKS_MS);
    return () => window.clearTimeout(id);
  }, [knocks]);
  useEffect(() => {
    openBlindNow.current = (day) => {
      const date = blindDates.onDay.get(day);
      if (!date) return false;
      if (date.state === "asking") askBlind(date);
      else navigate({ search: `?events=${BLIND_JOIN}${date.id}` }, { state: { fromMonth: true } });
      return true;
    };
  });
  const voteEvent = homeVotes.voteById(voteId);
  const voteOpen = voteEvent !== null;
  // From the day view, a step more to go back past (closeOverlay's `sheetDepth`).
  const openVote = (id: string) =>
    navigate(
      { search: `?vote=${id}` },
      {
        state: {
          fromMonth: true,
          sheetDepth:
            dayInAddress !== null && (location.state as { fromMonth?: boolean } | null)?.fromMonth
              ? 1
              : 0,
        },
      },
    );
  // The day view shows the day in the address, or the date being answered
  // (#176); until the vote has said which, the day already open.
  const dayTarget = voteOpen ? (vote.month ? null : (vote.day ?? dayShown)) : dayInAddress;
  if (dayTarget !== null && dayTarget !== dayShown) setDayShown(dayTarget);
  const dayOpen = dayTarget !== null;
  // HomeVote's callbacks stay the same from render to render, so its timers
  // and effects aren't started over by the page drawing again. Færdig, or
  // every date answered: back to the month, gliding to today, where a date
  // the vote settled is then said.
  const closeNow = useRef(closeOverlay);
  useEffect(() => {
    closeNow.current = () => {
      // On the month already, it glides now; else once the day view is closed.
      if (dayShown === null) months.current?.glideToMonth(Date.now());
      else todayAfterDay.current = true;
      closeOverlay();
    };
  });
  const closeVote = useCallback(() => closeNow.current(), []);
  const month = useMemo(
    () => ({
      ...calendar,
      colorOf: homeVotes.colorOf,
      items: [
        ...homeVotes.items,
        ...(marks.length === 0 ? [] : tripBars(marks, t.trips, step)),
        ...calendar.items,
      ],
    }),
    [calendar, homeVotes.colorOf, homeVotes.items, marks, t, step],
  );
  // A pencilled date of a waiting vote opens the vote, not the day (pickDay).
  useEffect(() => {
    waitingNow.current = homeVotes.waiting;
  });
  useEffect(() => {
    openVoteNow.current = openVote;
    votingNow.current = voteOpen;
    openDayNow.current = voteOpen
      ? (day) => setVote((v) => ({ ...v, day, month: false }))
      : (day) => navigate({ search: `?day=${dayParam(day)}` }, { state: { fromMonth: true } });
  });
  // Answering on the month: it glides to each date's day above the card.
  const voteAt = vote.view?.current?.start ?? null;
  useEffect(() => {
    if (!voteOpen || !vote.month || voteAt === null) return;
    months.current?.glideToDay(startOfDay(voteAt, TZ), vote.clear);
    // Only as the date being answered changes.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [voteAt]);
  // The day view's calendar: yours, and Casy's own events beside it.
  const dayCalendar = useDayCalendar({
    month,
    casyOn: homeVotes.onDay,
    waiting: homeVotes.waiting,
    voting: voteEvent && { event: voteEvent, view: vote.view },
    marks,
    onEvents: openEvents,
    onVote: openVote,
    onTrip: openTrip,
  });

  // The month takes whatever the screen has left under the toolbar.
  const box = useRef<HTMLElement>(null);
  const height = useFillViewport(box);

  // The toolbar's place, and the day view's frame under it: on the website
  // the day view starts under the page's header, so the buttons never move.
  const toolbarAt = useRef<HTMLDivElement>(null);
  const [dayFrame, setDayFrame] = useState({ top: 0, room: 0 });
  useLayoutEffect(() => {
    const measure = () => {
      const bar = toolbarAt.current?.getBoundingClientRect();
      const header = document.querySelector(".vt-top-nav")?.getBoundingClientRect();
      const top = isNativeApp ? 0 : Math.max(0, header?.bottom ?? 0);
      setDayFrame({ top, room: Math.max(0, (bar?.bottom ?? 0) + 8 - top) });
    };
    measure();
    // Again when the safe area arrives after the first layout (see HomeToolbar).
    const observer = new ResizeObserver(measure);
    const row = toolbarAt.current?.parentElement;
    if (row) observer.observe(row, { box: "border-box" });
    window.addEventListener("resize", measure);
    return () => {
      observer.disconnect();
      window.removeEventListener("resize", measure);
    };
  }, []);
  const daySpan = useDaySpan();
  // The toolbar becomes the day view's as the growing day reaches it, and
  // the month's again as the day starts closing.
  const reduceMotion = useReducedMotion();
  const [toolbarDay, setToolbarDay] = useState(dayOpen);
  useEffect(() => {
    const id = window.setTimeout(
      () => setToolbarDay(dayOpen),
      dayOpen && !reduceMotion ? ZOOM.inMs * 0.4 : 0,
    );
    return () => window.clearTimeout(id);
  }, [dayOpen, reduceMotion]);

  const goToday = () => {
    // Today, and no longer on to a trip it was about to show.
    setTodayPressed(true);
    months.current?.glideToMonth(Date.now());
  };

  // The home page drawn in Swift while it is built (#201): what the page adds
  // to the month, and anything only the page draws over it, for it to step aside.
  const importCardOpen =
    phoneImport.on && importAskDue && !importLater && monthClear && !inviteAsking;
  // Casy's own events the app draws itself when it can (#202): only the trips' bars then.
  const nativeVotes = useNativeScreen("votes");
  const homeExtras = useMemo(
    () =>
      month.items
        .slice(0, month.items.length - calendar.items.length)
        .filter((i) => !nativeVotes || i.calendarId !== CASY_CALENDAR),
    [month.items, calendar.items, nativeVotes],
  );
  const homeColors = useMemo(
    () => Object.fromEntries(homeExtras.map((i) => [i.calendarId, month.colorOf(i.calendarId)])),
    [homeExtras, month],
  );
  const tourSeenList = useMemo(() => [...tourSeen], [tourSeen]);
  // HomeBar's counts, the same queries, for the native home page's buttons.
  const eventsBadge = useEventsBadge();
  const { data: invitations } = useQuery(invitationsQuery(userId));
  const firstWaiting = homeVotes.waiting[0];
  // Your events that matter (#114), for the app's vote cards to warn against (#282).
  const labelled = useLabelledEvents();
  const importantEvents = useMemo(
    () =>
      labelled.filter((e) => e.label.importance === "high" || e.label.importance === "critical"),
    [labelled],
  );
  useNativeHome(
    {
      covered:
        dayShown !== null ||
        voteOpen ||
        // The app's own Planlæg is over it only while open: the page's stays
        // shown until it has shrunk away (planClosed), which the app's never calls.
        (nativePlan ? planOpen : plan.shown) ||
        !!params.get("events") ||
        !!params.get("profile") ||
        importCardOpen ||
        !!homeVotes.agreed ||
        inviteAsking,
      extras: homeExtras,
      colors: homeColors,
      pill:
        firstWaiting && !votesPutAway
          ? homeVotes.waiting.length > 1
            ? t.homeVote.waiting(homeVotes.waiting.length)
            : t.homeVote.answer(eventTitle(firstWaiting.title, t))
          : null,
      tell: aiAllowed,
      holidaysHidden: !calendars.find((c) => c.id === HOLIDAY_CALENDAR_ID)?.included,
      badges: { calendars: toSort, events: eventsBadge ?? 0, profile: invitations?.length ?? 0 },
      important: importantEvents,
      tourSeen: tourSeenList,
    },
    calendar.items,
    ({ action, day }) => {
      if (action === "day" && day !== undefined) pickDay(day);
      else if (action === "calendars") openList();
      else if (action === "tell") setTellOpen(true);
      else if (action === "events") openEvents();
      else if (action === "plan") openPlan();
      else if (action === "profile") openProfile();
      else if (action === "pill" && firstWaiting) openVote(firstWaiting.id);
      // The moments the app's home page says, asked about as the page's own (#282).
      else if (action === "answered") askForPush("answered");
      else if (action === "landed") window.setTimeout(() => void askForReview(), LANDED_REVIEW_MS);
    },
  );

  return (
    <div className="min-h-screen bg-background">
      <TopNav />
      {/* Named for VoiceOver's headings; the month names under it are what is seen (#216). */}
      <h1 className="sr-only">{t.nav.home}</h1>
      {/* The months fill everything under the page's top, the header drawn
          over them in glass. In the app they reach up behind the clock. */}
      <main
        ref={box}
        style={{
          height: height ?? undefined,
          marginTop: isNativeApp
            ? `calc(-1 * (env(safe-area-inset-top) + ${APP_TOP_GAP}))`
            : undefined,
        }}
      >
        <MonthView
          handle={months}
          focus={focus}
          calendar={month}
          reveal={reveal}
          rings={blindDates.marks}
          knocking={knocks === "knocking"}
          todayTone="orange"
          onPickDay={pickDay}
          maxMonths={isNativeApp ? APP_CALENDAR_MONTHS : undefined}
          onFurther={() => setFurther(true)}
          header={
            <>
              {/* Where the toolbar sits (HomeToolbar, fixed over the month and
                  the day view, #180): the row keeps its height here. */}
              <div
                className="pb-1"
                style={{
                  paddingTop: isNativeApp
                    ? `calc(env(safe-area-inset-top) + ${APP_TOP_GAP})`
                    : "0.5rem",
                }}
              >
                <div ref={toolbarAt} className="h-10" />
              </div>
              <DanishTimeNote className="px-4 pb-1" />

              {calendar.error && (
                <Notice tone="error" className="mx-4 mb-2">
                  <div className="flex items-start justify-between gap-2">
                    {calendar.error.message}
                    <button
                      type="button"
                      onClick={calendar.retry}
                      className="shrink-0 font-medium underline underline-offset-2"
                    >
                      {words.tryAgain}
                    </button>
                  </div>
                </Notice>
              )}
              {calendar.truncated && (
                <Notice tone="warning" className="mx-4 mb-2">
                  {words.truncated}
                </Notice>
              )}
              {/* The website has no phone to ask; the app says it over the month (below). */}
              {calendar.none && !isNativeApp && (
                <Notice tone="info" className="mx-4 mb-2">
                  {words.noCalendars(
                    <Link
                      to={calendarsHome.to}
                      className="font-medium text-foreground underline underline-offset-2"
                    >
                      {words.noCalendarsLink}
                    </Link>,
                  )}
                </Notice>
              )}
            </>
          }
        />
      </main>

      {/* Planning starts from the calendar (#126), beside Aftaler and the
          profile; out of the way while a day or the plan is open. */}
      <HomeBar
        hidden={(dayOpen || planOpen || eventsOpen || profileOpen || voteOpen) && !flight}
        flight={flight}
        fade={dayShown !== null}
        zoomingOut={dayShown !== null && !dayOpen}
        onEvents={openEvents}
        onPlan={openPlan}
        onProfile={openProfile}
        prefetch={touched}
        eventsRef={eventsButton}
        planRef={planButton}
        profileRef={profileButton}
      />
      {homeVotes.waiting.length > 0 && !votesPutAway && (
        <VotePill
          title={eventTitle(homeVotes.waiting[0].title, t)}
          count={homeVotes.waiting.length}
          hidden={overMonth || dayOpen || flight}
          zoomingOut={dayShown !== null && !dayOpen}
          onOpen={() => openVote(homeVotes.waiting[0].id)}
        />
      )}
      {unanswered && (
        <BlindPill
          blind={unanswered}
          knocking={knocks === "knocking"}
          raised={homeVotes.waiting.length > 0 && !votesPutAway}
          hidden={overMonth || dayOpen || flight}
          zoomingOut={dayShown !== null && !dayOpen}
          onOpen={() => askBlind(unanswered)}
        />
      )}
      {/* No name yet (#170), or nobody else in (#210): the same spot, when nothing needs it. */}
      {homeVotes.waiting.length === 0 && !unanswered && (
        <HomeNextStep
          hidden={
            !bare ||
            importShown ||
            importPending ||
            aiAsking ||
            friendsNews.due ||
            flight ||
            !!homeVotes.agreed
          }
        />
      )}
      {voteEvent && (
        <HomeVote
          key={voteEvent.id}
          event={voteEvent}
          folded={vote.folded}
          onView={onVoteView}
          onClear={onVoteClear}
          onUnfold={unfoldVote}
          onClose={closeVote}
        />
      )}
      {homeVotes.agreed && (
        <AgreedCard
          key={homeVotes.agreed.id}
          event={homeVotes.agreed}
          onDone={(from) => {
            homeVotes.flyIn(from);
            // A date agreed, landing in the calendar: the moment to ask for a
            // rating (#256), once it has landed.
            window.setTimeout(() => void askForReview(), REVIEW_AFTER_MS);
          }}
        />
      )}
      {homeVotes.celebrations > 0 && <Celebration key={homeVotes.celebrations} />}
      {nativeEvents && !params.get("events") ? (
        <NativeEvents open={eventsOpen} onClose={closeOverlay} />
      ) : (
        (settled || eventsOpen) && (
          <Suspense fallback={null}>
            <EventsSheet
              open={eventsOpen}
              onClose={closeOverlay}
              origin={eventsButton}
              arrived={arrived.has("events")}
              onJoined={homeVotes.markSeen}
            />
          </Suspense>
        )
      )}
      {nativeProfile && !params.get("profile") ? (
        <NativeProfile open={profileOpen} onClose={closeOverlay} />
      ) : (
        (settled || profileOpen) && (
          <Suspense fallback={null}>
            <ProfileSheet
              open={profileOpen}
              onClose={closeOverlay}
              origin={profileButton}
              arrived={arrived.has("profile")}
            />
          </Suspense>
        )
      )}
      {nativePlan && !(location.state as { planStart?: PlanStart } | null)?.planStart ? (
        <NativePlan open={planOpen} onClose={closeOverlay} />
      ) : (
        (plan.shown || planTouched) && (
          <Suspense fallback={null}>
            <PlanFromCalendar
              key={plan.key}
              open={planOpen}
              onClose={closeOverlay}
              onClosed={planClosed}
              origin={planButton}
              start={
                // A vote searched again (#240) hands its plan over in the address's state.
                (location.state as { planStart?: PlanStart } | null)?.planStart
              }
            />
          </Suspense>
        )
      )}

      {/* Asked once, before Casy's AI reads anything from a calendar (#120). */}
      <AiConsentPrompt
        held={
          !bare ||
          importShown ||
          importPending ||
          inviteAsking ||
          friendsNews.due ||
          // One question a visit.
          friendsNews.done
        }
        onOpenChange={setAiAsking}
      />
      <CopiedInvite onAsking={setInviteAsking} />
      {friendsNews.due && friendsNews.whoAmI && (
        <Suspense fallback={null}>
          <FriendsNews
            whoAmI={friendsNews.whoAmI}
            held={!bare || inviteAsking}
            onDone={friendsNews.finish}
          />
        </Suspense>
      )}

      {phoneImport.on && (
        <PhoneCalendarAccess
          phone={phoneImport}
          // Never over another sheet or a day: it waits for the bare month.
          open={importAskDue && !importLater && monthClear && !inviteAsking && !friendsNews.due}
          onNotNow={() => {
            phoneImportPutAway.done = true;
            setImportLater(true);
          }}
        />
      )}

      {nativeTrip ? (
        <NativeTrip
          mark={tripMark}
          open={tripOpen}
          onClose={() => setTripOpen(false)}
          trips={trips}
        />
      ) : (
        tripWanted && (
          <Suspense fallback={null}>
            <TripSheet
              mark={tripMark}
              open={tripOpen}
              onClose={() => setTripOpen(false)}
              trips={trips}
            />
          </Suspense>
        )
      )}

      {/* Blind date's question (#311). */}
      {blind.date && (
        <Suspense fallback={null}>
          <BlindSheet
            key={blind.key}
            open={blind.open}
            blind={blind.date}
            onClose={() => setBlind((b) => ({ ...b, open: false }))}
          />
        </Suspense>
      )}

      {/* On the page ahead of its first press, like the home page's sheets (#169). */}
      {nativeTell ? (
        <NativeTell
          open={tellOpen}
          onClose={() => setTellOpen(false)}
          onSaved={(start) => months.current?.glideToDay(startOfDay(Date.parse(start), TZ))}
        />
      ) : (
        aiAllowed &&
        (settled || tellOpen) && (
          <Suspense fallback={null}>
            <TellCasySheet
              open={tellOpen}
              onClose={() => setTellOpen(false)}
              kept={entries}
              origin={tellButton}
              // Kept (#193): the month glides to the first day added, to show it landed.
              onSaved={(added) =>
                added[0] && months.current?.glideToDay(startOfDay(Date.parse(added[0].start), TZ))
              }
            />
          </Suspense>
        )
      )}

      {dayShown !== null && (
        <DayView
          open={dayOpen}
          day={dayShown}
          calendar={dayCalendar.calendar}
          calendarById={calendarById}
          pencils={dayCalendar.pencils}
          actionOf={dayCalendar.actionOf}
          cellOf={cellOf}
          onDay={voteOpen ? (day) => setVote((v) => ({ ...v, day })) : showDay}
          travel={voteOpen}
          aim={voteOpen ? (vote.view?.current ?? undefined) : undefined}
          clear={voteOpen ? vote.clear : 0}
          onTouchDays={voteOpen ? () => foldVote(true) : undefined}
          onClosed={dayClosed}
          span={daySpan.span}
          top={dayFrame.top}
          room={dayFrame.room}
        />
      )}
      {/* The toolbar over the month and the day view alike (#180). */}
      <HomeToolbar
        toSort={toSort}
        at={toolbarAt}
        day={toolbarDay && dayShown !== null}
        monthLabel={dayShown === null ? "" : capitalize(monthName(dayShown, lang))}
        span={daySpan.span}
        onSpan={daySpan.toggle}
        listRef={listButton}
        listOpen={listOpen}
        onList={openList}
        onBack={voteOpen ? voteToMonth : closeOverlay}
        tellRef={tellButton}
        tellLabel={t.tellCasy.button}
        onTell={aiAllowed ? () => setTellOpen(true) : undefined}
        onToday={
          dayShown === null
            ? goToday
            : () => {
                const today = startOfDay(Date.now(), TZ);
                if (voteOpen) setVote((v) => ({ ...v, day: today }));
                else showDay(today);
              }
        }
      />

      {nativeCalendars ? (
        <NativeCalendars
          open={listOpen}
          onClose={closeOverlay}
          holidaysHidden={!calendars.find((c) => c.id === HOLIDAY_CALENDAR_ID)?.included}
          onHolidaysHidden={(hidden) => setCalendarsVisible([HOLIDAY_CALENDAR_ID], !hidden)}
          tourSeen={tourSeen}
          onTourSeen={(seen) => {
            setTourSeen(seen);
            rememberTourSeen(userId, seen);
          }}
        />
      ) : (
        <CalendarsSheet
          open={listOpen}
          onClose={closeOverlay}
          origin={listButton}
          arrived={arrived.has("calendars")}
          calendars={calendars}
          colorOf={calendar.colorOf}
          connectedCount={calendar.loading ? null : connectedCount}
          onSetVisible={setCalendarsVisible}
          visibilityError={visibilityError}
          toSort={toSort}
          tourSeen={tourSeen}
          onTourSeen={seeInTour}
        />
      )}
    </div>
  );
}
