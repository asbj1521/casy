/**
 * The rules for suggested events that are worth testing on their own: what
 * counts as valid search settings, what counts as a sensible date, and which
 * of an event's dates is the one on offer.
 *
 * isEventSettings mirrors src/lib/eventSearch.ts, which the browser uses to
 * run the search. Edge Functions can't import from src/, so the shape is
 * written out twice; this copy is the one that decides what gets stored.
 */
import { cleanText } from "./text.ts";

/** Longest event title we keep, matching the check constraint on the table. */
export const MAX_EVENT_TITLE_LENGTH = 60;

/** Longest span a date may cover: a 30-day vacation plus a little slack. */
const MAX_SPAN_MS = 31 * 24 * 60 * 60 * 1000;
/** How far ahead a date may be: the scheduling page searches about a year. */
const MAX_AHEAD_MS = 400 * 24 * 60 * 60 * 1000;

const int = (v: unknown, min: number, max: number): v is number =>
  typeof v === "number" && Number.isInteger(v) && v >= min && v <= max;

/** True if `value` is search settings in one of the three known shapes. */
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * Who an event is for (#89), as src/lib/eventSearch.ts's isPeopleSettings
 * says: 1 to 20 distinct members (profile ids), the optional ones among
 * them, and "at least" (meetings only) from 1 to the number required. Ids
 * must be UUIDs here: they are written to the database as such.
 */
export function isPeopleSettings(value: unknown, kind: unknown): boolean {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const p = value as Record<string, unknown>;
  const ids = (v: unknown): v is string[] =>
    Array.isArray(v) && v.every((x) => typeof x === "string" && UUID.test(x));
  if (!ids(p.members) || !ids(p.optional)) return false;
  const members = new Set(p.members.map((id) => id.toLowerCase()));
  if (members.size !== p.members.length || members.size < 1 || members.size > 20) return false;
  if (new Set(p.optional).size !== p.optional.length) return false;
  if (!p.optional.every((id) => members.has(id.toLowerCase()))) return false;
  if (p.atLeast === undefined) return true;
  return kind === "single" && int(p.atLeast, 1, members.size - p.optional.length);
}

/**
 * A meeting's start window (#133), as src/lib/eventSearch.ts's isStartWindow
 * says: minutes after midnight, whole half hours within one day, from before to.
 */
export function isStartWindow(value: unknown): boolean {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const { from, to } = value as Record<string, unknown>;
  const step = (v: unknown): v is number => int(v, 0, 24 * 60 - 30) && v % 30 === 0;
  return step(from) && step(to) && from < to;
}

/**
 * A meeting that repeats every week (#94), as src/lib/eventSearch.ts's
 * isRepeatSettings says: what a week someone can't make does, "meet" or "cancel",
 * and with "cancel" how many must be able for a week to go ahead (`atLeast`).
 */
export function isRepeatSettings(value: unknown): boolean {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const r = value as Record<string, unknown>;
  const int = (v: unknown, min: number, max: number) =>
    typeof v === "number" && Number.isInteger(v) && v >= min && v <= max;
  return (
    (r.every === "day" || r.every === "week" || r.every === "month" || r.every === "year") &&
    (r.interval === undefined || int(r.interval, 1, 99)) &&
    (r.monthBy === undefined || r.monthBy === "weekday" || r.monthBy === "date") &&
    (r.days === undefined ||
      (Array.isArray(r.days) && r.days.length <= 7 && r.days.every((d) => int(d, 0, 6)))) &&
    (r.clash === "meet" || r.clash === "cancel") &&
    (r.atLeast === undefined ||
      (typeof r.atLeast === "number" &&
        Number.isInteger(r.atLeast) &&
        r.atLeast >= 1 &&
        r.atLeast <= 100))
  );
}

/** A zone's name as an IANA id looks ("Europe/London", "UTC"), as the page checks it (#94). */
export function isTimeZoneName(value: unknown): boolean {
  return typeof value === "string" && /^[A-Za-z]+(?:\/[A-Za-z0-9_+-]+){0,2}$/.test(value);
}

export function isEventSettings(value: unknown): boolean {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const s = value as Record<string, unknown>;
  if (s.people !== undefined && !isPeopleSettings(s.people, s.kind)) return false;
  // The group's home zone the plan was searched in (#94); omitted = Copenhagen.
  if (s.timeZone !== undefined && !isTimeZoneName(s.timeZone)) return false;
  switch (s.kind) {
    case "single":
      return (
        int(s.durationMinutes, 1, 24 * 60) &&
        int(s.startHour, 0, 23) &&
        (s.anyTime === undefined || typeof s.anyTime === "boolean") &&
        (s.startWindow === undefined || isStartWindow(s.startWindow)) &&
        (s.allowedDays === undefined ||
          (Array.isArray(s.allowedDays) &&
            s.allowedDays.length <= 7 &&
            s.allowedDays.every((d) => int(d, 0, 6)))) &&
        (s.repeat === undefined || isRepeatSettings(s.repeat))
      );
    case "trip": {
      const shape = s.shape as Record<string, unknown> | undefined;
      return (
        !!shape &&
        typeof shape === "object" &&
        int(shape.anchorDow, 0, 6) &&
        int(shape.spanDays, 1, 7) &&
        int(shape.startHour, 0, 23) &&
        int(shape.endHour, 0, 24)
      );
    }
    case "vacation":
      return int(s.days, 1, 30);
    default:
      return false;
  }
}

/**
 * A date as sent by a browser, or null if it isn't one worth storing: both
 * ends valid ISO instants, the end after the start and not already over, no
 * longer than a month, and within the year or so the app searches.
 */
export function parseEventDate(
  raw: unknown,
  now = Date.now(),
): { start: string; end: string } | null {
  if (!raw || typeof raw !== "object") return null;
  const { start, end } = raw as Record<string, unknown>;
  if (typeof start !== "string" || typeof end !== "string") return null;
  const s = Date.parse(start);
  const e = Date.parse(end);
  if (!Number.isFinite(s) || !Number.isFinite(e)) return null;
  if (e <= s || e <= now || e - s > MAX_SPAN_MS || s > now + MAX_AHEAD_MS) return null;
  return { start: new Date(s).toISOString(), end: new Date(e).toISOString() };
}

/** An event title as it should be stored, or null if nothing is left of it. */
export function cleanEventTitle(raw: unknown): string | null {
  return cleanText(raw, MAX_EVENT_TITLE_LENGTH);
}

/** Longest place and note kept (#84), matching the table's check constraints. */
export const MAX_PLACE_LENGTH = 100;
export const MAX_NOTE_LENGTH = 500;

/**
 * An event's place or note as it should be stored: tidied like a title, null
 * when empty or missing (it is optional). Undefined only when `raw` is
 * something no browser of ours sends, which the caller refuses.
 */
export function cleanEventDetail(raw: unknown, maxLength: number): string | null | undefined {
  if (raw === undefined || raw === null) return null;
  if (typeof raw !== "string") return undefined;
  return cleanText(raw, maxLength);
}

/** The most dates one vote may offer: what anyone swipes through in one go. */
export const MAX_CANDIDATES = 10;

/**
 * How long a vote waits for everyone's answers before deciding with what it
 * has, for an app from before #179, which sends no choice.
 */
export const VOTE_ANSWER_MS = 3 * 24 * 60 * 60 * 1000;

/**
 * When a vote stops waiting for answers (#99, #179), as the suggester chose:
 * `null` is no deadline (settled once everyone has answered, the default
 * since #179), a whole number from 1 to 7 is that many days from `now`, and
 * missing is the old default of 3 days. Anything else is undefined, refused
 * by the caller.
 */
export function voteAnswerBy(raw: unknown, now: number): string | null | undefined {
  if (raw === null) return null;
  if (raw === undefined) return new Date(now + VOTE_ANSWER_MS).toISOString();
  if (typeof raw !== "number" || !Number.isInteger(raw) || raw < 1 || raw > 7) return undefined;
  return new Date(now + raw * 24 * 60 * 60 * 1000).toISOString();
}

/**
 * The suggester's own answer to a date, given before sending (#101): only
 * "can" or "can, but rather not", since a date they can't make isn't sent.
 */
export type SuggesterAnswer = "accepted" | "maybe";

/** A vote's date as stored: its times, and the suggester's answer if given. */
export interface CandidateDateInput {
  start: string;
  end: string;
  answer?: SuggesterAnswer;
}

/**
 * A vote's candidate dates as sent by a browser, or null if they aren't worth
 * storing: one to MAX_CANDIDATES dates, each one parseEventDate keeps, none
 * starting at the same moment as another, each with no answer or one of the
 * suggester's two (#101). Sorted by start.
 */
export function parseCandidateDates(raw: unknown, now = Date.now()): CandidateDateInput[] | null {
  if (!Array.isArray(raw) || raw.length === 0 || raw.length > MAX_CANDIDATES) return null;
  const dates: CandidateDateInput[] = [];
  for (const item of raw) {
    const date = parseEventDate(item, now);
    if (!date || dates.some((d) => d.start === date.start)) return null;
    const answer = (item as { answer?: unknown }).answer;
    if (answer === undefined) {
      dates.push(date);
    } else if (answer === "accepted" || answer === "maybe") {
      dates.push({ ...date, answer });
    } else {
      return null;
    }
  }
  return dates.sort((a, b) => Date.parse(a.start) - Date.parse(b.start));
}

/** An event's way of offering dates: one at a time, or several to vote on (#74). */
export type EventMode = "single" | "vote";

/**
 * The date on offer, as the database's event_current_date says: for a vote,
 * the date chosen (none until it is decided); otherwise the newest one nobody
 * declined, null once every date was declined. A chosen date wins either way,
 * so callers that only see scheduled events need not know the mode.
 */
export function currentDate<
  D extends { declined_at: string | null; created_at: string; chosen_at?: string | null },
>(dates: D[], mode: EventMode = "single"): D | null {
  const chosen = dates.find((d) => d.chosen_at);
  if (chosen) return chosen;
  if (mode === "vote") return null;
  return dates
    .filter((d) => d.declined_at === null)
    .reduce<D | null>(
      (newest, d) =>
        !newest || Date.parse(d.created_at) > Date.parse(newest.created_at) ? d : newest,
      null,
    );
}

/** Most members one search may add (#240): a group holds 20. */
const MAX_ADDED = 19;

/** The members a search adds (#240): ids, each once, lower case; null if it isn't that. */
export function parseMemberIds(raw: unknown): string[] | null {
  if (raw === undefined) return [];
  if (!Array.isArray(raw) || raw.length > MAX_ADDED) return null;
  const ids = raw.map((id) => (typeof id === "string" ? id.trim().toLowerCase() : ""));
  if (ids.some((id) => !UUID.test(id))) return null;
  return [...new Set(ids)];
}

/**
 * The settings a vote searched again keeps (#240): the search's own, with who
 * it is for made to match who is invited now. Everyone in the group is said by
 * naming nobody, as when suggesting (invitedMembers); anyone left out is named,
 * keeping those who were optional optional.
 */
export function settingsFor(raw: unknown, invited: string[], group: string[]): unknown {
  const settings = { ...(raw as Record<string, unknown>) };
  const people = settings.people as { optional?: string[]; atLeast?: number } | undefined;
  const all = group.every((id) => invited.includes(id));
  if (all && !people?.optional?.length && people?.atLeast === undefined) {
    delete settings.people;
    return settings;
  }
  settings.people = {
    ...people,
    members: invited,
    optional: (people?.optional ?? []).filter((id) => invited.includes(id)),
  };
  return settings;
}
