/**
 * Rules that find a day when it has been a while (#299): "if we haven't met
 * for a month, find a Saturday". When one is due, and which day looks free;
 * events/nudges.ts reads what they need and tells the rule's owner, nobody
 * else. Planlæg does the real search when they open it, so a day here only
 * has to be a good one to begin from.
 */
import type { BuiltRule } from "./builtRules.ts";
import { addDays, at, localAt } from "./personalRules.ts";
import type { SetPart } from "./setups.ts";
import { DEFAULT_ZONE } from "./timezones.ts";

const DAY_MS = 86_400_000;
const HALF_HOUR = 30 * 60_000;

/** The first day looked at, from today: the others must have time to answer. */
const FIRST_DAY = 3;
/** How far ahead it looks. */
export const LAST_DAY = 42;
/** With no weekday said, a weekend this soon goes before an earlier Tuesday. */
const WEEKEND_WITHIN = 21;
/** How long an ordinary get-together is, as Planlæg begins one. */
const PLAN_MINUTES = 180;

export interface Span {
  start: number;
  end: number;
}

/** What one rule says of one group. */
export interface Nudge {
  groupId: string;
  /** Days without a plan before it is due. */
  unmet: number;
  /** 1 is Monday; none said is any day. */
  days: number[] | null;
  hour: number | null;
  minutes: number;
}

const partOf = <F extends SetPart["fact"]>(rule: BuiltRule, fact: F) =>
  rule.set?.find((p): p is Extract<SetPart, { fact: F }> => p.fact === fact);

/** Each group these rules watch, once: the rule that is due first speaks for it. */
export function nudgesOf(rules: readonly BuiltRule[]): Nudge[] {
  const all = rules
    .filter((r) => r.effect === "nudge")
    .flatMap((rule) => {
      const unmet = partOf(rule, "unmet")?.days;
      if (unmet === undefined) return [];
      const groups = rule.any.flat().flatMap((t) => (t.fact === "group" ? t.groups : []));
      return groups.map((groupId) => ({
        groupId,
        unmet,
        days: partOf(rule, "weekday")?.days ?? null,
        hour: partOf(rule, "starts")?.hour ?? null,
        minutes: partOf(rule, "lasts")?.minutes ?? PLAN_MINUTES,
      }));
    })
    .sort((a, b) => a.unmet - b.unmet);
  return all.filter((n, i) => all.findIndex((other) => other.groupId === n.groupId) === i);
}

/** An event of the group's that the rule's owner is part of. */
export interface Seen {
  /** Its agreed date and they said yes or nothing; null while it is voted about. */
  agreed: Span | null;
  /** The dates of a vote still open. */
  voting: Span[];
  repeats: boolean;
}

/**
 * Whether it has been long enough: since they last met, or since the person
 * joined the group. Never while something is planned or voted about, or they
 * meet on a regular day.
 */
export function isDue(unmet: number, joined: number, events: readonly Seen[], now: number) {
  if (events.some((e) => e.voting.some((d) => d.start > now))) return false;
  const agreed = events.flatMap((e) => (e.agreed ? [{ ...e.agreed, repeats: e.repeats }] : []));
  if (agreed.some((d) => d.repeats || d.end > now)) return false;
  const last = Math.max(joined, ...agreed.map((d) => d.end));
  return now - last >= unmet * DAY_MS;
}

/** The days nobody is free, as the search has them (src/lib/holidayBlocks.ts). */
const isHoliday = (m: number, d: number) =>
  (m === 12 && ((d >= 23 && d <= 26) || d === 31)) || (m === 1 && d === 1);

/** Whether `minutes` in a row are free of `busy` between two times, from a whole or half hour. */
function hasRoom(busy: readonly Span[], from: number, to: number, minutes: number): boolean {
  const length = minutes * 60_000;
  for (let start = from; start + length <= to; start += HALF_HOUR) {
    if (!busy.some((b) => b.start < start + length && b.end > start)) return true;
  }
  return false;
}

/**
 * A day everyone looks free, as its midnight: the soonest one that is as the
 * rule says, and with no weekday said a weekend before that. `busy` is
 * everybody's busy times. Null when there is none.
 */
export function freeDay(
  nudge: Pick<Nudge, "days" | "hour" | "minutes">,
  busy: readonly Span[],
  now: number,
  zone = DEFAULT_ZONE,
): number | null {
  const today = localAt(now, zone).day;
  let soonest: number | null = null;
  for (let ahead = FIRST_DAY; ahead <= LAST_DAY; ahead++) {
    const day = addDays(today, ahead);
    // 1 is Monday, as in a rule.
    const weekday = new Date(Date.UTC(day.y, day.m - 1, day.d)).getUTCDay() || 7;
    if (isHoliday(day.m, day.d) || (nudge.days && !nudge.days.includes(weekday))) continue;
    const weekend = weekday >= 6;
    // On a weekday people meet after work, unless it takes longer than an evening.
    const opens = weekend || nudge.minutes > 300 ? 10 : 17;
    const from = at(zone, day, nudge.hour ?? opens);
    const to =
      nudge.hour === null
        ? Math.max(at(zone, day, 22), from + nudge.minutes * 60_000)
        : from + nudge.minutes * 60_000;
    if (!hasRoom(busy, from, to, nudge.minutes)) continue;
    const midnight = at(zone, day, 0);
    if (nudge.days || (weekday >= 5 && ahead <= WEEKEND_WITHIN)) return midnight;
    soonest ??= midnight;
  }
  return soonest;
}
