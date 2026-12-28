/**
 * The made-up world the browser tests run in: one signed-in person (Mia),
 * her calendars, two groups, an invitation and events in every state My
 * events knows. Everything is fixed to one moment (NOW, a Wednesday) so the
 * pages, and their screenshots, are the same on every run.
 *
 * The answers are typed with the site's own types (src/api), so a change in
 * an API's shape fails the type check here instead of passing silently. These
 * tests never test the real server; #77 covers that side.
 */
import type { MyData } from "@/api/account";
import type { AdminOverview, AdminReport } from "@/api/admin";
import type { BlindDate } from "@/api/blindDates";
import type { CalendarConnectionStatus } from "@/api/calendars";
import type { EventResponse, SuggestedEvent, EventAsk } from "@/api/events";
import type { FoundPerson, Friend, Group, GroupBusy, Invitation } from "@/api/groups";
import type { BlockedPerson } from "@/api/safety";
import type { OverviewBlock, OverviewCalendar } from "@/lib/calendarOverview";
import type { StoredEntry } from "@/lib/casyEntries";
import type { EventCategory } from "@/types";
import type { BuiltRule } from "../supabase/functions/_shared/builtRules.ts";
import type { StoredNamed } from "../supabase/functions/_shared/namedTime.ts";
import type { RuleState } from "../supabase/functions/_shared/ruleStates.ts";
import { townOf } from "../supabase/functions/_shared/towns.ts";
import type { TravelBy } from "../supabase/functions/_shared/travel.ts";

/** The frozen "now": Wednesday 7 October 2026, 10:00 Danish time. */
export const NOW = "2026-10-07T08:00:00.000Z";

const TIME_ZONE = "Europe/Copenhagen";

/* ----------------------------------------------------------------------------
 * Danish time, without the site's own helpers (the tests stay independent of
 * the code they check).
 * ------------------------------------------------------------------------- */

/** The UTC instant of a Danish wall-clock time, as ISO: cph("2026-10-13", "19:00"). */
function cph(day: string, time: string): string {
  const [y, m, d] = day.split("-").map(Number);
  const [h, min] = time.split(":").map(Number);
  const wall = Date.UTC(y, m - 1, d, h, min);
  // Guess, then correct by the zone's offset at the guess (twice covers DST edges).
  let utc = wall;
  for (let i = 0; i < 2; i++) utc = wall - offsetAt(utc);
  return new Date(utc).toISOString();
}

function offsetAt(utc: number): number {
  const parts = new Intl.DateTimeFormat("en-GB", {
    timeZone: TIME_ZONE,
    hourCycle: "h23",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
  }).formatToParts(new Date(utc));
  const get = (type: string) => Number(parts.find((p) => p.type === type)?.value);
  return Date.UTC(get("year"), get("month") - 1, get("day"), get("hour"), get("minute")) - utc;
}

/** The calendar day `n` days after `day` ("YYYY-MM-DD"). */
function plusDays(day: string, n: number): string {
  const [y, m, d] = day.split("-").map(Number);
  return new Date(Date.UTC(y, m - 1, d + n)).toISOString().slice(0, 10);
}

/** 0 = Sunday … 6 = Saturday, as the site counts weekdays. */
function weekday(day: string): number {
  const [y, m, d] = day.split("-").map(Number);
  return new Date(Date.UTC(y, m - 1, d)).getUTCDay();
}

/* ----------------------------------------------------------------------------
 * People
 * ------------------------------------------------------------------------- */

export const ME = {
  id: "p-mia",
  name: "Mia Jensen",
  email: "mia@example.com",
};

export const PEOPLE = {
  jonas: { id: "p-jonas", name: "Jonas" },
  sara: { id: "p-sara", name: "Sara" },
  emil: { id: "p-emil", name: "Emil" },
  freja: { id: "p-freja", name: "Freja" },
  oliver: { id: "p-oliver", name: "Oliver" },
};

/* ----------------------------------------------------------------------------
 * Busy time: a repeating week for everyone with a calendar, from the start of
 * the search window (this month) through January.
 * ------------------------------------------------------------------------- */

interface Habit {
  /** Weekdays it happens on (0 = Sunday). */
  days: number[];
  from: string;
  to: string;
  /** Only every other week (counted from the window's start). */
  everyOtherWeek?: boolean;
  category?: EventCategory;
  /** Mia's own blocks say which of her calendars they're in. */
  calendarId?: string;
}

