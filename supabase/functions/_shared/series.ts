/**
 * Repeating meetings once agreed (#94): the times of a series and what each
 * one comes to. The app's CasyCore Repeat.swift draws the same times; this
 * side watches them. A series is an event whose settings say `repeat`; its
 * agreed date is its first time, and every time after is at the same local
 * time, as its rule says (every day, week, month or year, or every few).
 *
 * Watched (calendar-sync's scheduled run, at most hourly a series): the next
 * times not yet over (seriesTimes). A time someone required can't make is
 * flagged and the group told once; with `clash: "cancel"` a time too few can
 * make is called off, also told once. ("Week" in names below is one time.)
 */
import { DEFAULT_ZONE, offsetMinutes, wallClockToUtc } from "./timezones.ts";

/** At least this many times of a series are watched (and kept in calendars) at once… */
export const SERIES_AHEAD = 4;
/** …and every time in the next four weeks (a daily one), but nothing a year off. */
const SERIES_AHEAD_MS = 28 * 86_400_000;
const SERIES_MOST_MS = 366 * 86_400_000;
/** A series is looked at again at most this often. */
export const SERIES_CHECK_EVERY_MS = 55 * 60_000;

const DAY_MS = 86_400_000;

/**
 * How a series repeats (#94): every `interval` days, weeks, months or years
 * from its agreed date. A monthly one falls on the same weekday of the month
 * ("første fredag", `monthBy: "weekday"`, the 5th of a weekday meaning the
 * last) or the same date ("den 12."; a month without it, or a year without
 * 29 February, is skipped, as calendars do). A daily one may keep to some
 * weekdays (`days`, 0 is Sunday): "hverdage".
 */
export interface RepeatRule {
  every: "day" | "week" | "month" | "year";
  interval?: number;
  monthBy?: "weekday" | "date";
  days?: number[];
}

const WEEKLY: RepeatRule = { every: "week" };

function local(ms: number, zone: string) {
  const d = new Date(ms + offsetMinutes(zone, ms) * 60_000);
  return {
    y: d.getUTCFullYear(),
    m: d.getUTCMonth() + 1,
    d: d.getUTCDate(),
    h: d.getUTCHours(),
    min: d.getUTCMinutes(),
    dow: d.getUTCDay(),
  };
}

const daysIn = (y: number, m: number) => new Date(Date.UTC(y, m, 0)).getUTCDate();

/**
 * The `k`th time of a series on from its first (`start`), at the same local
 * time in its zone: 18:00 stays 18:00 across summer time. Skips nothing
 * (a missing date comes out as the month's last day): `repeatKeeps` says
 * which times count.
 */
export function repeatAt(
  start: number,
  k: number,
  rule: RepeatRule = WEEKLY,
  zone = DEFAULT_ZONE,
): number {
  const t = local(start, zone);
  const step = k * Math.max(1, rule.interval ?? 1);
  const at = (y: number, m: number, d: number) =>
    wallClockToUtc(zone, y, m, d, t.h, t.min).getTime();
  switch (rule.every) {
    case "day":
      return at(t.y, t.m, t.d + step);
    case "week":
      return at(t.y, t.m, t.d + 7 * step);
    case "year":
      return at(t.y + step, t.m, Math.min(t.d, daysIn(t.y + step, t.m)));
    case "month": {
      const months = t.y * 12 + (t.m - 1) + step;
      const y = Math.floor(months / 12);
      const m = (months % 12) + 1;
      if (rule.monthBy === "date") return at(y, m, Math.min(t.d, daysIn(y, m)));
      // The nth weekday of the month: the first Friday, ..., the 5th = the last.
      const nth = Math.floor((t.d - 1) / 7);
      const firstDow = new Date(Date.UTC(y, m - 1, 1)).getUTCDay();
      let d = 1 + ((t.dow - firstDow + 7) % 7) + 7 * Math.min(nth, 3);
      if (nth >= 4) while (d + 7 <= daysIn(y, m)) d += 7;
      return at(y, m, d);
    }
  }
}

/** The same local time `weeks` weeks on (a weekly series' `repeatAt`). */
export function weekLater(ms: number, weeks: number, zone = DEFAULT_ZONE): number {
  return repeatAt(ms, weeks, WEEKLY, zone);
}

/**
 * Whether `repeatAt`'s time counts: a daily series keeps to its days, and a
 * month or year without the first time's date is skipped.
 */
