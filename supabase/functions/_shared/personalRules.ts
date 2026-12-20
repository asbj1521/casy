/**
 * Personal rules (#66): what someone says once about their own time ("never
 * before 10:00 on weekends", "at most two plans a week"), turned into busy
 * blocks of their own in every group search (groups/busy.ts), so the web, the
 * app and older apps all respect them without an engine of their own. Like a
 * calendar's blocks, only the times cross over: nobody sees which rule it was.
 *
 * Each rule is "never" (an always-blocking `never` block) or "rather" not (a
 * `skip` block: avoided unless the first date nobody skips for is more than a
 * week later, as a calendar set to "skip").
 *
 * All local times are in `zone` (Danish time, as everything Casy shows); days
 * are ISO weekdays, 1 Monday to 7 Sunday.
 */
import { DEFAULT_ZONE, offsetMinutes, wallClockToUtc } from "./timezones.ts";

export type RuleStrength = "never" | "rather";

export type PersonalRule = { id: string; strength: RuleStrength } & (
  | { kind: "notBefore"; time: string; days: number[] }
  | { kind: "notAfter"; time: string; days: number[] }
  | { kind: "dayFree"; days: number[] }
  | { kind: "quiet"; from: string; to: string; evenings: boolean }
  | { kind: "buffer"; minutes: number }
  | { kind: "earlyStart"; evening?: string; morning?: string }
  | { kind: "perWeek"; max: number }
  | { kind: "restAfterLate"; evening?: string; morning?: string }
);

export type RuleKind = PersonalRule["kind"];

/** At most this many rules a person: plenty, and a bound on the work per search. */
export const MAX_RULES = 30;

/** The buffers offered, in minutes. */
export const BUFFER_MINUTES = [15, 30, 45, 60, 90, 120];

/** An evening, for quiet periods and rest after a late night: 17:00 to 05:00. */
const EVENING_FROM = 17;
const NIGHT_UNTIL = 5;
/** "No late night before an early start": nothing after 22:00 before work or school before 09:00. */
const LATE_FROM = 22;
const EARLY_BEFORE = 9;
/** A late night (rest after it): an agreed plan ending at 23:00 or later, or after midnight before 05:00. */
const LATE_END = 23;
/** Blocks this long or longer (a whole day away) get no buffer: there is no "around" to keep free. */
const NO_BUFFER_FROM_MS = 20 * 60 * 60_000;

export const TIME = /^([01]\d|2[0-3]):([0-5]\d)$/;
const DATE = /^(\d{4})-(\d{2})-(\d{2})$/;
const ID = /^[A-Za-z0-9-]{1,64}$/;

function days(value: unknown): number[] | null {
  if (!Array.isArray(value) || value.length === 0 || value.length > 7) return null;
  if (!value.every((d) => Number.isInteger(d) && d >= 1 && d <= 7)) return null;
  return [...new Set(value as number[])].sort((a, b) => a - b);
}

export function validDate(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const m = DATE.exec(value);
  if (!m) return null;
  const [y, mo, d] = [Number(m[1]), Number(m[2]), Number(m[3])];
  const check = new Date(Date.UTC(y, mo - 1, d));
  return check.getUTCFullYear() === y && check.getUTCMonth() === mo - 1 && check.getUTCDate() === d
    ? value
    : null;
}

/** One rule as stored, or null when anything about it is wrong. */
function cleanRule(value: unknown): PersonalRule | null {
  if (typeof value !== "object" || value === null) return null;
  const r = value as Record<string, unknown>;
  if (typeof r.id !== "string" || !ID.test(r.id)) return null;
  if (r.strength !== "never" && r.strength !== "rather") return null;
  const base = { id: r.id, strength: r.strength } as const;
  switch (r.kind) {
    case "notBefore":
    case "notAfter": {
      const d = days(r.days);
      if (typeof r.time !== "string" || !TIME.test(r.time) || !d) return null;
      return { ...base, kind: r.kind, time: r.time, days: d };
    }
    case "dayFree": {
      const d = days(r.days);
      return d ? { ...base, kind: "dayFree", days: d } : null;
    }
    case "quiet": {
      const from = validDate(r.from);
      const to = validDate(r.to);
      if (!from || !to || to < from || typeof r.evenings !== "boolean") return null;
      // At most a year: a quiet period, not a way of saying "never".
      if (Date.parse(to) - Date.parse(from) > 366 * 24 * 60 * 60_000) return null;
      return { ...base, kind: "quiet", from, to, evenings: r.evenings };
    }
    case "buffer":
      return typeof r.minutes === "number" && BUFFER_MINUTES.includes(r.minutes)
        ? { ...base, kind: "buffer", minutes: r.minutes }
        : null;
    case "perWeek":
      return Number.isInteger(r.max) && (r.max as number) >= 1 && (r.max as number) <= 14
        ? { ...base, kind: "perWeek", max: r.max as number }
        : null;
    case "earlyStart":
    case "restAfterLate":
      // No pair denotes an original rule, including the original next-evening rest.
      if (r.evening === undefined && r.morning === undefined) {
        return { ...base, kind: r.kind };
      }
      if (
        typeof r.evening !== "string" ||
        typeof r.morning !== "string" ||
        !TIME.test(r.evening) ||
        !TIME.test(r.morning) ||
        r.evening < "16:00" ||
        r.morning < "05:00" ||
        r.morning >= "15:00" ||
        ![r.evening, r.morning].every((t) => clock(t)[1] % 15 === 0)
      )
        return null;
      return { ...base, kind: r.kind, evening: r.evening, morning: r.morning };
    default:
      return null;
  }
}