const HABITS: Record<string, Habit[]> = {
  [ME.id]: [
    { days: [1, 2, 3, 4, 5], from: "08:30", to: "16:00", category: "work", calendarId: "cal-work" },
    { days: [2], from: "18:00", to: "20:00", calendarId: "cal-private" },
    { days: [6], from: "11:00", to: "13:00", everyOtherWeek: true, calendarId: "cal-private" },
    { days: [0], from: "12:00", to: "15:00", everyOtherWeek: true, calendarId: "cal-family" },
    { days: [1], from: "17:00", to: "18:30", calendarId: "cal-football" },
    { days: [4], from: "19:00", to: "21:00", calendarId: "cal-google" },
  ],
  [PEOPLE.jonas.id]: [
    { days: [1, 2, 3, 4, 5], from: "07:00", to: "15:00", category: "work" },
    { days: [4], from: "19:00", to: "22:00" },
  ],
  [PEOPLE.sara.id]: [
    { days: [1, 2, 3, 4, 5], from: "09:00", to: "14:00", category: "school" },
    { days: [5], from: "17:00", to: "23:00", everyOtherWeek: true },
  ],
  [PEOPLE.freja.id]: [
    { days: [1, 2, 3, 4], from: "08:00", to: "17:00", category: "work" },
    { days: [3], from: "18:00", to: "21:00" },
  ],
  [PEOPLE.oliver.id]: [
    { days: [1, 2, 3, 4, 5], from: "10:00", to: "18:00", category: "school" },
    { days: [6, 0], from: "09:00", to: "12:00", everyOtherWeek: true },
  ],
  // Tilde, a friend in none of your groups (#198, #306).
  "p-past": [{ days: [1, 2, 3, 4, 5], from: "09:00", to: "17:00", category: "work" }],
};

const BUSY_FROM = "2026-10-01";
const BUSY_TO = "2027-02-01";

interface Busy {
  start: string;
  end: string;
  category?: EventCategory;
  calendarId?: string;
  priority?: "maybe";
}

/** Everyone's busy time in place of their habits, for the App Store's pictures; null for the habits. */
let drawn: Record<string, Busy[]> | null = null;
export function drawBusy(blocks: Record<string, Busy[]> | null) {
  drawn = blocks;
}

function busyOf(profileId: string): Busy[] {
  if (drawn) return drawn[profileId] ?? [];
  const blocks: Busy[] = [];
  for (let day = BUSY_FROM, i = 0; day < BUSY_TO; day = plusDays(day, 1), i++) {
    const week = Math.floor(i / 7);
    for (const habit of HABITS[profileId] ?? []) {
      if (!habit.days.includes(weekday(day))) continue;
      if (habit.everyOtherWeek && week % 2 === 1) continue;
      blocks.push({
        start: cph(day, habit.from),
        end: cph(day, habit.to),
        category: habit.category,
        calendarId: habit.calendarId,
      });
    }
  }
  return blocks;
}

/* ----------------------------------------------------------------------------
 * Mia's calendars
 * ------------------------------------------------------------------------- */

function connections(): CalendarConnectionStatus[] {
  const synced = "2026-10-07T07:40:00.000Z"; // 20 minutes before NOW
  const count = (ids: string[]) =>
    busyOf(ME.id).filter((b) => b.calendarId && ids.includes(b.calendarId)).length;
  return [
    {
      id: "conn-apple",
      provider: "apple",
      status: "connected",
      account_label: "mia@icloud.com",
      error_message: null,
      created_at: "2026-09-01T10:00:00.000Z",
      last_synced_at: synced,
      last_sync_attempt_at: synced,
      sync_error: null,
      needs_reconnect: false,
      calendar_sources: [
        {
          id: "cal-work",
          display_name: "Arbejde",
          custom_name: null,
          purpose: "work",
          priority: "normal",
          writable: true,
          // Every category set by hand (Familie's left blank on purpose), so
          // nothing here is sorted by AI unless a test asks for it.
          purpose_source: "user",
          external_id: null,
        },
        {
          id: "cal-private",
          display_name: "Privat",
          custom_name: null,
          purpose: "personal",
          priority: "normal",
          writable: true,
          purpose_source: "user",
          external_id: null,
        },
        {
          id: "cal-family",
          display_name: "Familie",
          custom_name: null,
          purpose: null,
          priority: "normal",
          writable: false,
          purpose_source: "user",
          external_id: null,
        },
      ],
      busyCount: count(["cal-work", "cal-private", "cal-family"]),
    },
    {
      id: "conn-google",
      provider: "google",
      status: "connected",
      account_label: "mia@example.com",
      error_message: null,
      created_at: "2026-09-05T10:00:00.000Z",
      last_synced_at: synced,
      last_sync_attempt_at: synced,
      sync_error: null,
      needs_reconnect: false,
      calendar_sources: [
        {
          id: "cal-google",
          display_name: "mia@example.com",
          custom_name: "Kor",
          purpose: "personal",
          priority: "normal",
          writable: false,
          purpose_source: "user",
          external_id: null,
        },
      ],
      busyCount: count(["cal-google"]),
    },
    {
      id: "conn-ics",
      provider: "ics",
      status: "connected",
      account_label: "Fodbold",
      error_message: null,
      created_at: "2026-09-10T10:00:00.000Z",
      last_synced_at: synced,
      last_sync_attempt_at: synced,
      sync_error: null,
      needs_reconnect: false,
      calendar_sources: [
        {
          id: "cal-football",
          display_name: "Fodbold",
          custom_name: null,
          purpose: "other",
          priority: "skip",
          writable: false,
          purpose_source: "user",
          external_id: null,
        },
      ],
      busyCount: count(["cal-football"]),
    },
  ];
}

