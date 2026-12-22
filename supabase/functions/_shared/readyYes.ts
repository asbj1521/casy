/**
 * "Always say yes to football" (#299): a yes that is ready for a vote's date,
 * sent only when its owner presses Send. The rule never answers by itself,
 * never says no or maybe, and steps aside whenever something of theirs speaks
 * against the date or may do so: a "never", a "rather not", or wanting to be
 * asked or told. Those are theirs to look at.
 */
import {
  type BuiltRule,
  type Context,
  type Days,
  type Effect,
  holds,
  overlap,
  union,
} from "./builtRules.ts";

const AGAINST: readonly Effect[] = ["never", "rather", "ask", "tell"];

/** The rules a yes that is ready hangs on; none when nobody asked for one. */
export function answering(rules: readonly BuiltRule[]): BuiltRule[] {
  if (!rules.some((r) => r.effect === "yes")) return [];
  return rules.filter((r) => r.effect === "yes" || AGAINST.includes(r.effect));
}

/** Whether their yes is ready for all of a date, with nothing of theirs that is or may be against any of it. */
export function isReady(
  rules: readonly BuiltRule[],
  context: Context,
  date: { start: number; end: number },
  days: Days,
): boolean {
  const on = (rule: BuiltRule) => holds(rule, days.range, (t) => days.truth(t, context));
  const covered = overlap(union(...rules.filter((r) => r.effect === "yes").map((r) => on(r).yes)), [
    [date.start, date.end],
  ]).reduce((sum, [s, e]) => sum + e - s, 0);
  if (covered < date.end - date.start) return false;
  return !rules.some(
    (r) => AGAINST.includes(r.effect) && overlap(on(r).may, [[date.start, date.end]]).length > 0,
  );
}
