/**
 * How much one event matters for planning: its owner's own choice for it, what
 * the phone's AI guessed an all-day event takes (#310), or its calendar's level.
 */
import { DEFAULT_ZONE, offsetMinutes, wallClockToUtc } from "./timezones.ts";

export interface EventPriority {
  start_at: string;
  end_at: string;
  priority: string;
}

/** The levels a whole calendar can have. */
export const levels = new Set(["free", "skip", "normal", "never"]);
/**
 * One event's: also "day", only its working hours, and "maybe", might not be
 * taken at all, which a meeting may be suggested on when nothing better comes.
 */
export const eventLevels = new Set([...levels, "day", "maybe"]);
/** What the phone may say an all-day event takes; the server never learns why. */
export const guesses = new Set(["free", "day", "maybe", "normal"]);

export function eventKey(start: string, end: string) {
  return Date.parse(start) + "/" + Date.parse(end);
}

// A cache row id changes on sync. Match only a unique span on the same
// calendar. Two indistinguishable events must never be freed together.
export function overrides(rows: EventPriority[]) {
  return new Map(rows.map((r) => [eventKey(r.start_at, r.end_at), r.priority]));
}

export function duplicates(rows: { source_id: string; start_at: string; end_at: string }[]) {
  const seen = new Set<string>();
  const repeated = new Set<string>();
  for (const r of rows) {
    const key = r.source_id + "/" + eventKey(r.start_at, r.end_at);
    if (seen.has(key)) repeated.add(key);
    seen.add(key);
  }
  return repeated;
}

export function priorityFor(
  source: string,
  start: string,
  end: string,
  choices: Map<string, string> | undefined,
  repeated: Set<string>,
) {
  const key = eventKey(start, end);
  return repeated.has(source + "/" + key) ? undefined : choices?.get(key);
}

/**
 * The level that counts. A guess only ever speaks for a calendar its owner has
 * left at normal: one set to "never" is never opened by a guess, and in one
 * they would skip anyway only a plain note is less than that.
 */
export function levelOf(
  own: string | undefined,
  guess: string | null | undefined,
  calendar: string,
): string {
  if (own) return own;
  if (guess && calendar === "normal") return guess;
  return guess === "free" && calendar === "skip" ? "free" : calendar;
}

/** From one Danish midnight to the next: a single all-day event. */
export function isOneWholeDay(start: string, end: string): boolean {
  const from = Date.parse(start);
  const to = Date.parse(end);
  const midnight = (at: number) =>
    (at + offsetMinutes(DEFAULT_ZONE, at) * 60_000) % (24 * 3600_000) === 0;
  return to - from <= 25 * 3600_000 && to > from && midnight(from) && midnight(to);
}

/** What "day" takes: Danish time, on each day it covers. The app draws the same hours. */
export const DAYTIME = { from: 8, to: 17 };

/** The working hours of each day in [start, end), as the times they are. */
export function daytimeOf(start: string, end: string): { start: string; end: string }[] {
  const from = Date.parse(start);
  const to = Date.parse(end);
  const out: { start: string; end: string }[] = [];
  const local = new Date(from + offsetMinutes(DEFAULT_ZONE, from) * 60_000);
  for (let i = 0; ; i++) {
    const day = new Date(
      Date.UTC(local.getUTCFullYear(), local.getUTCMonth(), local.getUTCDate() + i),
    );
    const at = (hour: number) =>
      wallClockToUtc(
        DEFAULT_ZONE,
        day.getUTCFullYear(),
        day.getUTCMonth() + 1,
        day.getUTCDate(),
        hour,
      ).getTime();
    if (at(0) >= to) return out;
    const s = Math.max(from, at(DAYTIME.from));
    const e = Math.min(to, at(DAYTIME.to));
    if (e > s) out.push({ start: new Date(s).toISOString(), end: new Date(e).toISOString() });
  }
}