/** My calendar's view of a connection list. */
function overviewCalendars(conns: CalendarConnectionStatus[]): OverviewCalendar[] {
  return conns.flatMap((c) =>
    c.calendar_sources.map((s) => ({
      id: s.id,
      name: s.custom_name ?? s.display_name ?? "",
      originalName: s.display_name,
      renamed: s.custom_name !== null,
      writable: s.writable,
      purpose: s.purpose,
      categoryName: (s as { category_name?: string | null }).category_name ?? null,
      purposeGuessed: s.purpose_source === "ai" && s.purpose !== null,
      priority: s.priority,
      included: (s as { included?: boolean }).included ?? true,
      total: busyOf(ME.id).filter((b) => b.calendarId === s.id).length,
      provider: c.provider,
      account: c.account_label,
      connectionId: c.id,
      externalId: (s as { external_id?: string | null }).external_id ?? null,
    })),
  );
}

/* ----------------------------------------------------------------------------
 * Groups
 * ------------------------------------------------------------------------- */

function member(p: { id: string; name: string }, joinedAt: string) {
  return { profileId: p.id, name: p.name, isYou: p.id === ME.id, joinedAt };
}

function groups(): Group[] {
  return [
    {
      id: "g-friday",
      name: "Fredagsbar",
      description: "En øl efter arbejde, når det passer de fleste",
      createdAt: "2026-09-01T12:00:00.000Z",
      createdBy: ME.id,
      blindDates: true,
      comingEvents: 2,
      members: [
        member(ME, "2026-09-01T12:00:00.000Z"),
        member(PEOPLE.jonas, "2026-09-02T12:00:00.000Z"),
        member(PEOPLE.sara, "2026-09-02T13:00:00.000Z"),
        member(PEOPLE.emil, "2026-09-03T12:00:00.000Z"),
      ],
      invited: [],
    },
    {
      id: "g-running",
      name: "Løbeklubben",
      description: null,
      createdAt: "2026-09-10T12:00:00.000Z",
      createdBy: PEOPLE.freja.id,
      blindDates: true,
      members: [
        member(PEOPLE.freja, "2026-09-10T12:00:00.000Z"),
        member(ME, "2026-09-11T12:00:00.000Z"),
        member(PEOPLE.oliver, "2026-09-12T12:00:00.000Z"),
      ],
      invited: [],
    },
  ];
}

const invitations = (): Invitation[] => [
  {
    groupId: "g-badminton",
    groupName: "Badminton",
    groupDescription: "Double om torsdagen i Valby",
    memberCount: 5,
    invitedBy: "Sara",
    createdAt: "2026-10-06T18:00:00.000Z",
  },
];

/** Who has a calendar: everyone but Emil, who checks dates by hand (#82). */
const CONNECTED = new Set([
  ME.id,
  PEOPLE.jonas.id,
  PEOPLE.sara.id,
  PEOPLE.freja.id,
  PEOPLE.oliver.id,
  "p-past",
]);

/* ----------------------------------------------------------------------------
 * Events: one in each of My events' sections, plus a cancelled one that
 * shows nowhere.
 * ------------------------------------------------------------------------- */

type Person = { id: string; name: string };

function invitee(p: Person, response: EventResponse | null) {
  return { profileId: p.id, name: p.name, isYou: p.id === ME.id, response };
}

