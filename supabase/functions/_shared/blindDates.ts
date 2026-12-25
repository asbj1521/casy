/**
 * Blind date (#311): which day a group is asked about, when the answers are
 * looked at, and how an answer is kept. The app asks the whole group about the
 * same day, in secret, so nobody has to go first; the database's part is the
 * blind_dates migration, blind-dates answers the app and blind-dates-run does
 * the Sundays and the telling.
 *
 * A good day is one where most can: about two in three of the group, and at
 * least three people. The question comes every week there is one.
 */
import { addDays, at, localAt } from "./personalRules.ts";
import { decryptSecret, encryptSecret } from "./secretBox.ts";
import { DEFAULT_ZONE } from "./timezones.ts";

export interface Span {
  start: number;
  end: number;
}

const HOUR = 3_600_000;
const HALF_HOUR = HOUR / 2;

/** The days asked about, from the Sunday it is asked: Friday the same week to two weeks ahead. */
export const FIRST_AHEAD = 5;
export const LAST_AHEAD = 14;
/** How long it is set to in calendars. */
export const HOURS = 4;
/** How much of it a yes still has to be free for when the answers are looked at. */
const HOURS_LEFT = 3;
/** The fewest who can that day. */
export const MIN_CAN = 3;
/** Asked, and told, at five. */
const TOLD_AT = 17;
/** How many days around the group's own plans stay out: they are seeing each other already. */
export const NEAR_DAYS = 3;
/** How often the Wednesday is skipped, so that a late message proves nothing. */
const SKIPPED = 1 / 3;

/** When it can begin, the best first: people meet after work, and at weekends earlier too. */
const WEEKDAY_STARTS = [17, 18];
const WEEKEND_STARTS = [17, 16, 15, 18, 14, 13, 12, 11, 10];

export interface Member {
  id: string;
  busy: readonly Span[];
}

export interface GoodDay extends Span {
  /** Who can: the ones who are asked. */
  can: string[];
  value: number;
}

const overlaps = (a: Span, b: Span) => a.start < b.end && b.start < a.end;

/** The days nobody asks about, as the search has them (src/lib/holidayBlocks.ts). */
const isHoliday = (m: number, d: number) =>
  (m === 12 && ((d >= 23 && d <= 26) || d === 31)) || (m === 1 && d === 1);

/**
 * The days worth asking about, each with its best start. `members` are those
 * whose time we know and who want blind dates, `of` how many want them;
 * `closed` is what the group has planned already.
 */
export function goodDays(
  members: readonly Member[],
  of: number,
  closed: readonly Span[],
  now: number,
  zone = DEFAULT_ZONE,
): GoodDay[] {
  const today = localAt(now, zone).day;
  const needed = Math.max(MIN_CAN, Math.ceil((of * 2) / 3));
  const found: GoodDay[] = [];
  for (let ahead = FIRST_AHEAD; ahead <= LAST_AHEAD; ahead++) {
    const day = addDays(today, ahead);
    if (isHoliday(day.m, day.d)) continue;
    const near = {
      start: at(zone, addDays(day, -NEAR_DAYS), 0),
      end: at(zone, addDays(day, NEAR_DAYS + 1), 0),
    };
    if (closed.some((c) => overlaps(c, near))) continue;
    const weekend = day.weekday >= 6;
    let best: GoodDay | null = null;
    for (const hour of weekend ? WEEKEND_STARTS : WEEKDAY_STARTS) {
      const span = { start: at(zone, day, hour), end: at(zone, day, hour + HOURS) };
      const can = members.filter((m) => !m.busy.some((b) => overlaps(b, span))).map((m) => m.id);
      if (can.length < needed || can.length <= (best?.can.length ?? 0)) continue;
      // Fridays and weekends are when people see each other; sooner is a little better.
      const kind = weekend || day.weekday === 5 ? 1 : 0.5;
      const soon = 1 - (0.4 * (ahead - FIRST_AHEAD)) / (LAST_AHEAD - FIRST_AHEAD);
      best = { ...span, can, value: (can.length / of) * kind * soon };
    }
    if (best) found.push(best);
  }
  return found;
}

/** One of them, the better ones more often. Null when there is none. */
export function drawDay<T extends { value: number }>(days: readonly T[], random: number): T | null {
  const weight = (d: T) => d.value * d.value;
  let left = random * days.reduce((sum, d) => sum + weight(d), 0);
  for (const day of days) {
    left -= weight(day);
    if (left < 0) return day;
  }
  return days[days.length - 1] ?? null;
}

/**
 * When the answers are looked at: Wednesday at five, skipped one week in three,
 * and at last the evening before the day, or the next Sunday if that is sooner.
 */
export function looks(
  now: number,
  start: number,
  random: number,
  zone = DEFAULT_ZONE,
): { first: number | null; last: number } {
  const today = localAt(now, zone).day;
  const dayBefore = at(zone, addDays(localAt(start, zone).day, -1), TOLD_AT);
  const nextSunday = at(zone, addDays(today, 7), TOLD_AT);
  return {
    first: random < SKIPPED ? null : at(zone, addDays(today, 3), TOLD_AT),
    last: Math.min(dayBefore, nextSunday),
  };
}

/** Whether somebody who said yes still can: a yes drops by itself when the day fills up. */
export function stillFree(busy: readonly Span[], span: Span): boolean {
  for (let start = span.start; start + HOURS_LEFT * HOUR <= span.end; start += HALF_HOUR) {
    const slot = { start, end: start + HOURS_LEFT * HOUR };
    if (!busy.some((b) => overlaps(b, slot))) return true;
  }
  return false;
}

/** The event's settings, as the search would have left them. */
export function blindSettings(start: number, zone = DEFAULT_ZONE) {
  return {
    kind: "single",
    durationMinutes: HOURS * 60,
    startHour: localAt(start, zone).hour,
  } as const;
}

/**
 * An answer as it is stored. It carries whose it is and about what, so one
 * can't be moved to somebody else's row, and a yes is as long as a no.
 */
const written = (blindId: string, profileId: string, yes: boolean) =>
  `${blindId}:${profileId}:${yes ? 1 : 0}`;

export const sealAnswer = (blindId: string, profileId: string, yes: boolean, key: string) =>
  encryptSecret(written(blindId, profileId, yes), key);

/** Whether it says yes. One that can't be read, or is somebody else's, never does. */
export async function saysYes(
  answer: string | null,
  blindId: string,
  profileId: string,
  key: string,
): Promise<boolean> {
  if (!answer) return false;
  try {
    return (await decryptSecret(answer, key)) === written(blindId, profileId, true);
  } catch (err) {
    console.error(`blind date ${blindId}: an answer can't be read`, err);
    return false;
  }
}

/**
 * The groups that have blind dates, from the secret BLIND_DATE_GROUPS: "all",
 * or group ids with commas between. Unset, nobody is asked anything.
 */
export function blindGroups(value = Deno.env.get("BLIND_DATE_GROUPS")): string[] | null {
  const said = (value ?? "").trim();
  if (said.toLowerCase() === "all") return null;
  return said
    .split(",")
    .map((id) => id.trim())
    .filter((id) => /^[0-9a-f-]{36}$/i.test(id));
}

/** Whether a group has blind dates at all: without them the app shows no switch for them. */
export const hasBlindDates = (groupId: string, groups = blindGroups()): boolean =>
  groups === null || groups.includes(groupId);
