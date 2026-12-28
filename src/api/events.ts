/**
 * Suggested events, backed by the `events` Edge Function.
 *
 * Someone finds a date on the scheduling page and suggests it with a few
 * more good dates (a vote, #74): everyone in the group, the suggester too,
 * swipes through them once on My events, and the date that suits everyone
 * best is chosen (src/lib/vote.ts explains the rule).
 *
 * Events suggested before votes offered one date at a time ("single"); that
 * flow was retired (#159). Scheduled and past ones are still listed.
 */
import { queryOptions } from "@tanstack/react-query";

import type { EventImpact } from "@/api/eventProfile";
import type { EventSettings } from "@/lib/eventSearch";
import { callFunction } from "@/lib/supabaseFunctions";
import { currentMessages } from "@/i18n/current";

type EventStatus = "pending" | "scheduled" | "no_date" | "cancelled";
/** How a date is offered: one at a time, or several to vote on (#74). */
type EventMode = "single" | "vote";
/**
 * An answer to a date. "maybe" (I can, but would rather not) only exists in
 * a vote: it counts as a yes, but a date with fewer of them wins.
 */
export type EventResponse = "accepted" | "maybe" | "declined";

/** One of a vote's dates, with the answers so far, by profile id. */
export interface CandidateDate {
  id: string;
  start: string;
  end: string;
  /**
   * How well the date suits the group by everyone's important events, 0 to
   * 100 (#119): one number for the whole group, never whose events cost what.
   * Null or missing when it was not scored.
   */
  matchScore?: number | null;
  answers: Record<string, EventResponse>;
}

export interface EventInvitee {
  profileId: string;
  name: string;
  isYou: boolean;
  /** A link to their profile picture (#187); null or missing for none. */
  avatarUrl?: string | null;
  /** Their answer to the current date; null means they haven't answered yet. */
  response: EventResponse | null;
}

export interface SuggestedEvent {
  id: string;
  group: { id: string; name: string };
  title: string;
  /** Where and what to know (#84), as the suggester typed them; null if not given. */
  place: string | null;
  note: string | null;
  settings: EventSettings;
  status: EventStatus;
  mode: EventMode;
  /** A vote's deadline: after it, the dates are decided with the answers there are. */
  answerBy: string | null;
  /** When the suggester last reminded those still to answer ("Påmind"); null for never. */
  remindedAt?: string | null;
  /**
   * What the event is likely to cause for the people going (#113), whatever
   * the date; read it through impactOn (eventImpact.ts). Null or missing
   * when none came with it.
   */
  impact?: EventImpact | null;
  /** `gone` (#339): no longer in the group or on the event, so anyone left runs it (`runsEvent`). */
  createdBy: { id: string | null; name: string; isYou: boolean; gone?: boolean };
  createdAt: string;
  updatedAt: string;
  /**
   * The date on offer (or, once scheduled, the date it's on). For a vote,
   * the date chosen: null until it is decided.
   */
  currentDate: { id: string; start: string; end: string } | null;
  /** A vote's dates, soonest first. Empty for a single-date event. */
  candidates: CandidateDate[];
  invitees: EventInvitee[];
  /** Dates offered earlier and turned down, oldest first. */
  declinedDates: { start: string; end: string; declinedBy: string }[];
  /**
   * Whether Casy has put it into your own primary calendar: "added",
   * "adding" (asked for, not there yet; `error` says why the last try
   * failed), or "gone" (added, then deleted from the calendar by hand, as
   * the last sync found). Null or missing: Casy hasn't been asked to.
   */
  myCalendar?:
    /** `calendarId`: which of your calendars, as each event may have its own (#338). */
    | { state: "added"; calendarId?: string | null }
    /** `onPhone`: the calendar is on a phone, whose app adds it when it runs (#105). */
    | { state: "adding"; error: string | null; onPhone?: boolean; calendarId?: string | null }
    | { state: "gone" }
    | null;
  /**
   * Why people can't (#66), said and shown in the iPhone app: everyone's when
   * you suggested the event, otherwise only your own. Missing when there are none.
   */
  reasons?: { profileId: string; kind: string; line: string | null }[];
  /**
   * It came from a blind date (#311): nobody suggested it, and its title is the
   * group's name until somebody writes what they will do (`named`).
   */
  blind?: { id: string; named: boolean };
  /** Members asked to it since its date was set (#342), and who said no. Missing when nobody is. */
  asked?: { profileId: string; no: boolean }[];
  /** Something new in your own calendar is at the same time (#343), and you haven't said you still come. */
  clash?: boolean;
  /** Your own rules a date no longer fits (#293); the app shows them. */
  ruleNotes?: { dateId: string; say: string; missing: string[] }[];
  /** What your own rules ask or tell you of a date (#296); the app shows them. */
  ruleAsks?: {
    dateId: string;
    kind: "question" | "ask" | "tell";
    say: string;
    question?: string;
    answer?: boolean;
  }[];
  /** The dates a rule of your own has a yes ready for (#299); the app sends it. */
  ruleYes?: string[];
  /** Why none is, though a rule has one: nothing tells whether you are free. */
  ruleYesOff?: "outdated" | "noCalendar";
}

