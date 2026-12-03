/**
 * Weekly meetings once agreed (#94): the weeks of a series and what each one
 * comes to. The app's CasyCore Repeat.swift draws the same weeks; this side
 * watches them. A series is an event whose settings say `repeat`; its agreed
 * date is its first week, and every week after is at the same local time.
 *
 * Watched (calendar-sync's scheduled run, at most hourly a series): the next
 * SERIES_WEEKS_AHEAD weeks not yet over. A week someone required can't make
 * is flagged and the group told once; with `clash: "cancel"` a week too few
 * can make is called off, also told once.
 */
import { DEFAULT_ZONE, offsetMinutes, wallClockToUtc } from "./timezones.ts";

/** How many weeks of a series are watched (and kept in calendars) at once. */
export const SERIES_WEEKS_AHEAD = 4;
/** A series is looked at again at most this often. */
export const SERIES_CHECK_EVERY_MS = 55 * 60_000;

const DAY_MS = 86_400_000;
const WEEK_MS = 7 * DAY_MS;

/** The same local time `weeks` weeks on: 18:00 stays 18:00 across summer time. */
export function weekLater(ms: number, weeks: number, zone = DEFAULT_ZONE): number {
  const local = new Date(ms + offsetMinutes(zone, ms) * 60_000);
  return wallClockToUtc(
    zone,
    local.getUTCFullYear(),
    local.getUTCMonth() + 1,
    local.getUTCDate() + 7 * weeks,
    local.getUTCHours(),
    local.getUTCMinutes(),
  ).getTime();
}

/** The next SERIES_WEEKS_AHEAD weeks of a series not yet over at `now`. */
export function seriesWeeks(
  start: number,
  end: number,
  now: number,
  zone = DEFAULT_ZONE,
): { start: number; end: number }[] {
  let k = now > end ? Math.max(0, Math.floor((now - end) / WEEK_MS) - 1) : 0;
  const out: { start: number; end: number }[] = [];
  while (out.length < SERIES_WEEKS_AHEAD) {
    const s = weekLater(start, k, zone);
    const e = s + (end - start);
    if (e > now) out.push({ start: s, end: e });
    k++;
  }
  return out;
}

export interface Block {
  start: string;
  end: string;
  priority?: string;
}

/**
 * Whether someone's blocks keep them from a week: anything over it that they
 * wouldn't skip, except the week itself (Casy's own copy of the event in
 * their calendar, the same start and end).
 */
export function cantMake(blocks: Block[], week: { start: number; end: number }): boolean {
  return blocks.some((b) => {
    if (b.priority === "skip") return false;
    const s = Date.parse(b.start);
    const e = Date.parse(b.end);
    if (s === week.start && e === week.end) return false;
    return s < week.end && e > week.start;
  });
}

/** How many must come for a week to go ahead: the vote's "at least", else everyone required. */
export function weekQuorum(required: number, atLeast: number | undefined): number {
  return Math.min(required, atLeast ?? required);
}

export type WeekNews = "clash" | "cancelled" | null;

/**
 * What a week's check comes to, against what was known: who can't, whether it
 * is called off, and the one thing to tell the group, if any (a cancelled week
 * once, else a new clash once).
 */
export function judgeWeek(
  cant: string[],
  required: number,
  atLeast: number | undefined,
  clash: "meet" | "cancel",
  known: { cancelled: boolean; told: boolean } | null,
): { cancelled: boolean; news: WeekNews } {
  const cancelled =
    known?.cancelled === true ||
    (clash === "cancel" && required - cant.length < weekQuorum(required, atLeast));
  if (cancelled && !known?.cancelled) return { cancelled, news: "cancelled" };
  if (!cancelled && cant.length > 0 && !known?.told) return { cancelled, news: "clash" };
  return { cancelled, news: null };
}