function events(): SuggestedEvent[] {
  const evening = { kind: "single", durationMinutes: 180, startHour: 19 } as const;
  const friday = [ME, PEOPLE.jonas, PEOPLE.sara, PEOPLE.emil];
  const running = [ME, PEOPLE.freja, PEOPLE.oliver];
  const base = {
    declinedDates: [],
    candidates: [],
    answerBy: null,
    myCalendar: null,
    place: null,
    note: null,
  };
  return [
    // A vote waiting for Mia's answers (toSwipe).
    {
      ...base,
      id: "ev-boardgames",
      group: { id: "g-friday", name: "Fredagsbar" },
      title: "Brætspilsaften",
      place: "Hos Jonas, Nørrebrogade 12",
      note: "Tag dit yndlingsspil med",
      settings: evening,
      status: "pending",
      mode: "vote",
      answerBy: "2026-10-09T08:00:00.000Z",
      createdBy: { id: PEOPLE.jonas.id, name: "Jonas", isYou: false },
      createdAt: "2026-10-06T08:00:00.000Z",
      updatedAt: "2026-10-06T20:00:00.000Z",
      currentDate: null,
      invitees: friday.map((p) => invitee(p, null)),
      candidates: [
        {
          id: "d-bg-1",
          start: cph("2026-10-14", "19:00"),
          end: cph("2026-10-14", "22:00"),
          answers: { [PEOPLE.jonas.id]: "accepted", [PEOPLE.sara.id]: "accepted" },
        },
        {
          id: "d-bg-2",
          start: cph("2026-10-17", "19:00"),
          end: cph("2026-10-17", "22:00"),
          answers: { [PEOPLE.jonas.id]: "accepted", [PEOPLE.sara.id]: "maybe" },
        },
        {
          id: "d-bg-3",
          start: cph("2026-10-21", "19:00"),
          end: cph("2026-10-21", "22:00"),
          answers: { [PEOPLE.jonas.id]: "declined" },
        },
      ],
    },
    // A vote Mia suggested and answered, waiting for the others (voting).
    {
      ...base,
      id: "ev-cinema",
      group: { id: "g-running", name: "Løbeklubben" },
      title: "Biograf",
      settings: { kind: "single", durationMinutes: 150, startHour: 20 },
      status: "pending",
      mode: "vote",
      answerBy: "2026-10-10T08:00:00.000Z",
      createdBy: { id: ME.id, name: ME.name, isYou: true },
      createdAt: "2026-10-07T07:00:00.000Z",
      updatedAt: "2026-10-07T07:30:00.000Z",
      currentDate: null,
      invitees: running.map((p) => invitee(p, null)),
      candidates: [
        {
          id: "d-cin-1",
          start: cph("2026-10-16", "20:00"),
          end: cph("2026-10-16", "22:30"),
          answers: { [ME.id]: "accepted", [PEOPLE.freja.id]: "accepted" },
        },
        {
          id: "d-cin-2",
          start: cph("2026-10-23", "20:00"),
          end: cph("2026-10-23", "22:30"),
          answers: { [ME.id]: "maybe" },
        },
      ],
    },
    // Agreed by all three, in a group where Mia isn't the one who suggested it.
    {
      ...base,
      id: "ev-run",
      group: { id: "g-running", name: "Løbeklubben" },
      title: "Løbetur",
      settings: { kind: "single", durationMinutes: 90, startHour: 9 },
      status: "scheduled",
      mode: "single",
      createdBy: { id: PEOPLE.freja.id, name: "Freja", isYou: false },
      createdAt: "2026-10-04T08:00:00.000Z",
      updatedAt: "2026-10-05T08:00:00.000Z",
      currentDate: {
        id: "d-run-1",
        start: cph("2026-10-11", "09:00"),
        end: cph("2026-10-11", "10:30"),
      },
      invitees: running.map((p) => invitee(p, "accepted")),
    },
    // Agreed and in Mia's calendar (scheduled).
    {
      ...base,
      id: "ev-party",
      group: { id: "g-friday", name: "Fredagsbar" },
      title: "Julefrokost",
      place: "Mikkeller Bar",
      settings: { kind: "single", durationMinutes: 300, startHour: 18 },
      status: "scheduled",
      mode: "single",
      createdBy: { id: ME.id, name: ME.name, isYou: true },
      createdAt: "2026-09-20T08:00:00.000Z",
      updatedAt: "2026-09-25T08:00:00.000Z",
      currentDate: {
        id: "d-party-1",
        start: cph("2026-11-28", "18:00"),
        end: cph("2026-11-28", "23:00"),
      },
      invitees: friday.map((p) => invitee(p, "accepted")),
      myCalendar: { state: "added", calendarId: "cal-private" },
    },
    // Past and closed: one that happened, one that found no date.
    {
      ...base,
      id: "ev-birthday",
      group: { id: "g-friday", name: "Fredagsbar" },
      title: "Fødselsdag",
      settings: evening,
      status: "scheduled",
      mode: "single",
      createdBy: { id: PEOPLE.jonas.id, name: "Jonas", isYou: false },
      createdAt: "2026-09-10T08:00:00.000Z",
      updatedAt: "2026-09-12T08:00:00.000Z",
      currentDate: {
        id: "d-bday-1",
        start: cph("2026-09-26", "19:00"),
        end: cph("2026-09-26", "22:00"),
      },
      invitees: friday.map((p) => invitee(p, "accepted")),
    },
    {
      ...base,
      id: "ev-trip",
      group: { id: "g-running", name: "Løbeklubben" },
      title: "Hyttetur",
      settings: { kind: "vacation", days: 3 },
      status: "no_date",
      mode: "single",
      createdBy: { id: PEOPLE.oliver.id, name: "Oliver", isYou: false },
      createdAt: "2026-09-15T08:00:00.000Z",
      // Within the week a phone keeps past events on its list (#103).
      updatedAt: "2026-10-04T08:00:00.000Z",
      currentDate: null,
      invitees: running.map((p) => invitee(p, null)),
    },
    {
      ...base,
      id: "ev-cancelled",
      group: { id: "g-friday", name: "Fredagsbar" },
      title: "Aflyst",
      settings: evening,
      status: "cancelled",
      mode: "single",
      createdBy: { id: ME.id, name: ME.name, isYou: true },
      createdAt: "2026-09-15T08:00:00.000Z",
      updatedAt: "2026-09-16T08:00:00.000Z",
      currentDate: null,
      invitees: friday.map((p) => invitee(p, null)),
    },
  ];
}