/** A person's rules as sent, checked whole: null if any is wrong, there are too many, or ids repeat. */
export function cleanRules(value: unknown): PersonalRule[] | null {
  if (!Array.isArray(value) || value.length > MAX_RULES) return null;
  const rules: PersonalRule[] = [];
  for (const v of value) {
    const rule = cleanRule(v);
    if (!rule) return null;
    rules.push(rule);
  }
  return new Set(rules.map((r) => r.id)).size === rules.length ? rules : null;
}

/** Rules read back from storage: the ones still valid, never a failure (old shapes drop out). */
export function storedRules(value: unknown): PersonalRule[] {
  if (!Array.isArray(value)) return [];
  return value
    .map(cleanRule)
    .filter((r): r is PersonalRule => r !== null)
    .slice(0, MAX_RULES);
}

interface Block {
  start: string;
  end: string;
  category?: string;
  priority?: string;
}

/** A local calendar date and what it is. */
export interface Day {
  y: number;
  m: number; // 1-12
  d: number;
  /** ISO weekday, 1 Monday to 7 Sunday. */
  weekday: number;
  /** "2026-12-24", for comparing with a quiet period's dates. */
  iso: string;
}

function dayOf(y: number, m: number, d: number): Day {
  const at = new Date(Date.UTC(y, m - 1, d));
  const weekday = at.getUTCDay() === 0 ? 7 : at.getUTCDay();
  return {
    y: at.getUTCFullYear(),
    m: at.getUTCMonth() + 1,
    d: at.getUTCDate(),
    weekday,
    iso: at.toISOString().slice(0, 10),
  };
}

/** The local date (and clock) an instant falls on. */
export function localAt(ms: number, zone: string): { day: Day; hour: number; minute: number } {
  const local = new Date(ms + offsetMinutes(zone, ms) * 60_000);
  return {
    day: dayOf(local.getUTCFullYear(), local.getUTCMonth() + 1, local.getUTCDate()),
    hour: local.getUTCHours(),
    minute: local.getUTCMinutes(),
  };
}

/** `day` moved by whole calendar days (never by 24 hours, which a DST day isn't). */
export function addDays(day: Day, n: number): Day {
  return dayOf(day.y, day.m, day.d + n);
}

export function at(zone: string, day: Day, hour: number, minute = 0): number {
  return wallClockToUtc(zone, day.y, day.m, day.d, hour, minute).getTime();
}

export function clock(time: string): [number, number] {
  return [Number(time.slice(0, 2)), Number(time.slice(3, 5))];
}

/**
 * The busy blocks one person's rules make within [from, to). `own` is their
 * other busy time (calendars, entries, agreed plans: buffers go around it, and
 * work or school in it starts an early morning), `agreed` only the plans Casy
 * agreed for them (counted per week, and late ones rested after).
 */