/** An event whose date is set that somebody on it asks you to (#342). */
export interface EventAsk {
  id: string;
  group: { id: string; name: string };
  title: string;
  place: string | null;
  note: string | null;
  settings: EventSettings;
  /** Of a repeating one, its next time. */
  start: string;
  end: string;
  askedBy: string;
  /** Those going. */
  people: { profileId: string; name: string; avatarUrl: string | null }[];
}

/**
 * The list as the site expects it, also from an events function deployed
 * before votes existed (no mode, no candidates).
 */
function withDefaults(events: SuggestedEvent[]): SuggestedEvent[] {
  return events.map((e) => ({
    ...e,
    place: e.place ?? null,
    note: e.note ?? null,
    mode: e.mode ?? "single",
    answerBy: e.answerBy ?? null,
    candidates: e.candidates ?? [],
  }));
}

/** Every call that changes an event answers with the fresh list, put in shape here. */
async function eventsCall<T extends object = object>(
  body: Record<string, unknown>,
  errorMessage: string,
): Promise<T & { events: SuggestedEvent[] }> {
  const answer = await callFunction<T & { events?: SuggestedEvent[] }>("events", {
    body,
    errorMessage,
  });
  return { ...answer, events: withDefaults(answer.events ?? []) };
}

export function eventsQueryKey(userId: string) {
  return ["events", userId] as const;
}

/**
 * Every event you were asked about. Not persisted across reloads like the
 * groups are: it carries other people's answers, and the badge can wait a
 * moment for a fresh copy.
 */
export function eventsQuery(userId: string) {
  return queryOptions({
    queryKey: eventsQueryKey(userId),
    queryFn: async (): Promise<SuggestedEvent[]> => {
      const { events } = await eventsCall({ action: "list" }, currentMessages().api.loadEvents);
      return events;
    },
    staleTime: 30_000,
  });
}

export const eventAsksQueryKey = (userId: string) => ["event-asks", userId] as const;

/** The events you are asked to (#342), soonest first. */
export const eventAsksQuery = (userId: string) =>
  queryOptions({
    queryKey: eventAsksQueryKey(userId),
    queryFn: () => asksCall({ action: "asks" }, currentMessages().api.loadEvents),
  });

async function asksCall(body: Record<string, unknown>, errorMessage: string): Promise<EventAsk[]> {
  return (await callFunction<{ asks: EventAsk[] }>("events", { body, errorMessage })).asks;
}

/** Whether you come to one you are asked to; the ones left. */
export const answerEventAsk = (proposalId: string, yes: boolean): Promise<EventAsk[]> =>
  asksCall({ action: "ask-answer", proposalId, yes }, currentMessages().api.answerDate);

/** Members who aren't on an event whose date is set, asked whether they come (#342). */
export async function askInto(
  proposalId: string,
  members: string[],
): Promise<{ events: SuggestedEvent[] }> {
  return await eventsCall({ action: "ask-in", proposalId, members }, currentMessages().api.askIn);
}

/** You still come, though something new is at the same time (#343). */
export async function keepComing(proposalId: string): Promise<{ events: SuggestedEvent[] }> {
  return await eventsCall({ action: "clash-keep", proposalId }, currentMessages().api.answerDate);
}

/** True if a vote is waiting for your answer on any date still to come. */
export function needsYourAnswer(event: SuggestedEvent, now = Date.now()): boolean {
  if (event.status !== "pending" || event.mode !== "vote") return false;
  const you = event.invitees.find((i) => i.isYou);
  if (!you) return false;
  return event.candidates.some(
    (c) => Date.parse(c.start) > now && c.answers[you.profileId] === undefined,
  );
}

/**
 * Suggest dates to a group, to vote on. Answers with the new event's id, so
 * the suggester can go straight on to answering the dates themselves.
 */
export async function suggestEvent(input: {
  groupId: string;
  title: string;
  settings: EventSettings;
  /**
   * The dates to vote on; on a phone each with the suggester's own answer,
   * given before sending (#101). A computer's suggester answers after.
   */
  dates: { start: string; end: string; answer?: "accepted" | "maybe" }[];
  /** Optional (#84); empty is the same as none. */
  place?: string;
  note?: string;
  /** How many days everyone has to answer (#99): 1 to 7, or null for no deadline (#179). */
  answerDays?: number | null;
  /** What the event is likely to cause (#113), when the AI answered in time. */
  impact?: EventImpact;
}): Promise<{ events: SuggestedEvent[]; createdId: string }> {
  return await eventsCall<{ createdId: string }>(
    { action: "suggest", ...input },
    currentMessages().api.suggestEvent,
  );
}