/* ----------------------------------------------------------------------------
 * The world as a whole, in the shapes the functions answer with.
 * ------------------------------------------------------------------------- */

export interface WorldOptions {
  /** Mia's linked accounts: all three, or none yet. */
  calendars: "connected" | "none";
  /** Mia's groups (and the events in them), or none yet: the scheduler shows examples. */
  groups: "some" | "none";
}

export const DEFAULT_WORLD: WorldOptions = { calendars: "connected", groups: "some" };

export interface World {
  name: string;
  unnamed: boolean;
  /** Whether Mia has been told that anyone can find her by name (#334). */
  findable: boolean;
  /** Her switch for it in Settings. */
  searchable: boolean;
  /** Whether her account is from before friends, and she hasn't been told. */
  beforeFriends: boolean;
  /** Who can be found by name, besides those she knows. */
  people: FoundPerson[];
  /** The AI features are on for Mia (#111); a test switches them off. */
  /** Mia gets the admin-only AI features as an AI tester; off unless a test turns it on. */
  aiTester: boolean;
  /**
   * Mia said yes to the AI using content from her calendar (#120). On by
   * default, so the box asking for it only shows in the tests about it.
   */
  aiConsent: boolean;
  /** Their yes is from before the guesses about all-day events (#310). */
  aiConsentOld: boolean;
  /**
   * How well dates suit the group by everyone's important events (#119), by
   * a date's start: what rank-dates answers and the dates of a new vote are
   * given. Empty by default: nobody has shared anything, so no scores.
   */
  dateScores: Record<string, number>;
  /** Notification kinds switched off (#139). */
  pushOff: string[];
  /** Who a reminder can't reach (#339): no phone with notifications. */
  noPhone: string[];
  /** Personal rules (#66), as the account function keeps them; none by default. */
  rules: unknown[];
  /** Rules built from tests (#292); none by default. */
  built: BuiltRule[];
  /** States told once (#293); none by default. */
  states: RuleState[];
  /** When the named things their rules ask about are, as the phone sent them (#301). */
  ruleTimes: StoredNamed;
  /** The town picked for the weather in their rules (#297). */
  town: string | null;
  /** The week picked for the winter holiday in their rules (#298). */
  winterWeek: number | null;
  /** How they get around, for rules about how long it takes to get there (#305). */
  travelBy: TravelBy | null;
  /** Available windows (#66, times free despite the calendar), as kept; none by default. */
  available: unknown[];
  /**
   * Mia is an admin, and how the admin function answers: as now, or as one
   * deployed before #111 (no AI per skill, no AI switch per user).
   */
  admin: false | "current" | "beforeAi";
  /** Who an admin marked as an AI tester. */
  testers: Set<string>;
  /** Accounts admin mode deleted, gone from its overview. */
  adminDeleted: Set<string>;
  connections: CalendarConnectionStatus[];
  primary: { calendarId: string; autoAdd: boolean } | null;
  /** What Mia told Casy that is in no calendar (#116); none until a test saves some. */
  entries: StoredEntry[];
  /** Mia's profile picture (#187), as a link the page can show; null for none. */
  avatarUrl: string | null;
  /** Mia's genveje (#175), as plan-presets keeps them; none until a test saves one. */
  presets: {
    id: string;
    name: string;
    plan: unknown;
    updatedAt: string;
    pictureUrl: string | null;
  }[];
  groups: Group[];
  invitations: Invitation[];
  /**
   * Everyone Mia knows, `share` "on" for her friends (#334): all in her groups, unless a test
   * says otherwise. One in a group who isn't here is no friend: their times come nameless.
   */
  friends: Friend[];
  /** Calendar accounts in admin mode's overview; none unless a test adds some (#309). */
  adminConnections: AdminOverview["connections"];
  /** What a woken phone or a slow account brings the next time a group is refreshed (#309). */
  comesIn?: { profileId: string; start: string; end: string }[];
  /** Something new in somebody's calendar while the page is open (#288). */
  moreBusy?: { profileId: string; start: string; end: string; priority?: "maybe" }[];
  /** All-day events in Mia's calendars, with what the AI took each for (#310): only the app draws it. */
  guessed?: { calendarId: string; start: string; end: string; guess?: string }[];
  events: SuggestedEvent[];
  /** Blind dates (#311) Mia is asked about; none until a test adds one (addBlindDate). */
  blindDates: BlindDate[];
  /** Events whose date is set that Mia is asked to (#342); none until a test adds one (addEventAsk). */
  asks: EventAsk[];
  /** Bumped on every change, so the live-update pulse moves like the real one. */
  version: number;
  /** The oldest app release Casy still works with (#143); none unless a test sets one. */
  minAppVersion: string | null;
  /**
   * The connection the phone's calendars are sent to, when a test made one this
   * phone's (the iPhone app's parity shots, #202); none otherwise.
   */
  phoneConnection?: string;
  /** Who Mia blocked (#142), and the reports sent; none until a test makes some. */
  blocked: BlockedPerson[];
  reports: AdminReport[];
}

