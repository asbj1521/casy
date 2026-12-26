/**
 * One search, described as data: what kind of event, and its shape.
 *
 * The scheduling page runs it whenever its settings change, and a
 * suggested event keeps the same settings so that when someone declines a
 * date, their browser can run the exact same search again from the day after.
 * Keeping both on this one function is what stops the replacement date from
 * being found by slightly different rules than the first one was.
 */
import {
  findBestDaySpan,
  findMeetingSlot,
  findWeeklySpan,
  type MultiDayResult,
  type WeeklySpanShape,
} from "@/lib/availability";
import { isUnnamed } from "@/lib/unnamed";
import { APP_TIME_ZONE, startOfMonth } from "@/lib/zone";
import type { Participant } from "@/types";

/**
 * Where every search looks: from the 1st of this month through twelve whole
 * months, in APP_TIME_ZONE. Group calendars are fetched for exactly this
 * range (the server keeps a week back to a year ahead, syncWindow.ts), and
 * the example groups are generated for the same months.
 */
const THIS_MONTH = startOfMonth(Date.now(), APP_TIME_ZONE);
export const SEARCH_MONTHS = 12;
export const SEARCH_WINDOW = {
  start: new Date(THIS_MONTH).toISOString(),
  end: new Date(startOfMonth(THIS_MONTH, APP_TIME_ZONE, SEARCH_MONTHS)).toISOString(),
};

/**
 * How far My calendar scrolls in the app (#231), longer than anything is searched
 * or synced: what lies past the search is read from the phone and stays on it, with
 * the holidays. Under the four years EventKit reads at once. Only ever for looking at.
 */
export const APP_CALENDAR_MONTHS = 36;
export const APP_CALENDAR_END = new Date(
  startOfMonth(THIS_MONTH, APP_TIME_ZONE, APP_CALENDAR_MONTHS),
).toISOString();

/**
 * The hours "any time" may place a meeting within: not overnight, even for
 * someone who happens to be free then. The longest selectable meeting
 * (12 hours, see DURATION_VALUES in SchedulerSettings.tsx) exactly fills this
 * window, so it never makes a fully-free day unreachable.
 */
export const ANY_TIME_EARLIEST_HOUR = 10;
export const ANY_TIME_LATEST_HOUR = 22;

/**
 * When a meeting may start (#133), in minutes after local midnight, both
 * ends included: dinner "between 18:00 and 21:00" is { from: 1080, to: 1260 }.
 * Only Planlæg med AI sets one, from an occasion or a part of the day when no
 * exact time was said; the earliest start that works wins, on the hour or the
 * half hour (START_STEP_MINUTES).
 */
export interface StartWindow {
  from: number;
  to: number;
}

/** A start window's starts land on the hour or the half hour. */
export const START_STEP_MINUTES = 30;

/** True if `value` is a start window: whole half hours within one day, `from` before `to`. */
export function isStartWindow(value: unknown): value is StartWindow {
  if (!value || typeof value !== "object") return false;
  const { from, to } = value as Record<string, unknown>;
  const step = (v: unknown): v is number =>
    typeof v === "number" &&
    isInt(v, 0, 24 * 60 - START_STEP_MINUTES) &&
    v % START_STEP_MINUTES === 0;
  return step(from) && step(to) && from < to;
}

/**
 * Who an event is for (#89), when not simply everyone in the group, each as
 * a profile id. Everyone in `members` is invited; those also in `optional`
 * are invited and shown, but their calendars never block a date and their
 * "no" never decides a vote. `atLeast` (meetings only) is enough: a date
 * works once that many of the required members (members not optional) can
 * come. Members with no calendar in Casy count as able: they answer by hand.
 */
export interface PeopleSettings {
  members: string[];
  optional: string[];
  atLeast?: number;
}

/**
 * A meeting that repeats (#94): every week from the agreed date, at the same
 * local time. `clash` is what a week someone can't make does: "meet" keeps it
 * (the week is flagged), "cancel" calls it off when too few can come.
 */
