/**
 * What a person's own rules say about a date that is there now, voted on or
 * agreed (#293, #296): said to them alone, and their answer is never changed.
 *
 * - `unmet`: a "never" that says no because of something learnt since the date
 *   was found: who is coming, what they answered, what the plan is, the forecast (#297).
 * - `question`: something only they can answer, where the answer decides what the
 *   rule says of this date. Still there once answered, so it can be changed.
 * - `ask` and `tell`: a rule that asks first, or that tells.
 */
import { questionKey, questionsOf } from "./askMe.ts";
import {
  type BuiltRule,
  type Context,
  type Days,
  dependsOnPeople,
  holds,
  overlap,
  peopleAsked,
  type Truth,
} from "./builtRules.ts";
import { asksEvent } from "./eventAsks.ts";
import { asksWeather } from "./weather.ts";

export interface Found {
  kind: "unmet" | "question" | "ask" | "tell";
  rule: BuiltRule;
  /** The people an unmet rule asks about who aren't coming; none when it only counts. */
  missing: string[];
  /** What a `question` asks, and what they have answered; none yet. */
  question?: string;
  answer?: boolean;
}

/** Whether what a "never" says of a date can change after the date was found. */
const canTurn = (rule: BuiltRule) =>
  dependsOnPeople(rule) || asksEvent(rule) || asksWeather(rule) || questionsOf([rule]).length > 0;

/** Whether a rule has anything to say about a date that is already there. */
export const isChecked = (rule: BuiltRule): boolean =>
  rule.effect === "ask" ||
  rule.effect === "tell" ||
  (rule.effect === "never" && canTurn(rule)) ||
  (rule.effect === "rather" && questionsOf([rule]).length > 0);

const nobodyKnows = (days: Days): Truth => ({ yes: [], may: [days.range] });

/** Everything they have to be told about one date, each question once. */
export function checkDate(
  rules: readonly BuiltRule[],
  context: Context & { coming: ReadonlyMap<string, Truth> },
  date: { start: number; end: number },
  days: Days,
): Found[] {
  const on = (rule: BuiltRule, c: Context) =>
    overlap(holds(rule, days.range, (t) => days.truth(t, c)).yes, [[date.start, date.end]]).length >
    0;
  // As it was when the date was found: nobody had answered, and nothing was read.
  const before: Context = {
    ...context,
    coming: new Map(
      [...context.coming].map(([id, truth]) => [
        id,
        context.memberIds.includes(id) ? nobodyKnows(days) : truth,
      ]),
    ),
    event: undefined,
    answers: undefined,
    weather: undefined,
  };
  const out: Found[] = [];
  const asked = new Set<string>();
  for (const rule of rules.filter(isChecked)) {
    let waits = false;
    for (const question of questionsOf([rule])) {
      if (!matters(question, rule, context, on)) continue;
      const answer = context.answers?.get(questionKey(question));
      waits ||= answer === undefined;
      if (asked.has(questionKey(question))) continue;
      asked.add(questionKey(question));
      out.push({ kind: "question", rule, missing: [], question, answer });
    }
    if (waits) continue;
    if (rule.effect === "rather" || !on(rule, context)) continue;
    if (rule.effect === "ask" || rule.effect === "tell") {
      out.push({ kind: rule.effect, rule, missing: [] });
    } else if (!on(rule, before)) {
      // Not one that says no whatever anyone answers: they knew that when they answered.
      const gone = (id: string) => context.coming.get(id)?.may.length === 0;
      out.push({ kind: "unmet", rule, missing: peopleAsked(rule).filter(gone) });
    }
  }
  return out;
}

/** Whether yes or no to one question changes what the rule says, as the others are answered or may be. */
function matters(
  question: string,
  rule: BuiltRule,
  context: Context,
  on: (rule: BuiltRule, c: Context) => boolean,
): boolean {
  const says = (yes: boolean, others: boolean) => {
    const answers = new Map(questionsOf([rule]).map((q) => [questionKey(q), others]));
    for (const [key, answer] of context.answers ?? []) answers.set(key, answer);
    return on(rule, { ...context, answers: answers.set(questionKey(question), yes) });
  };
  return says(true, true) !== says(false, true) || says(true, false) !== says(false, false);
}
