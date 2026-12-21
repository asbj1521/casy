/**
 * States told once (#293): what no calendar holds, by a name the person gives
 * it, and its days. "The children are here" in even weeks, "Exams" from 10 to
 * 20 January. Any rule can ask about one (`state` in builtRules.ts), and a
 * state whose days we don't know yet takes nothing away.
 *
 * A state can say something about someone's health or family, so it is kept as
 * little as it can be: only its owner ever sees one (groups see the times a
 * rule gives, as for every rule), days that have passed are deleted, and so is
 * the whole state when no rule asks about it any more (`withoutPast`, run by
 * the scheduled sync).
 */
import { type All, type BuiltRule, cleanAny, statesAsked, type Test } from "./builtRules.ts";
import { withoutDashes } from "./entries.ts";
import { addDays, localAt } from "./personalRules.ts";
import { cleanText } from "./text.ts";
import { DEFAULT_ZONE } from "./timezones.ts";

export interface RuleState {
  id: string;
  name: string;
  /** Its days, as the tests of a rule: one of these holds. Empty until we are told. */
  when: All[];
}

export const MAX_STATES = 20;
export const MAX_STATE_NAME = 40;

const ID = /^[A-Za-z0-9-]{1,64}$/;

/** The tests a state's days are told with: the calendar's own. */
const DAYS: Test["fact"][] = [
  "weekday",
  "clock",
  "month",
  "dates",
  "yearly",
  "nth",
  "monthDay",
  "parity",
  "everyWeeks",
  "holiday",
  "schoolHoliday",
];

/** One state as stored, or null when anything about it is wrong. */
export function cleanState(value: unknown): RuleState | null {
  if (typeof value !== "object" || value === null) return null;
  const s = value as Record<string, unknown>;
  if (typeof s.id !== "string" || !ID.test(s.id)) return null;
  const text = cleanText(s.name, MAX_STATE_NAME);
  const name = text === null ? "" : withoutDashes(text).trim();
  const when = cleanAny(s.when);
  if (!name || !when) return null;
  // One that is always so is no state, and one that asks about a group no day.
  if (when.some((all) => all.length === 0)) return null;
  if (when.flat().some((t) => !DAYS.includes(t.fact))) return null;
  return { id: s.id, name, when };
}

/** A person's states as sent, checked whole: null if any is wrong, there are too many, or ids repeat. */
export function cleanStates(value: unknown): RuleState[] | null {
  if (!Array.isArray(value) || value.length > MAX_STATES) return null;
  const states = value.map(cleanState);
  if (states.some((s) => s === null)) return null;
  return new Set(states.map((s) => s!.id)).size === states.length ? (states as RuleState[]) : null;
}

/** States read back from storage: the ones still valid, never a failure. */
export function storedStates(value: unknown): RuleState[] {
  if (!Array.isArray(value)) return [];
  return value
    .map(cleanState)
    .filter((s): s is RuleState => s !== null)
    .slice(0, MAX_STATES);
}

/** The days of each, as a rule's `Context` takes them. */
export const statesById = (states: readonly RuleState[]): Map<string, All[]> =>
  new Map(states.map((s) => [s.id, s.when]));

/** The last day one of its alternatives can hold on, or null when it comes back. */
function lastDay(all: All): string | null {
  const ends = all.flatMap((t) => (t.fact === "dates" && !t.not ? [t.to] : []));
  return ends.length > 0 ? ends.sort()[0] : null;
}

/**
 * The first day something here is over, for the scheduled clean-up to look at
 * (`personal_rules.states_end`); null when nothing ever is.
 */
export function firstEnd(states: readonly RuleState[]): string | null {
  return states.flatMap((s) => s.when.flatMap((all) => lastDay(all) ?? [])).sort()[0] ?? null;
}

/**
 * The states without the days that have passed. One that had only those is
 * gone, unless a rule asks about it: then its name stays, and we ask for days
 * the next time it is looked at.
 */
export function withoutPast(
  states: readonly RuleState[],
  rules: readonly BuiltRule[],
  now: number,
): RuleState[] {
  // Yesterday's night ends at 05:00 today.
  const today = localAt(now, DEFAULT_ZONE).day;
  const over = addDays(today, -1).iso;
  const asked = new Set(rules.flatMap(statesAsked));
  return states.flatMap((s) => {
    const when = s.when.filter((all) => (lastDay(all) ?? "9999") >= over);
    if (when.length === s.when.length) return [s];
    return when.length > 0 || asked.has(s.id) ? [{ ...s, when }] : [];
  });
}
