/**
 * Available windows (#66, part 2): "I can do Fridays in November from 17:00,
 * even though work is booked." Where a window lies, the person's calendar
 * blocks and own busy entries are cut away before anything else is added in a
 * group search (groups/busy.ts), so the engine, the web and older apps need
 * nothing of their own: they just get less busy time.
 *
 * What a window frees: blocks of `normal` and `skip` priority, and with
 * `includeNever` also those of `never` calendars and entries. What it never
 * frees: away entries (being away can't also be being free), plans Casy
 * agreed (promises to other groups), holidays (added by the page, not here)
 * and the person's own rules (added after this, so a rule still wins: a
 * window says "ignore my calendar here", not "ignore what I said I want").
 *
 * Kept beside the rules (`personal_rules.available`), not as a ninth rule
 * kind: an app that doesn't know a kind can neither read the rules nor keep
 * the unknown one when it saves, and windows go the other way from rules
 * (they take time away, rules add it).
 *
 * Local times in `zone` (Danish time); days are ISO weekdays, 1 Monday to 7 Sunday.
 */
import { addDays, at, clock, type Day, localAt, TIME, validDate } from "./personalRules.ts";
import { DEFAULT_ZONE } from "./timezones.ts";

export interface AvailableWindow {
  id: string;
  /** "2026-11-01", both included. */
  from: string;
  to: string;
  /** ISO weekdays it holds on. */
  days: number[];
  /** "17:00" to "23:00" on those days; both absent for the whole day. */
  start?: string;
  end?: string;
  /** Also frees calendars and entries set to "never be skipped". */
  includeNever: boolean;
}

/** At most this many windows a person. */
export const MAX_WINDOWS = 20;

const ID = /^[A-Za-z0-9-]{1,64}$/;
const YEAR_MS = 366 * 24 * 60 * 60_000;

function cleanWindow(value: unknown): AvailableWindow | null {
  if (typeof value !== "object" || value === null) return null;
  const w = value as Record<string, unknown>;
  if (typeof w.id !== "string" || !ID.test(w.id)) return null;
  const from = validDate(w.from);
  const to = validDate(w.to);
  if (!from || !to || to < from || Date.parse(to) - Date.parse(from) > YEAR_MS) return null;
  if (!Array.isArray(w.days) || w.days.length === 0 || w.days.length > 7) return null;
  if (!w.days.every((d) => Number.isInteger(d) && d >= 1 && d <= 7)) return null;
  const days = [...new Set(w.days as number[])].sort((a, b) => a - b);
  if (typeof w.includeNever !== "boolean") return null;
  const base = { id: w.id, from, to, days, includeNever: w.includeNever };
  if (w.start === undefined && w.end === undefined) return base;
  if (typeof w.start !== "string" || typeof w.end !== "string") return null;
  if (!TIME.test(w.start) || !TIME.test(w.end) || w.end <= w.start) return null;
  return { ...base, start: w.start, end: w.end };
}

/** A person's windows as sent, checked whole: null if any is wrong, there are too many, or ids repeat. */
export function cleanWindows(value: unknown): AvailableWindow[] | null {
  if (!Array.isArray(value) || value.length > MAX_WINDOWS) return null;
  const out: AvailableWindow[] = [];
  for (const v of value) {
    const w = cleanWindow(v);
    if (!w) return null;
    out.push(w);
  }
  return new Set(out.map((w) => w.id)).size === out.length ? out : null;
}

/** Windows read back from storage: those still valid, never a failure. */
export function storedWindows(value: unknown): AvailableWindow[] {
  if (!Array.isArray(value)) return [];
  return value
    .map(cleanWindow)
    .filter((w): w is AvailableWindow => w !== null)
    .slice(0, MAX_WINDOWS);
}

interface Block {
  start: string;
  end: string;
  priority?: string;
}

interface Span {
  start: number;
  end: number;
  includeNever: boolean;
}

/** The instants the windows cover on the local days from `first` to `last`. */
function spans(windows: readonly AvailableWindow[], first: Day, last: Day, zone: string): Span[] {
  const out: Span[] = [];
  for (const w of windows) {
    for (let day = first; day.iso <= last.iso; day = addDays(day, 1)) {
      if (day.iso < w.from || day.iso > w.to || !w.days.includes(day.weekday)) continue;
      const start = w.start ? at(zone, day, ...clock(w.start)) : at(zone, day, 0);
      const end = w.end ? at(zone, day, ...clock(w.end)) : at(zone, addDays(day, 1), 0);
      out.push({ start, end, includeNever: w.includeNever });
    }
  }
  return out;
}

/**
 * `blocks` with every window cut out of them: a block a window covers
 * partly keeps the rest, in pieces carrying its tags. `pinned` blocks (away
 * entries) are never cut. Order is kept.
 */
export function freeByWindows<B extends Block>(
  blocks: readonly B[],
  windows: readonly AvailableWindow[],
  pinned: (block: B) => boolean = () => false,
  zone = DEFAULT_ZONE,
): B[] {
  if (windows.length === 0 || blocks.length === 0) return [...blocks];
  let lo = Infinity;
  let hi = -Infinity;
  for (const b of blocks) {
    lo = Math.min(lo, Date.parse(b.start));
    hi = Math.max(hi, Date.parse(b.end));
  }
  const first = localAt(lo, zone).day;
  const last = localAt(hi, zone).day;
  // Every window span the blocks could meet, sorted, for a single pass per block.
  const all = spans(windows, first, last, zone).sort((a, b) => a.start - b.start);
  if (all.length === 0) return [...blocks];

  const out: B[] = [];
  for (const block of blocks) {
    const s = Date.parse(block.start);
    const e = Date.parse(block.end);
    if (pinned(block)) {
      out.push(block);
      continue;
    }
    const never = block.priority === "never";
    let cursor = s;
    for (const span of all) {
      if (span.end <= cursor) continue;
      if (span.start >= e) break;
      if (never && !span.includeNever) continue;
      if (span.start > cursor) out.push(piece(block, cursor, span.start));
      cursor = Math.max(cursor, span.end);
      if (cursor >= e) break;
    }
    if (cursor === s) out.push(block);
    else if (cursor < e) out.push(piece(block, cursor, e));
  }
  return out;
}

function piece<B extends Block>(block: B, start: number, end: number): B {
  return { ...block, start: new Date(start).toISOString(), end: new Date(end).toISOString() };
}