/** Everyone in Mia's groups, her friends. */
export const mates = (): Friend[] =>
  Object.values(PEOPLE)
    .map((p) => ({ profileId: p.id, name: p.name, share: "on" as const }))
    .sort((a, b) => a.name.localeCompare(b.name));

export function makeWorld(options: WorldOptions): World {
  const connected = options.calendars === "connected";
  const withGroups = options.groups === "some";
  return {
    name: ME.name,
    unnamed: false,
    findable: true,
    searchable: true,
    beforeFriends: false,
    people: [
      { profileId: "p-frederik", name: "Frederik Bak", avatarUrl: null, mutual: 2 },
      { profileId: "p-freddie", name: "Freddie Juul", avatarUrl: null, mutual: 0 },
      { profileId: "p-soren", name: "Søren Ågaard", avatarUrl: null, mutual: 1 },
    ],
    aiTester: false,
    minAppVersion: null,
    blocked: [],
    friends: withGroups ? mates() : [],
    reports: [],
    aiConsent: true,
    aiConsentOld: false,
    dateScores: {},
    pushOff: [],
    noPhone: [],
    rules: [],
    built: [],
    states: [],
    town: null,
    winterWeek: null,
    travelBy: null,
    ruleTimes: {},
    available: [],
    admin: false,
    adminConnections: [],
    testers: new Set(),
    adminDeleted: new Set(),
    connections: connected ? connections() : [],
    primary: connected ? { calendarId: "cal-private", autoAdd: false } : null,
    entries: [],
    presets: [],
    avatarUrl: null,
    groups: withGroups ? groups() : [],
    invitations: invitations(),
    events: withGroups ? events() : [],
    blindDates: [],
    asks: [],
    version: 1,
  };
}

/** The Friday a blind date is about, from 17:00. */
const BLIND = { start: cph("2026-10-09", "17:00"), end: cph("2026-10-09", "22:00") };

/**
 * A blind date (#311) for Fredagsbar on Friday 9 October: `asking` Mia and the
 * other three; `on` with Jonas and Sara, Mia not yet; or `in`, Mia on it too.
 */
export function addBlindDate(world: World, state: "asking" | "on" | "in"): void {
  if (state === "in") {
    world.events.push(blindEvent([ME, PEOPLE.jonas, PEOPLE.sara]));
    return;
  }
  const group = { id: "g-friday", name: "Fredagsbar", pictureUrl: null };
  const asked = [PEOPLE.emil, PEOPLE.jonas, PEOPLE.sara, ME];
  world.blindDates.push({
    id: "blind-1",
    group,
    ...BLIND,
    state,
    ...(state === "asking"
      ? {
          answered: false,
          everyone: true,
          people: asked.map((p) => ({
            profileId: p.id,
            name: p.name,
            isYou: p.id === ME.id,
            avatarUrl: null,
          })),
        }
      : { going: 2 }),
  });
}

/** What a blind date becomes: an event nobody suggested, with those who are on. */
export function blindEvent(people: Person[]): SuggestedEvent {
  return {
    id: "ev-blind",
    group: { id: "g-friday", name: "Fredagsbar" },
    title: "Fredagsbar",
    blind: { id: "blind-1", named: false },
    place: null,
    note: null,
    settings: { kind: "single", durationMinutes: 300, startHour: 17 },
    status: "scheduled",
    mode: "single",
    answerBy: null,
    createdBy: { id: null, name: "Ukendt", isYou: false },
    createdAt: "2026-10-07T07:00:00.000Z",
    updatedAt: "2026-10-07T07:00:00.000Z",
    currentDate: { id: "d-blind-1", ...BLIND },
    declinedDates: [],
    candidates: [],
    invitees: people.map((p) => invitee(p, "accepted")),
    myCalendar: null,
  };
}

/** Sara asks Mia to a dinner in Fredagsbar on Friday 16 October that is agreed without her (#342). */
export function addEventAsk(world: World): void {
  world.asks.push({
    id: "ev-asked",
    group: { id: "g-friday", name: "Fredagsbar" },
    title: "Middag",
    place: "Mikkeller Bar",
    note: null,
    settings: { kind: "single", durationMinutes: 180, startHour: 19 },
    start: cph("2026-10-16", "19:00"),
    end: cph("2026-10-16", "22:00"),
    askedBy: PEOPLE.sara.name,
    people: [PEOPLE.jonas, PEOPLE.sara].map((p) => ({
      profileId: p.id,
      name: p.name,
      avatarUrl: null,
    })),
  });
}