interface RepeatSettings {
  /** Every `interval` days, weeks, months or years (1 when left out). */
  every: "day" | "week" | "month" | "year";
  interval?: number;
  /** A monthly one: the same weekday of the month ("første fredag") or the same date. */
  monthBy?: "weekday" | "date";
  /** A daily one on these weekdays only (0 is Sunday): "hverdage". */
  days?: number[];
  clash: "meet" | "cancel";
  /** With "cancel": how many must be able for a week to go ahead. */
  atLeast?: number;
}

/** True if `value` is a meeting's repeat (#94), as the server checks it. */
function isRepeatSettings(value: unknown): value is RepeatSettings {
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

export type EventSettings = (
  | {
      kind: "single";
      durationMinutes: number;
      startHour: number;
      /**
       * Ignore startHour and search the day's 10:00-22:00 window for a free
       * stretch this long, wherever it falls, instead of a fixed time
       * everyone must be free at.
       */
      anyTime?: boolean;
      /**
       * Start at a moment in this window that suits (#133), instead of at
       * startHour: the one closest to startHour (#173), which is the
       * window's first hour when the AI set it, its middle when set by hand.
       */
      startWindow?: StartWindow;
      /** Local days of week to search (0 = Sun … 6 = Sat); omitted = every day. */
      allowedDays?: number[];
      /** Every week at the agreed date's weekday and time (#94); omitted = once. */
      repeat?: RepeatSettings;
    }
  | { kind: "trip"; shape: WeeklySpanShape }
  | { kind: "vacation"; days: number }
) & {
  /** Omitted: everyone in the group, all required. */
  people?: PeopleSettings;
  /** The group's home zone it was searched in (#94); omitted = Copenhagen. */
  timeZone?: string;
};

/**
 * Who a search looks at, and how many of them are enough: the required
 * members among `participants` (the group's members with a calendar), and
 * the quorum among those. Members with no calendar are not in
 * `participants`; a required one counts as able, so the quorum asked of the
 * others shrinks by one for each. Those who came without a name (unnamed.ts)
 * are searched as long as some required member isn't among the rest: which of
 * them they are isn't known, so none is left out. No quorum (undefined): everyone searched
 * must be free, as before.
 */
export function peopleForSearch(
  participants: Participant[],
  people: PeopleSettings | undefined,
): { searched: Participant[]; quorum: number | undefined } {
  if (!people) return { searched: participants, quorum: undefined };
  const optional = new Set(people.optional);
  const required = people.members.filter((id) => !optional.has(id));
  const requiredSet = new Set(required);
  const known = new Set(participants.map((p) => p.profileId));
  const someUnnamed = required.some((id) => !known.has(id));
  const searched = participants.filter((p) =>
    isUnnamed(p.profileId) ? someUnnamed : requiredSet.has(p.profileId),
  );
  if (people.atLeast === undefined) return { searched, quorum: undefined };
  const withoutCalendar = Math.max(0, required.length - searched.length);
  const quorum = Math.max(0, people.atLeast - withoutCalendar);
  return { searched, quorum: quorum >= searched.length ? undefined : quorum };
}

/**
 * The best date for `settings` on or after `searchStart`. A single meeting
 * reports what people would skip, if it's worth skipping anything at all
 * (findMeetingSlot); multi-day spans report the work/school the dates would
 * need time off from.
 */
export function findEventSlot(
  allParticipants: Participant[],
  settings: EventSettings,
  searchStart: string,
  searchEnd: string,
  timeZone: string,
): MultiDayResult {
  // Only the required members are searched; "at least N" is for meetings.
  const { searched: participants, quorum } = peopleForSearch(allParticipants, settings.people);
  switch (settings.kind) {
    case "single":
      return findMeetingSlot({
        participants,
        quorum,
        durationMinutes: settings.durationMinutes,
        searchStart,
        searchEnd,
        timeZone,
        constraints: settings.startWindow
          ? // Any start within the window: the meeting may begin as late as
            // its last minute and then runs its full length, past midnight
            // too, so the allowed window ends one meeting after it.
            {
              earliestHour: settings.startWindow.from / 60,
              latestHour: (settings.startWindow.to + settings.durationMinutes) / 60,
              allowedDays: settings.allowedDays,
              startStepMinutes: START_STEP_MINUTES,
              preferredHour: settings.startHour,
            }
          : settings.anyTime
            ? // Nobody cares what time it starts, but not the middle of the
              // night: the allowed window is 10:00-22:00, and the engine finds
              // the earliest free stretch long enough within it.
              {
                earliestHour: ANY_TIME_EARLIEST_HOUR,
                latestHour: ANY_TIME_LATEST_HOUR,
                allowedDays: settings.allowedDays,
              }
            : {
                // A fixed meeting time: the allowed window is exactly one
                // meeting long, so only days the whole group is free at that
                // hour qualify. Not capped at 24, so a night out can run past
                // midnight.
                earliestHour: settings.startHour,
                latestHour: settings.startHour + settings.durationMinutes / 60,
                allowedDays: settings.allowedDays,
              },
      });
    case "trip":
      return findWeeklySpan(participants, settings.shape, searchStart, searchEnd, timeZone);
    case "vacation":
      return findBestDaySpan(participants, settings.days, searchStart, searchEnd, timeZone);
  }
}

const isInt = (v: unknown, min: number, max: number) =>
  typeof v === "number" && Number.isInteger(v) && v >= min && v <= max;

/**
 * True if `value` is a well-formed PeopleSettings: 1 to 20 distinct members,
 * the optional ones among them, and "at least" between 1 and the number
 * required (meetings only). Mirrored by the server (_shared/events.ts).
 */
function isPeopleSettings(value: unknown, kind: unknown): value is PeopleSettings {
  if (!value || typeof value !== "object") return false;
  const p = value as Record<string, unknown>;
  const ids = (v: unknown): v is string[] =>
    Array.isArray(v) && v.every((x) => typeof x === "string" && x.length > 0 && x.length <= 64);
  if (!ids(p.members) || !ids(p.optional)) return false;
  const members = new Set(p.members);
  if (members.size !== p.members.length || members.size < 1 || members.size > 20) return false;
  if (new Set(p.optional).size !== p.optional.length) return false;
  if (!p.optional.every((id) => members.has(id))) return false;
  if (p.atLeast === undefined) return true;
  const required = members.size - p.optional.length;
  return kind === "single" && isInt(p.atLeast, 1, required);
}

/** True if `value` is a well-formed EventSettings (for data read back from the server). */
export function isEventSettings(value: unknown): value is EventSettings {
  if (!value || typeof value !== "object") return false;
  const s = value as Record<string, unknown>;
  if (s.people !== undefined && !isPeopleSettings(s.people, s.kind)) return false;
  // The group's home zone the plan was searched in (#94), as the server checks it.
  if (
    s.timeZone !== undefined &&
    !(typeof s.timeZone === "string" && /^[A-Za-z]+(?:\/[A-Za-z0-9_+-]+){0,2}$/.test(s.timeZone))
  ) {
    return false;
  }
  const int = isInt;
  switch (s.kind) {
    case "single":
      return (
        int(s.durationMinutes, 1, 24 * 60) &&
        int(s.startHour, 0, 23) &&
        (s.anyTime === undefined || typeof s.anyTime === "boolean") &&
        (s.startWindow === undefined || isStartWindow(s.startWindow)) &&
        (s.allowedDays === undefined ||
          (Array.isArray(s.allowedDays) && s.allowedDays.every((d) => int(d, 0, 6)))) &&
        (s.repeat === undefined || isRepeatSettings(s.repeat))
      );
    case "trip": {
      const shape = s.shape as Record<string, unknown> | undefined;
      return (
        !!shape &&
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