export function ruleBlocks(
  rules: readonly PersonalRule[],
  own: readonly Block[],
  agreed: readonly { start: string; end: string }[],
  from: Date,
  to: Date,
  zone = DEFAULT_ZONE,
): Block[] {
  if (rules.length === 0) return [];
  const fromMs = from.getTime();
  const toMs = to.getTime();
  // Every local day the range touches, and the one before (a night reaching into it).
  const days: Day[] = [];
  const last = localAt(toMs, zone).day.iso;
  for (let day = addDays(localAt(fromMs, zone).day, -1); day.iso <= last; day = addDays(day, 1)) {
    days.push(day);
  }

  const out: Block[] = [];
  for (const rule of rules) {
    const priority = rule.strength === "never" ? "never" : "skip";
    const add = (start: number, end: number) => {
      if (end > start && end > fromMs && start < toMs) {
        out.push({
          start: new Date(start).toISOString(),
          end: new Date(end).toISOString(),
          priority,
        });
      }
    };
    // A day runs from 05:00 to 05:00 (#292): "Saturdays free" never ends a Friday's
    // night out at midnight, and covers Saturday's own.
    const wholeDay = (day: Day): [number, number] => [
      at(zone, day, NIGHT_UNTIL),
      at(zone, addDays(day, 1), NIGHT_UNTIL),
    ];
    switch (rule.kind) {
      case "notBefore": {
        const [h, min] = clock(rule.time);
        for (const day of days)
          if (rule.days.includes(day.weekday))
            add(at(zone, day, NIGHT_UNTIL), at(zone, day, h, min));
        break;
      }
      case "notAfter": {
        // Nothing still going after the time: from it until the small hours. A time
        // before 05:00 is the end of that day's night out ("not after 01:00 on a
        // Friday" is early on Saturday), never the early morning of the day itself.
        const [h, min] = clock(rule.time);
        for (const day of days) {
          if (!rule.days.includes(day.weekday)) continue;
          const next = addDays(day, 1);
          add(at(zone, h < NIGHT_UNTIL ? next : day, h, min), at(zone, next, NIGHT_UNTIL));
        }
        break;
      }
      case "dayFree":
        for (const day of days) if (rule.days.includes(day.weekday)) add(...wholeDay(day));
        break;
      case "quiet":
        for (const day of days) {
          if (day.iso < rule.from || day.iso > rule.to) continue;
          if (rule.evenings)
            add(at(zone, day, EVENING_FROM), at(zone, addDays(day, 1), NIGHT_UNTIL));
          else add(...wholeDay(day));
        }
        break;
      case "buffer": {
        const pad = rule.minutes * 60_000;
        for (const b of own) {
          const s = Date.parse(b.start);
          const e = Date.parse(b.end);
          if (e - s >= NO_BUFFER_FROM_MS) continue;
          add(s - pad, s);
          add(e, e + pad);
        }
        break;
      }
      case "earlyStart": {
        // Work or school starting early (from 03:00, so a night shift's end isn't one):
        // the evening before is kept short, from the chosen evening cutoff until it starts.
        const [h, m] = rule.morning ? clock(rule.morning) : [EARLY_BEFORE, 0];
        const [eh, em] = rule.evening ? clock(rule.evening) : [LATE_FROM, 0];
        const seen = new Set<string>();
        for (const b of own) {
          if (b.category !== "work" && b.category !== "school") continue;
          const s = Date.parse(b.start);
          const local = localAt(s, zone);
          if (local.hour < 3 || local.hour * 60 + local.minute >= h * 60 + m) {
            continue;
          }
          if (seen.has(local.day.iso)) continue;
          seen.add(local.day.iso);
          add(at(zone, addDays(local.day, -1), eh, em), s);
        }
        break;
      }
      case "perWeek": {
        // Weeks (Monday to Sunday) that already hold `max` agreed plans are full.
        const count = new Map<string, { monday: Day; n: number }>();
        for (const a of agreed) {
          const day = localAt(Date.parse(a.start), zone).day;
          const monday = addDays(day, 1 - day.weekday);
          const entry = count.get(monday.iso) ?? { monday, n: 0 };
          entry.n++;
          count.set(monday.iso, entry);
        }
        for (const { monday, n } of count.values()) {
          if (n >= rule.max) add(at(zone, monday, 0), at(zone, addDays(monday, 7), 0));
        }
        break;
      }
      case "restAfterLate": {
        const seen = new Set<string>();
        for (const a of agreed) {
          const s = Date.parse(a.start);
          const e = Date.parse(a.end);
          const end = localAt(e, zone);
          if (rule.morning && rule.evening) {
            const [h, m] = clock(rule.evening);
            const beforeDawn =
              end.hour < NIGHT_UNTIL || (end.hour === NIGHT_UNTIL && end.minute === 0);
            if (!beforeDawn && end.hour * 60 + end.minute < h * 60 + m) {
              continue;
            }
            const morning = beforeDawn ? end.day : addDays(end.day, 1);
            add(e, at(zone, morning, ...clock(rule.morning)));
            continue;
          }
          const startDay = localAt(s, zone).day;
          const late =
            end.day.iso > startDay.iso
              ? end.hour < NIGHT_UNTIL || (end.hour === NIGHT_UNTIL && end.minute === 0)
              : end.hour >= LATE_END;
          if (!late) continue;
          const next = addDays(startDay, 1);
          if (seen.has(next.iso)) continue;
          seen.add(next.iso);
          add(at(zone, next, EVENING_FROM), at(zone, addDays(next, 1), NIGHT_UNTIL));
        }
        break;
      }
    }
  }
  return out;
}