/** What an ask becomes with a yes: an event of Mia's too, her no of no consequence to its date. */
export function askedEvent(ask: EventAsk): SuggestedEvent {
  return {
    id: ask.id,
    group: ask.group,
    title: ask.title,
    place: ask.place,
    note: ask.note,
    settings: {
      ...ask.settings,
      people: { members: [...ask.people.map((p) => p.profileId), ME.id], optional: [ME.id] },
    } as SuggestedEvent["settings"],
    status: "scheduled",
    mode: "vote",
    answerBy: null,
    createdBy: { id: PEOPLE.sara.id, name: PEOPLE.sara.name, isYou: false },
    createdAt: "2026-10-05T07:00:00.000Z",
    updatedAt: "2026-10-07T08:00:00.000Z",
    currentDate: { id: "d-asked-1", start: ask.start, end: ask.end },
    declinedDates: [],
    candidates: [],
    invitees: [ME, PEOPLE.jonas, PEOPLE.sara].map((p) => invitee(p, "accepted")),
    myCalendar: null,
  };
}

/** Emil isn't on the agreed Julefrokost: he can be asked (#342). */
export function leaveEmilOut(world: World): void {
  const party = world.events.find((e) => e.id === "ev-party")!;
  party.invitees = party.invitees.filter((i) => i.profileId !== PEOPLE.emil.id);
}

/** Mia's own blocks between two instants, for My calendar. */
export function myOverview(world: World, from: string, to: string) {
  const calendarIds = new Set(
    world.connections.flatMap((c) => c.calendar_sources.map((s) => s.id)),
  );
  const blocks: OverviewBlock[] = busyOf(ME.id)
    .filter((b) => b.calendarId && calendarIds.has(b.calendarId))
    .filter((b) => b.end > from && b.start < to)
    .map((b) => ({ calendarId: b.calendarId as string, start: b.start, end: b.end }));
  blocks.push(...(world.guessed ?? []).filter((b) => b.end > from && b.start < to));
  const entries = world.entries.filter((e) => e.end > from && e.start < to);
  return { calendars: overviewCalendars(world.connections), blocks, truncated: false, entries };
}

/**
 * Everyone's busy time in one group, as the groups function's `busy` answers it; or of
 * Mia and the people picked in the shared calendar (#306, a list of their ids).
 */
export function groupBusy(
  world: World,
  whose: string | string[],
  from: string,
  to: string,
  maybe = false,
): GroupBusy {
  const group = Array.isArray(whose)
    ? { hidden: true, members: [ME.id, ...whose].map((profileId) => ({ profileId })) }
    : world.groups.find((g) => g.id === whose);
  const busy: GroupBusy["busy"] = {};
  const connected: GroupBusy["connected"] = {};
  const notShared: string[] = [];
  const others: NonNullable<GroupBusy["others"]> = [];
  for (const m of group?.members ?? []) {
    // Only friends are told of (#334); in a group the others count, without their names.
    const stranger =
      m.profileId !== ME.id &&
      !world.friends.some((f) => f.profileId === m.profileId && f.share === "on");
    if (stranger && !group?.hidden && CONNECTED.has(m.profileId)) {
      const more = (world.moreBusy ?? []).filter((b) => b.profileId === m.profileId);
      const theirs = [...busyOf(m.profileId), ...more]
        .filter((b) => b.end > from && b.start < to)
        .map(({ start, end, category }: Busy) => ({ start, end, category }));
      others.push(theirs);
    }
    if (stranger) {
      notShared.push(m.profileId);
      connected[m.profileId] = false;
      busy[m.profileId] = [];
      continue;
    }
    // Somebody a test gives something busy has a calendar it is in.
    const more = (world.moreBusy ?? []).filter((b) => b.profileId === m.profileId);
    const has =
      m.profileId === ME.id
        ? world.connections.length > 0
        : CONNECTED.has(m.profileId) || more.length > 0 || !!drawn?.[m.profileId];
    connected[m.profileId] = has;
    busy[m.profileId] = has
      ? [...busyOf(m.profileId), ...more]
          .filter((b) => b.end > from && b.start < to)
          .map(({ start, end, category, priority }: Busy) => ({
            start,
            end,
            category,
            // Told only to a caller that asks for it (#310), as the server does.
            ...(maybe && priority ? { priority } : {}),
          }))
      : [];
  }
  return {
    busy,
    connected,
    truncated: false,
    ...(notShared.length > 0 ? { notShared } : {}),
    ...(others.length > 0 ? { others } : {}),
  };
}