/**
 * How well each of these dates would suit the group by the members'
 * important events (#119), one score from 0 to 100 per date in the order
 * given. The server combines what the members' phones shared and answers
 * only the scores, and how many members had shared anything (`counted`: with
 * none the scores say nothing); the scheduler asks before it picks a vote's
 * dates.
 */
export async function rankDates(input: {
  groupId: string;
  settings: EventSettings;
  /** What the planned event is likely to cause (#113); none scores on the timing alone. */
  profile: EventImpact | null;
  dates: { start: string; end: string }[];
}): Promise<{ scores: number[]; counted: number }> {
  return await callFunction<{ scores: number[]; counted: number }>("events", {
    body: { action: "rank-dates", ...input },
    errorMessage: currentMessages().api.loadEvents,
  });
}

/** Your answer to one of a vote's dates (or a changed one). */
export async function answerDate(
  proposalId: string,
  dateId: string,
  response: EventResponse,
): Promise<{
  events: SuggestedEvent[];
  outcome: "answered" | "scheduled" | "moved" | "undecided" | "no_date";
}> {
  return await eventsCall<{
    outcome: "answered" | "scheduled" | "moved" | "undecided" | "no_date";
  }>({ action: "answer", proposalId, dateId, response }, currentMessages().api.answerDate);
}

/** The suggester settles a vote on one of its dates. */
export async function chooseDate(
  proposalId: string,
  dateId: string,
): Promise<{ events: SuggestedEvent[] }> {
  return await eventsCall(
    { action: "choose", proposalId, dateId },
    currentMessages().api.chooseDate,
  );
}

/** The suggester gives an open vote a deadline 1 to 7 days from now, or takes it away (#179). */
export async function setVoteDeadline(
  proposalId: string,
  answerDays: number | null,
): Promise<{ events: SuggestedEvent[] }> {
  return await eventsCall(
    { action: "deadline", proposalId, answerDays },
    currentMessages().api.setDeadline,
  );
}

/**
 * The suggester reminds those still to answer an open vote, by a notification, once a day.
 * `unreached` (#339) are the profile ids it couldn't reach: no app, or the kind switched off.
 */
export async function remindVoters(
  proposalId: string,
): Promise<{ reminded: number; unreached?: string[]; events: SuggestedEvent[] }> {
  return await eventsCall<{ reminded: number; unreached?: string[] }>(
    { action: "remind", proposalId },
    currentMessages().api.remind,
  );
}

/** The suggester settles an open vote now, with the answers so far (#179). */
export async function settleVote(proposalId: string): Promise<{ events: SuggestedEvent[] }> {
  return await eventsCall({ action: "settle", proposalId }, currentMessages().api.settleVote);
}

/**
 * The suggester changes the place and the note (#84); empty clears one. On a
 * blind date (#311) anyone may, and write what they will do (`title`).
 */
export async function editEventDetails(
  proposalId: string,
  details: { place: string; note: string; title?: string },
): Promise<{ events: SuggestedEvent[] }> {
  return await eventsCall(
    { action: "edit", proposalId, ...details },
    currentMessages().api.editEvent,
  );
}

export async function cancelEvent(proposalId: string): Promise<{ events: SuggestedEvent[] }> {
  return await eventsCall({ action: "cancel", proposalId }, currentMessages().api.cancelEvent);
}

/**
 * New dates for an open vote (#240), searched on the phone with the members
 * it left out (`add`) among everyone; everyone answers again.
 */
export async function searchVoteAgain(
  proposalId: string,
  change: { add: string[]; settings: EventSettings; dates: { start: string; end: string }[] },
): Promise<{ events: SuggestedEvent[] }> {
  return await eventsCall(
    { action: "search-again", proposalId, ...change },
    currentMessages().api.searchAgain,
  );
}

/** Drop out of an event someone else suggested; it carries on without you. */
export async function leaveEvent(proposalId: string): Promise<{ events: SuggestedEvent[] }> {
  return await eventsCall({ action: "leave", proposalId }, currentMessages().api.leaveEvent);
}

/**
 * Put a scheduled event into your primary calendar now. Waits for iCloud's
 * answer, so a failure (with its reason) comes back as an error; Casy then
 * keeps trying on its own every hour.
 */
export async function addToMyCalendar(
  proposalId: string,
  calendarId: string | null = null,
): Promise<{ events: SuggestedEvent[] }> {
  return await eventsCall(
    { action: "add-to-calendar", proposalId, ...(calendarId ? { calendarId } : {}) },
    currentMessages().api.addToCalendar,
  );
}

/** A scheduled event as a calendar file, for adding by hand. */
export async function eventCalendarFile(
  proposalId: string,
): Promise<{ filename: string; ics: string }> {
  return await callFunction("events", {
    body: { action: "ics", proposalId },
    errorMessage: currentMessages().api.downloadEvent,
  });
}