export function repeatKeeps(
  start: number,
  ms: number,
  rule: RepeatRule = WEEKLY,
  zone = DEFAULT_ZONE,
): boolean {
  if (rule.every === "day") return !rule.days || rule.days.includes(local(ms, zone).dow);
  if (rule.every === "year" || (rule.every === "month" && rule.monthBy === "date")) {
    return local(ms, zone).d === local(start, zone).d;
  }
  return true;
}

/** The longest a step can be, so a jump towards `now` never overshoots. */
function longestStep(rule: RepeatRule): number {
  const unit = { day: 1, week: 7, month: 31, year: 366 }[rule.every] * DAY_MS;
  return unit * Math.max(1, rule.interval ?? 1);
}

/**
 * The coming times of a series not yet over at `now`: at least
 * SERIES_AHEAD, and all in the next four weeks, never more than a year off
 * (a yearly series: the next one).
 */
export function seriesTimes(
  start: number,
  end: number,
  now: number,
  zone = DEFAULT_ZONE,
  rule: RepeatRule = WEEKLY,
): { start: number; end: number }[] {
  let k = now > end ? Math.max(0, Math.floor((now - end) / longestStep(rule)) - 1) : 0;
  const out: { start: number; end: number }[] = [];
  for (let tries = 0; tries < 2000; tries++, k++) {
    const s = repeatAt(start, k, rule, zone);
    const e = s + (end - start);
    if (e <= now || !repeatKeeps(start, s, rule, zone)) continue;
    const enough = out.length >= SERIES_AHEAD && s >= now + SERIES_AHEAD_MS;
    if (out.length > 0 && (enough || s > now + SERIES_MOST_MS)) break;
    out.push({ start: s, end: e });
  }
  return out;
}

/**
 * A series' rule as calendars say a repeat (iCalendar's RRULE, EventKit's
 * recurrence rule): how often, every how many, and on which days. "Hverdage"
 * is weekly on those days; a monthly weekday is its place in the month
 * ("1FR", the last "-1FR"); a monthly date its day of the month.
 */
export interface Recurrence {
  freq: "daily" | "weekly" | "monthly" | "yearly";
  interval: number;
  byDay?: { dow: number; nth?: number }[];
  byMonthDay?: number;
}

export function recurrenceOf(rule: RepeatRule, start: number, zone = DEFAULT_ZONE): Recurrence {
  const t = local(start, zone);
  const interval = Math.max(1, rule.interval ?? 1);
  switch (rule.every) {
    case "day":
      return rule.days
        ? { freq: "weekly", interval: 1, byDay: rule.days.map((dow) => ({ dow })) }
        : { freq: "daily", interval };
    case "week":
      return { freq: "weekly", interval };
    case "year":
      return { freq: "yearly", interval };
    case "month": {
      if (rule.monthBy === "date") return { freq: "monthly", interval, byMonthDay: t.d };
      const nth = Math.floor((t.d - 1) / 7) + 1;
      return { freq: "monthly", interval, byDay: [{ dow: t.dow, nth: nth >= 5 ? -1 : nth }] };
    }
  }
}

const RRULE_DAYS = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"];

/** The RRULE line's value, up to `until` (an UTC stamp, "20261124T180000Z"). */
export function rruleOf(r: Recurrence, until: string): string {
  return [
    `FREQ=${r.freq.toUpperCase()}`,
    ...(r.interval > 1 ? [`INTERVAL=${r.interval}`] : []),
    ...(r.byDay
      ? [`BYDAY=${r.byDay.map((d) => `${d.nth ?? ""}${RRULE_DAYS[d.dow]}`).join(",")}`]
      : []),
    ...(r.byMonthDay ? [`BYMONTHDAY=${r.byMonthDay}`] : []),
    `UNTIL=${until}`,
  ].join(";");
}

/** A series' rule, as its settings say it (an older weekly one says only "week"). */
export function ruleOf(value: unknown): RepeatRule {
  const repeat = (value && typeof value === "object" ? value : {}) as Record<string, unknown>;
  const every =
    repeat.every === "day" || repeat.every === "month" || repeat.every === "year"
      ? repeat.every
      : "week";
  const interval = typeof repeat.interval === "number" && repeat.interval > 1 ? repeat.interval : 1;
  const days = Array.isArray(repeat.days) ? (repeat.days as number[]) : [];
  return {
    every,
    ...(interval > 1 ? { interval } : {}),
    ...(every === "month" && repeat.monthBy === "date" ? { monthBy: "date" as const } : {}),
    // Days only for every single day ("hverdage"), as calendars can say it.
    ...(every === "day" && interval === 1 && days.length > 0 && days.length < 7
      ? { days: [...days].sort() }
      : {}),
  };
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