/** Everything Casy holds about Mia, for Your data. */
export function myData(world: World): MyData {
  const mine = busyOf(ME.id);
  return {
    account: {
      email: ME.email,
      name: world.name,
      nameIsCustom: false,
      findableSince: !world.findable ? null : "2026-10-01T09:00:00.000Z",
      searchable: world.searchable,
      picture: !!world.avatarUrl,
      signIn: ["email"],
      appleToken: false,
      push: { devices: 0, off: [] },
      language: "da",
      createdAt: "2026-09-01T10:00:00.000Z",
    },
    calendars: world.connections.map((c) => ({
      provider: c.provider,
      label: c.account_label,
      status: c.status,
      connectedAt: c.created_at,
      lastSyncedAt: c.last_synced_at,
      credential: c.provider === "apple" ? "password" : c.provider === "ics" ? "link" : "oauth",
      ...(c.provider === "device" ? { phoneKey: true as const } : {}),
      calendars: c.calendar_sources.map((s) => ({
        name: s.display_name,
        customName: s.custom_name,
        purpose: s.purpose,
        purposeGuessed: s.purpose_source === "ai" && s.purpose !== null,
        priority: s.priority,
        included: true,
        busyCount: mine.filter((b) => b.calendarId === s.id).length,
      })),
    })),
    primary: world.primary
      ? { calendar: "Privat", autoAdd: world.primary.autoAdd, lang: "da" }
      : null,
    busy: {
      count: mine.length,
      first: mine[0]?.start ?? null,
      last: mine.at(-1)?.end ?? null,
      // As the real one: a start and an end, nothing else.
      next: mine
        .filter((b) => b.start > NOW)
        .slice(0, 3)
        .map(({ start, end }) => ({ start, end })),
    },
    groups: world.groups.map((g) => ({
      name: g.name,
      description: g.description,
      members: g.members.length,
      createdByYou: g.createdBy === ME.id,
      joinedAt: g.members.find((m) => m.isYou)?.joinedAt ?? g.createdAt,
      primeDates: g.primeDates !== false,
    })),
    inviteLinks: { made: 2, active: 1 },
    invitations: { pending: world.invitations.length, declined: 0, sent: 3 },
    emailLookups: 0,
    events: { invitedTo: world.events.length, suggested: 2, answers: 9, declined: 1 },
    calendarEntries: { added: 1, deletedByYou: 0 },
    toldCasy: { count: world.entries.length },
    shortcuts: {
      count: world.presets.length,
      pictures: world.presets.filter((p) => p.pictureUrl).length,
    },
    groupPictures: { count: 0 },
    personalRules: { count: world.rules.length + world.built.length },
    availableWindows: { count: world.available.length },
    ruleStates: { count: world.states.length },
    ruleTimes: { count: Object.values(world.ruleTimes).flat().length },
    weatherTown: townOf(world.town)?.name ?? null,
    winterWeek: world.winterWeek,
    travelBy: world.travelBy,
    declineReasons: {
      count: world.events.filter((e) => e.reasons?.some((r) => r.profileId === ME.id)).length,
    },
    safety: { blocked: world.blocked.length, reportsSent: world.reports.length },
    friends: { count: world.friends.length },
    blindDates: { count: world.blindDates.length },
    eventAsks: { count: world.asks.length },
    eventClashes: { count: world.events.filter((e) => e.clash).length },
    calendarShares: {
      sharing: world.friends.filter((f) => f.share === "on").length,
      asked: world.friends.filter((f) => f.share === "asked").length,
      asking: world.friends.filter((f) => f.share === "asks").length,
    },
    peopleSearches: 0,
    groupsLeft: { count: 0 },
    ai: {
      calls: 2,
      consent: world.aiConsent ? { givenAt: "2026-10-01T09:00:00.000Z", current: true } : null,
    },
  };
}

/** Admin mode's overview of the made-up world: Mia (an admin) and Sara. */
export function adminOverview(world: World): AdminOverview {
  const current = world.admin === "current";
  const user = (id: string, name: string, admin: boolean) => ({
    id,
    name,
    createdAt: "2026-09-01T10:00:00.000Z",
    lastSignInAt: NOW,
    groups: 1,
    calendars: 1,
    ...(current && {
      ai: admin ? ("admin" as const) : ("allowed" as const),
      tester: admin || world.testers.has(id),
    }),
  });
  return {
    health: { ok: true },
    ai: current
      ? {
          today: 3,
          limit: 500,
          skills: [
            { skill: "plan-ai", today: 3, last30Days: 40, costToday: 0.002, cost30Days: 0.03 },
          ],
        }
      : { today: 3, limit: 50 },
    stats: { users: 2, groups: 0, connectedAccounts: 0, failingSyncs: 0, busyBlocks: 0 },
    groups: [],
    users: [user(ME.id, ME.name, true), user(PEOPLE.sara.id, PEOPLE.sara.name, false)],
    usersTruncated: false,
    connections: world.adminConnections,
  };
}

/** A tiny landscape PNG (4 x 2 pixels), as a photo picked from the phone would be. */
export const PNG = Buffer.from(
  "iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAIAAADwyuo0AAAAEElEQVR4nGM4EaABRwzIHACHGgoBR/08xAAAAABJRU5ErkJggg==",
  "base64",
);
