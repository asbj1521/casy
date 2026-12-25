/**
 * Rules built from tests (#292, docs/rules-plan.md): what happens, when all of
 * this is true (or all of that), except when. "Never with Fodbold on Fridays
 * in April before 17:00" is `never` with four tests; nothing is made for that
 * sentence, so the combinations are as many as people can think of.
 *
 * Beside the eight fixed kinds (personalRules.ts), which keep working and are
 * still set by hand. `never` and `rather` become busy time of the person's
 * own in every group search (groups/busy.ts), so the engine, the web and older
 * apps need nothing; `prefer` counts in how dates are ranked (rankDates.ts);
 * `can` goes the other way, and frees time the calendar blocks (freeing.ts).
 * `set` is about no time at all: it fills in the person's own plan (setups.ts),
 * and neither is `nudge`, which finds a day when it has been long (nudges.ts).
 * `yes` keeps nothing free either: it has a yes ready for the dates of a vote,
 * sent when its owner says so (readyYes.ts).
 * Only times and a score cross over: nobody sees which rule it was.
 *
 * Every test is worked out as moments, the stretches of time it is true in,
 * and and/or/not are arithmetic on those. Each has two sets: where it is true
 * for certain, and where it may be. What isn't known yet (the weather in four
 * months) is in the second only, and never takes a date away.
 *
 * A day runs from 05:00 to 05:00: a Friday's night out that ends on Saturday
 * is Friday's. All local times are in `zone` (Danish time).
 */
import {
  cleanNamed,
  namedKey,
  namedMoments,
  type NamedTest,
  type NamedTimes,
} from "./namedTime.ts";
import {
  cleanEventTest,
  eventSays,
  type EventInfo,
  type EventTest,
  MAX_LENGTH,
} from "./eventAsks.ts";
import { type AnswerTest, cleanAnswerTest, questionKey } from "./askMe.ts";
import { cleanWeatherTest, fits, type Part, turnedWeather, type WeatherTest } from "./weather.ts";
import {
  asksWinter,
  cleanSchoolTest,
  schoolSpans,
  type SchoolTest,
  WINTER_WEEKS,
  type WinterWeek,
} from "./schoolHolidays.ts";
import { daylight, HOLIDAYS, type HolidayName, holidayOn } from "./danishDays.ts";
import {
  addDays,
  at,
  BUFFER_MINUTES,
  clock as hourMinute,
  type Day,
  localAt,
  type PersonalRule,
  TIME,
  validDate,
} from "./personalRules.ts";
import { cleanSet, type SetPart } from "./setups.ts";
import { type Home, MAX_TRAVEL } from "./travel.ts";
import { DEFAULT_ZONE } from "./timezones.ts";
import {
  AWAY_WHEN,
  OWN_FACTS,
  type OwnTest,
  type OwnTime,
  ownMoments,
  PERIODS,
  THINGS,
} from "./ownTime.ts";

/**
 * `ask` and `tell` (#296) take no time away: the date stays possible, and the
 * person alone is asked, or told, when there is one that the rule is about.
 */
export const EFFECTS = [
  "never",
  "rather",
  "prefer",
  "ask",
  "tell",
  "can",
  "yes",
  "set",
  "nudge",
] as const;
export type Effect = (typeof EFFECTS)[number];

export type Test = { not?: true } & (
  | { fact: "weekday"; days: number[] }
  /** Going on between the two; from 05:00 is "before `to`", to 05:00 is "after `from`". */
  | { fact: "clock"; from: string; to: string }
  | { fact: "month"; months: number[] }
  /** "2027-04-01", both included. */
  | { fact: "dates"; from: string; to: string }
  /** "12-24", every year; may pass New Year. */
  | { fact: "yearly"; from: string; to: string }
  /** The first (1) to fifth, or last (-1), of its weekday in the month. */
  | { fact: "nth"; nth: number[] }
  /** Day of the month; negative counts from the end (-1 is the last day). */
  | { fact: "monthDay"; from: number; to: number }
  /** Odd or even ISO weeks. */
  | { fact: "parity"; odd: boolean }
  /** Every so many weeks, from the week `from` is in. */
  | { fact: "everyWeeks"; every: number; from: string }
  /** A public holiday, or the day before or after one; no names is any of them. */
  | { fact: "holiday"; when: "on" | "before" | "after"; names: HolidayName[] }
  /** A school holiday, or the days before or after one (#298, schoolHolidays.ts). */
  | SchoolTest
  /** A working day squeezed between a holiday and a weekend (or another holiday). */
  | { fact: "squeezed" }
  | { fact: "dark" }
  /** Fewer than this many days from now. */
  | { fact: "notice"; days: number }
  | { fact: "group"; groups: string[] }
  /** One of these people is in the group, whether they can come or not. */
  | { fact: "member"; people: string[] }
  | { fact: "groupSize"; min: number; max: number }
  /** One of these people is coming, or all of them (#293). */
  | { fact: "coming"; people: string[]; all: boolean }
  /** How many are coming, the person among them; with `of`, how many of those people. */
  | { fact: "comingCount"; min: number; max: number; of?: string[] }
  /** One of the person's own states (ruleStates.ts): "the children are here". */
  | { fact: "state"; state: string }
  /** What is already in your own calendar (#294, ownTime.ts). */
  | OwnTest
  /** A named thing in it, which only the phone can find (#301, namedTime.ts). */
  | NamedTest
  /** What the plan itself is (#295, eventAsks.ts). */
  | EventTest
  /** What only the person can answer (#296, askMe.ts). */
  | AnswerTest
  /** The weather in their town (#297, weather.ts). */
  | WeatherTest
);

/** Tests that must all be true at once. */
export type All = Test[];

export interface BuiltRule {
  id: string;
  effect: Effect;
  /** It holds when one of these does; an empty list of tests is always. */
  any: All[];
  /** Unless one of these does. */
  except: All[];
  /** What a `set` rule fills in when such a plan is begun, or a `nudge` rule finds a day for (#299); on no other. */
  set?: SetPart[];
}

/** Who a date is for, and when it is asked. */
export interface Context {
  groupId: string | null;
  /** Everyone in it, the person among them. */
  memberIds: readonly string[];
  now: number;
  /** When each of the others can come (whoComes.ts); someone not in it, nobody knows. */
  coming?: ReadonlyMap<string, Truth>;
  /** The days of the person's own states, by id; none is a state whose days we don't know. */
  states?: ReadonlyMap<string, All[]>;
  /** The person's own time (#294); without it, tests about it are "don't know yet". */
  own?: OwnTime;
  /** When the named things their rules ask about are (#301); one not in it, we don't know. */
  named?: NamedTimes;
  /** The plan itself (#295); without it, tests about it are "don't know yet". */
  event?: EventInfo;
  /** Where the person sets out from (#305), for tests about how long it takes to get to the plan. */
  home?: Home;
  /** What the person has answered about this date (#296), by `questionKey`; one not in it, we don't know. */
  answers?: ReadonlyMap<string, boolean>;
  /** The forecast for the person's town (#297), as far as it goes; past it, we don't know. */
  weather?: readonly Part[];
  /** The week the winter holiday is in where they live (#298); until picked, it may be either. */
  winterWeek?: WinterWeek | null;
}

export const MAX_BUILT = 30;
const MAX_ALTERNATIVES = 6;
const MAX_TESTS = 8;
export const MAX_GROUP = 20;
const DAY_STARTS = "05:00";

// ---------------------------------------------------------------------------
// Checking: a rule is stored whole and right, or not at all.

const ID = /^[A-Za-z0-9-]{1,64}$/;
const MONTH_DAY = /^(\d{2})-(\d{2})$/;

const whole = (v: unknown, min: number, max: number): v is number =>
  Number.isInteger(v) && (v as number) >= min && (v as number) <= max;

function numbers(value: unknown, ok: (n: number) => boolean): number[] | null {
  if (!Array.isArray(value) || value.length === 0 || value.length > 31) return null;
  if (!value.every((n) => Number.isInteger(n) && ok(n))) return null;
  return [...new Set(value as number[])].sort((a, b) => a - b);
}

function ids(value: unknown): string[] | null {
  if (!Array.isArray(value) || value.length === 0 || value.length > 20) return null;
  if (!value.every((id) => typeof id === "string" && ID.test(id))) return null;
  return [...new Set(value as string[])].sort();
}

/** "12-24" when there is such a day (29 February counts). */
function monthDay(value: unknown): string | null {
  const m = typeof value === "string" ? MONTH_DAY.exec(value) : null;
  return m && validDate(`2028-${m[1]}-${m[2]}`) ? (value as string) : null;
}

/** One test as stored, or null when anything about it is wrong or it says nothing. */
export function cleanTest(value: unknown): Test | null {
  if (typeof value !== "object" || value === null) return null;
  const t = value as Record<string, unknown>;
  if (t.not !== undefined && typeof t.not !== "boolean") return null;
  const test = bare(t);
  if (!test) return null;
  return t.not ? turned(test) : test;
}

function bare(t: Record<string, unknown>): Test | null {
  switch (t.fact) {
    case "weekday": {
      const days = numbers(t.days, (d) => d >= 1 && d <= 7);
      return days && days.length < 7 ? { fact: "weekday", days } : null;
    }
    case "clock": {
      const { to } = t;
      let { from } = t;
      if (typeof from !== "string" || typeof to !== "string") return null;
      if (!TIME.test(from) || !TIME.test(to)) return null;
      // The small hours belong to the evening before, so a day's morning begins at 05:00.
      if (from < DAY_STARTS && to > DAY_STARTS) from = DAY_STARTS;
      if (to === "00:00" && from === DAY_STARTS) return null;
      return from === to ? null : { fact: "clock", from: from as string, to };
    }
    case "month": {
      const months = numbers(t.months, (m) => m >= 1 && m <= 12);
      return months && months.length < 12 ? { fact: "month", months } : null;
    }
    case "dates": {
      const from = validDate(t.from);
      const to = validDate(t.to);
      return from && to && from <= to ? { fact: "dates", from, to } : null;
    }
    case "yearly": {
      const from = monthDay(t.from);
      const to = monthDay(t.to);
      return from && to ? { fact: "yearly", from, to } : null;
    }
    case "nth": {
      const nth = numbers(t.nth, (n) => n === -1 || (n >= 1 && n <= 5));
      return nth ? { fact: "nth", nth } : null;
    }
    case "monthDay": {
      const { from, to } = t;
      const ok = (n: unknown): n is number => whole(n, -31, 31) && n !== 0;
      if (!ok(from) || !ok(to)) return null;
      // "From the 25th to the last" is fine; the same end counted backwards is not.
      if (from > 0 === to > 0 ? from > to : from < 0) return null;
      return { fact: "monthDay", from, to };
    }
    case "parity":
      return typeof t.odd === "boolean" ? { fact: "parity", odd: t.odd } : null;
    case "everyWeeks": {
      const from = validDate(t.from);
      return whole(t.every, 2, 12) && from ? { fact: "everyWeeks", every: t.every, from } : null;
    }
    case "schoolHoliday":
      return cleanSchoolTest(t);
    case "holiday": {
      const { when, names } = t;
      if (when !== "on" && when !== "before" && when !== "after") return null;
      if (!Array.isArray(names) || !names.every((n) => HOLIDAYS.includes(n))) return null;
      return { fact: "holiday", when, names: HOLIDAYS.filter((n) => names.includes(n)) };
    }
    case "squeezed":
      return { fact: "squeezed" };
    case "dark":
      return { fact: "dark" };
    case "notice":
      return whole(t.days, 1, 366) ? { fact: "notice", days: t.days } : null;
    case "group": {
      const groups = ids(t.groups);
      return groups ? { fact: "group", groups } : null;
    }
    case "member": {
      const people = ids(t.people);
      return people ? { fact: "member", people } : null;
    }
    case "groupSize": {
      const { min, max } = t;
      if (!whole(min, 1, MAX_GROUP) || !whole(max, 1, MAX_GROUP) || min > max) return null;
      return min === 1 && max === MAX_GROUP ? null : { fact: "groupSize", min, max };
    }
    case "coming": {
      const people = ids(t.people);
      if (!people || typeof t.all !== "boolean") return null;
      return { fact: "coming", people, all: people.length > 1 && t.all };
    }
    case "comingCount": {
      const of = t.of === undefined ? undefined : ids(t.of);
      if (of === null) return null;
      // Of everyone the person is always one; of some of them it may be none.
      const least = of ? 0 : 1;
      const most = of ? of.length : MAX_GROUP;
      const { min, max } = t;
      if (!whole(min, least, most) || !whole(max, least, MAX_GROUP) || min > max) return null;
      if (min === least && max >= most) return null;
      const upTo = Math.min(max, most);
      return { fact: "comingCount", min, max: upTo, ...(of ? { of } : {}) };
    }
    case "state":
      return typeof t.state === "string" && ID.test(t.state)
        ? { fact: "state", state: t.state }
        : null;
    case "workDay": {
      const kinds = ["work", "school"].filter((k) => Array.isArray(t.kinds) && t.kinds.includes(k));
      return kinds.length > 0 ? { fact: "workDay", kinds: kinds as ("work" | "school")[] } : null;
    }
    case "emptyDay":
      return { fact: "emptyDay" };
    case "near": {
      const { what, before, after } = t;
      if (!THINGS.includes(what as never) || !whole(before, 0, 720) || !whole(after, 0, 720)) {
        return null;
      }
      return before + after > 0 ? { fact: "near", what: what as never, before, after } : null;
    }
    case "earlyNext":
      return THINGS.includes(t.what as never) && typeof t.before === "string" && TIME.test(t.before)
        ? { fact: "earlyNext", what: t.what as never, before: t.before }
        : null;
    case "lateBefore":
      return THINGS.includes(t.what as never) && typeof t.after === "string" && TIME.test(t.after)
        ? { fact: "lateBefore", what: t.what as never, after: t.after }
        : null;
    case "already": {
      const { what, per, within, atLeast, hours, sameGroup } = t;
      if (what !== "plans" && what !== "busy") return null;
      if (!PERIODS.includes(per as never) || typeof hours !== "boolean") return null;
      if (typeof sameGroup !== "boolean" || (sameGroup && what !== "plans")) return null;
      if (!whole(atLeast, 1, hours ? 200 : 50)) return null;
      const days = per === "days" ? within : 0;
      if (!whole(days, per === "days" ? 1 : 0, 60)) return null;
      return { fact: "already", what, per: per as never, within: days, atLeast, hours, sameGroup };
    }
    case "row":
      return whole(t.days, 2, 14) ? { fact: "row", days: t.days } : null;
    case "keepFree":
      return (t.per === "weekend" || t.per === "evening") &&
        whole(t.keep, 1, t.per === "weekend" ? 4 : 6)
        ? { fact: "keepFree", per: t.per, keep: t.keep }
        : null;
    case "away":
      return AWAY_WHEN.includes(t.when as never) ? { fact: "away", when: t.when as never } : null;
    case "knownComing":
      return { fact: "knownComing" };
    case "named":
      return cleanNamed(t);
    case "event":
    case "place":
    case "length":
    case "repeats":
    case "by":
    case "travel":
      return cleanEventTest(t, ids);
    case "answer":
      return cleanAnswerTest(t);
    case "sky":
    case "temperature":
    case "wind":
      return cleanWeatherTest(t);
    default:
      return null;
  }
}

/** The opposite test, said without `not` where it can be ("not on Mondays" is the other days). */
function turned(test: Test): Test {
  if (test.not) {
    const plain = { ...test };
    delete plain.not;
    return plain;
  }
  switch (test.fact) {
    case "weekday":
      return { fact: "weekday", days: [1, 2, 3, 4, 5, 6, 7].filter((d) => !test.days.includes(d)) };
    case "month":
      return {
        fact: "month",
        months: Array.from({ length: 12 }, (_, i) => i + 1).filter((m) => !test.months.includes(m)),
      };
    case "clock":
      // Turned round, "from 12 to 01" would read 01 to 12, and cleaning takes the
      // small hours out of that: it stays a "not" instead.
      if (test.to < DAY_STARTS && test.from > DAY_STARTS) return { ...test, not: true };
      return { fact: "clock", from: test.to, to: test.from };
    case "parity":
      return { fact: "parity", odd: !test.odd };
    case "groupSize":
      if (test.min === 1) return { fact: "groupSize", min: test.max + 1, max: MAX_GROUP };
      if (test.max === MAX_GROUP) return { fact: "groupSize", min: 1, max: test.min - 1 };
      return { ...test, not: true };
    case "comingCount": {
      const [least, most] = test.of ? [0, test.of.length] : [1, MAX_GROUP];
      if (test.min === least) return { ...test, min: test.max + 1, max: most };
      if (test.max === most) return { ...test, min: least, max: test.min - 1 };
      return { ...test, not: true };
    }
    case "length":
      if (test.min === 0) return { fact: "length", min: test.max + 1, max: MAX_LENGTH };
      if (test.max === MAX_LENGTH) return { fact: "length", min: 0, max: test.min - 1 };
      return { ...test, not: true };
    case "travel":
      if (test.min === 0) return { ...test, min: test.max + 1, max: MAX_TRAVEL };
      if (test.max === MAX_TRAVEL) return { ...test, min: 0, max: test.min - 1 };
      return { ...test, not: true };
    case "temperature":
    case "wind":
      return turnedWeather(test) ?? { ...test, not: true };
    default:
      return { ...test, not: true };
  }
}

/** Alternatives as stored: each once, and none that another already covers by being always true. */
export function cleanAny(value: unknown): All[] | null {
  if (!Array.isArray(value) || value.length > MAX_ALTERNATIVES) return null;
  const out: All[] = [];
  const seen = new Set<string>();
  for (const all of value) {
    if (!Array.isArray(all) || all.length > MAX_TESTS) return null;
    const tests = all.map(cleanTest);
    if (tests.some((t) => t === null)) return null;
    const once = [...new Map((tests as Test[]).map((t) => [JSON.stringify(t), t])).values()];
    const key = JSON.stringify(once);
    if (!seen.has(key)) out.push(once);
    seen.add(key);
  }
  return out;
}

/**
 * One rule as stored, or null when anything about it is wrong. A test turned
 * round in a rule's only alternative is an exception said backwards ("Fridays,
 * not the first one"), and is kept as one: the same moments, and a sentence
 * that reads the way people talk.
 *
 * Refused, beside what makes no sense: a rule that always holds (nobody means
 * never meeting anyone), and one that shuts out whoever is with a certain
 * person. That is never a silent block (docs/rules-plan.md): they could work it out.
 * Being told of it, only the person themself, is fine (#296).
 */
export function cleanBuilt(value: unknown): BuiltRule | null {
  if (typeof value !== "object" || value === null) return null;
  const r = value as Record<string, unknown>;
  if (typeof r.id !== "string" || !ID.test(r.id)) return null;
  if (!EFFECTS.includes(r.effect as Effect)) return null;
  const effect = r.effect as Effect;
  if (effect === "set" || effect === "nudge") return cleanSetup(r.id, effect, r);
  let any = cleanAny(r.any);
  let except = cleanAny(r.except ?? []);
  if (!any || !except || any.length === 0) return null;
  if (any.some((all) => all.length === 0)) any = [[]];
  // An exception that is always so leaves nothing of the rule.
  if (except.some((all) => all.length === 0)) return null;
  if (any.length === 1) {
    const backwards = any[0].filter((t) => t.not).map((t) => [turned(t)]);
    any = [any[0].filter((t) => !t.not)];
    except = cleanAny([...except, ...backwards]);
    if (!except) return null;
  }
  if (any[0].length === 0 && except.length === 0) return null;
  if ((effect === "never" || effect === "rather") && shutsOut(any, except)) return null;
  if (effect === "can" && !canFree(any, except)) return null;
  if (effect === "yes" && !(namesWho(any) && canAnswer(any, except))) return null;
  // What is freed is only what is that thing's alone (#299).
  const marked = (lists: All[]) =>
    lists.map((all) =>
      all.map((t) => (t.fact === "named" && effect === "can" ? { ...t, alone: true as const } : t)),
    );
  return { id: r.id, effect, any: marked(any), except: marked(except) };
}

/**
 * A rule that fills in a plan (#299): it asks only what the plan is before
 * anything is looked up, which group it is with and the words in its name. One
 * that nudges is about groups alone, and says how long it may be.
 */
function cleanSetup(
  id: string,
  effect: "set" | "nudge",
  r: Record<string, unknown>,
): BuiltRule | null {
  const any = cleanAny(r.any);
  const set = cleanSet(r.set);
  if (!any || !set || any.length === 0 || any.some((all) => all.length === 0)) return null;
  if (r.except !== undefined && !(Array.isArray(r.except) && r.except.length === 0)) return null;
  const nudges = effect === "nudge";
  if (set.some((p) => p.fact === "unmet") !== nudges) return null;
  const known = (t: Test) =>
    !t.not && (t.fact === "group" || (!nudges && t.fact === "event" && t.is.length === 0));
  return any.flat().every(known) ? { id, effect, any, except: [], set } : null;
}

/** The rules that say something about time: all but those that fill in a plan or find a day for one (#299). */
export const aboutTime = (rules: readonly BuiltRule[]): BuiltRule[] =>
  rules.filter((r) => r.effect !== "set" && r.effect !== "nudge");

const isWho = (t: Test) => !t.not && ["group", "member", "by"].includes(t.fact);

/** Whether a yes that is ready (#299) says whom it is for: a group, or who suggests it. Never yes to everyone. */
export const namesWho = (any: All[]): boolean =>
  any.length > 0 && any.every((all) => all.some(isWho));

/** What only they can answer they answer on the date itself, with their yes. */
const canAnswer = (any: All[], except: All[]) =>
  ![...any, ...except].flat().some((t) => t.fact === "answer");

/** The rules that say when somebody can be met; what they like, and a yes that is ready, don't. */
export const aboutBusy = (rules: readonly BuiltRule[]): BuiltRule[] =>
  aboutTime(rules).filter((r) => r.effect !== "yes");

/**
 * Whether a rule may free time (#299): never all of it, and never by asking
 * what depends on the answer: their own time as it is after the freeing, who
 * is free, or what nobody knows until there is a date.
 */
function canFree(any: All[], except: All[]): boolean {
  if (any.some((all) => all.length === 0)) return false;
  return ![...any, ...except].flat().some((t) => ownFact(t) || asksWho(t) || t.fact === "answer");
}

/**
 * Whether a rule against a date is so because a certain person is there: the
 * group's member, or coming, or among "two of these". "Only if Anders comes"
 * is the other way round, and fine.
 */
export function shutsOut(any: All[], except: All[]): boolean {
  return (
    any.some((all) => all.some((t) => leansOn(t).there)) ||
    except.some((all) => all.some((t) => leansOn(t).away))
  );
}

/** Whether a test can be true because certain people are there, and because they aren't. */
function leansOn(t: Test): { there: boolean; away: boolean } {
  let there = false;
  let away = false;
  // Always no to what a certain person suggests, they could work out too.
  if (["member", "coming", "knownComing", "by"].includes(t.fact)) there = true;
  if (t.fact === "comingCount" && t.of) {
    there = t.min > 0;
    away = t.max < t.of.length;
  }
  return t.not ? { there: away, away: there } : { there, away };
}

const asksWho = (t: Test) =>
  t.fact === "coming" || t.fact === "comingCount" || t.fact === "knownComing";

const ownFact = (t: Test) =>
  (OWN_FACTS as readonly string[]).includes(t.fact) || t.fact === "knownComing";

/** Whether a rule asks about the person's own time (#294), so it needs it to say anything. */
export const dependsOnOwn = (rule: Pick<BuiltRule, "any" | "except">): boolean =>
  [...rule.any, ...rule.except].some((all) => all.some(ownFact));

/**
 * Whether anything a rule asks about, its states with it, hangs on which week
 * the winter holiday is in (#298).
 */
export const asksWinterWeek = (
  rule: Pick<BuiltRule, "any" | "except">,
  states?: ReadonlyMap<string, All[]>,
): boolean =>
  [...rule.any, ...rule.except]
    .flat()
    .some(
      (t) =>
        asksWinter(t) || (t.fact === "state" && !!states?.get(t.state)?.flat().some(asksWinter)),
    );

/** Whether a rule asks who is coming, so it changes with the others' time and answers. */
export const dependsOnPeople = (rule: Pick<BuiltRule, "any" | "except">): boolean =>
  [...rule.any, ...rule.except].some((all) => all.some(asksWho));

/** The people a rule asks about the coming of. */
export const peopleAsked = (rule: Pick<BuiltRule, "any" | "except">): string[] => [
  ...new Set(
    [...rule.any, ...rule.except]
      .flat()
      .flatMap((t) =>
        t.fact === "coming" ? t.people : t.fact === "comingCount" ? (t.of ?? []) : [],
      ),
  ),
];

/** The states a rule asks about. */
export const statesAsked = (rule: Pick<BuiltRule, "any" | "except">): string[] => [
  ...new Set(
    [...rule.any, ...rule.except].flat().flatMap((t) => (t.fact === "state" ? [t.state] : [])),
  ),
];

/** A person's rules as sent, checked whole: null if any is wrong, there are too many, or ids repeat. */
export function cleanBuiltRules(value: unknown): BuiltRule[] | null {
  if (!Array.isArray(value) || value.length > MAX_BUILT) return null;
  const rules = value.map(cleanBuilt);
  if (rules.some((r) => r === null)) return null;
  return new Set(rules.map((r) => r!.id)).size === rules.length ? (rules as BuiltRule[]) : null;
}

/** Rules read back from storage: the ones still valid, never a failure. */
export function storedBuilt(value: unknown): BuiltRule[] {
  if (!Array.isArray(value)) return [];
  return value
    .map(cleanBuilt)
    .filter((r): r is BuiltRule => r !== null)
    .slice(0, MAX_BUILT);
}

// ---------------------------------------------------------------------------
// Moments: sorted stretches of time that don't touch, and arithmetic on them.

export type Moments = [start: number, end: number][];

/** Where something is true for certain, and where it is or may be. */
export interface Truth {
  yes: Moments;
  may: Moments;
}

export function union(...lists: Moments[]): Moments {
  const all = lists
    .flat()
    .filter(([s, e]) => e > s)
    .sort((a, b) => a[0] - b[0]);
  const out: Moments = [];
  for (const [s, e] of all) {
    const last = out[out.length - 1];
    if (last && s <= last[1]) last[1] = Math.max(last[1], e);
    else out.push([s, e]);
  }
  return out;
}

export function overlap(a: Moments, b: Moments): Moments {
  const out: Moments = [];
  for (let i = 0, j = 0; i < a.length && j < b.length;) {
    const start = Math.max(a[i][0], b[j][0]);
    const end = Math.min(a[i][1], b[j][1]);
    if (end > start) out.push([start, end]);
    if (a[i][1] < b[j][1]) i++;
    else j++;
  }
  return out;
}

export function outside(a: Moments, [from, to]: [number, number]): Moments {
  const out: Moments = [];
  let cursor = from;
  for (const [s, e] of a) {
    if (s > cursor) out.push([cursor, Math.min(s, to)]);
    cursor = Math.max(cursor, e);
    if (cursor >= to) break;
  }
  if (cursor < to) out.push([cursor, to]);
  return out;
}

export const both = (a: Truth, b: Truth): Truth => ({
  yes: overlap(a.yes, b.yes),
  may: overlap(a.may, b.may),
});

export const either = (a: Truth, b: Truth): Truth => ({
  yes: union(a.yes, b.yes),
  may: union(a.may, b.may),
});

/** Where at least `n` of the lists are true at once. */
function atLeast(lists: readonly Moments[], n: number, range: [number, number]): Moments {
  if (n <= 0) return [range];
  if (n > lists.length) return [];
  const edges = lists
    .flatMap((list) =>
      list.flatMap(([s, e]): [number, number][] => [
        [s, 1],
        [e, -1],
      ]),
    )
    .sort((a, b) => a[0] - b[0]);
  const out: Moments = [];
  let count = 0;
  for (let i = 0; i < edges.length;) {
    const at = edges[i][0];
    const before = count;
    while (i < edges.length && edges[i][0] === at) count += edges[i++][1];
    if (before < n && count >= n) out.push([at, at]);
    else if (before >= n && count < n) out[out.length - 1][1] = at;
  }
  return out;
}

/** What certainly isn't is certain; what may be may also not be. */
export const opposite = (a: Truth, range: [number, number]): Truth => ({
  yes: outside(a.may, range),
  may: outside(a.yes, range),
});

/** When a rule holds, from what each of its tests says. */
export function holds(
  rule: Pick<BuiltRule, "any" | "except">,
  range: [number, number],
  truth: (test: Test) => Truth,
): Truth {
  const always: Truth = { yes: [range], may: [range] };
  const never: Truth = { yes: [], may: [] };
  const some = (lists: All[]) =>
    lists
      .map((all) =>
        all.reduce((sum, t) => {
          const plain = truth(t);
          return both(sum, t.not ? opposite(plain, range) : plain);
        }, always),
      )
      .reduce(either, never);
  const when = some(rule.any);
  return rule.except.length === 0 ? when : both(when, opposite(some(rule.except), range));
}

// ---------------------------------------------------------------------------
// What each test says about a stretch of days.

interface LocalDay extends Day {
  start: number;
  end: number;
}

const FULL_DAY = 24 * 60 * 60_000;

/**
 * The days a search covers, worked out once for everyone's rules, and what
 * each test makes of them: a group's thirty rules ask the same few things.
 */
export class Days {
  readonly range: [number, number];
  readonly zone: string;
  private readonly days: LocalDay[] = [];
  private readonly known = new Map<string, Moments>();
  /** What tests say of someone's own time, their named things and their weather. */
  private readonly of = new Map<object, Map<string, Truth>>();

  constructor(from: number, to: number, zone = DEFAULT_ZONE) {
    this.zone = zone;
    let day = addDays(localAt(from, zone).day, -1);
    let start = at(zone, day, 5);
    while (start < to) {
      const next = addDays(day, 1);
      const end = at(zone, next, 5);
      this.days.push({ ...day, start, end });
      day = next;
      start = end;
    }
    this.range = [Math.min(from, this.days[0]?.start ?? from), start];
  }

  /** The local days themselves, for saying which a rule holds on. */
  get all(): readonly LocalDay[] {
    return this.days;
  }

  private where(is: (day: LocalDay) => boolean): Moments {
    return union(this.days.filter(is).map((d) => [d.start, d.end]));
  }

  /** `time` on a day that runs from 05:00: before that it is the next morning. */
  private on(day: LocalDay, time: string): number {
    const [h, m] = hourMinute(time);
    const after = h * 60 + m - 300 + (time < DAY_STARTS ? 1440 : 0);
    if (day.end - day.start === FULL_DAY) return day.start + after * 60_000;
    return at(this.zone, time < DAY_STARTS ? addDays(day, 1) : day, h, m);
  }

  /** The same for the same `thing`: a search asks it once for each group. */
  private once(thing: object, test: Test, group: string | null, truth: () => Truth): Truth {
    const known = this.of.get(thing) ?? new Map<string, Truth>();
    this.of.set(thing, known);
    const key = JSON.stringify([{ ...test, not: undefined }, group]);
    const said = known.get(key) ?? truth();
    known.set(key, said);
    return said;
  }

  truth(test: Test, context: Context): Truth {
    switch (test.fact) {
      case "coming":
        return this.howMany(test.people, test.all ? test.people.length : 1, Infinity, context);
      case "comingCount": {
        if (test.of) return this.howMany(test.of, test.min, test.max, context);
        const others = context.coming ? [...context.coming.keys()] : context.memberIds.slice(1);
        return this.howMany(others, test.min - 1, test.max - 1, context);
      }
      case "knownComing": {
        if (!context.own) return { yes: [], may: [this.range] };
        const known = context.memberIds.filter((id) => context.own!.known.has(id));
        return this.howMany(known, 1, Infinity, context);
      }
      case "workDay":
      case "emptyDay":
      case "near":
      case "earlyNext":
      case "lateBefore":
      case "already":
      case "row":
      case "keepFree":
      case "away": {
        if (!context.own) return { yes: [], may: [this.range] };
        const { own, groupId } = context;
        return this.once(own, test, groupId, () => {
          const moments = overlap(union(ownMoments(test, own, this.days, this.zone, groupId)), [
            this.range,
          ]);
          return { yes: moments, may: moments };
        });
      }
      case "named": {
        const spans = context.named?.get(namedKey(test));
        if (!spans) return { yes: [], may: [this.range] };
        return this.once(spans, test, null, () => {
          const moments = overlap(union(namedMoments(test, spans, this.days, this.zone)), [
            this.range,
          ]);
          return { yes: moments, may: moments };
        });
      }
      case "event":
      case "place":
      case "length":
      case "repeats":
      case "by":
      case "travel": {
        const says = eventSays(test, context.event, context.home);
        return { yes: says ? [this.range] : [], may: says === false ? [] : [this.range] };
      }
      case "answer": {
        const says = context.answers?.get(questionKey(test.question));
        return { yes: says ? [this.range] : [], may: says === false ? [] : [this.range] };
      }
      case "sky":
      case "temperature":
      case "wind": {
        const parts = context.weather;
        if (!parts) return { yes: [], may: [this.range] };
        const where = (is: boolean): Moments =>
          union(parts.filter((p) => fits(test, p) === is).map((p) => [p.start, p.end]));
        return this.once(parts, test, null, () => ({
          yes: overlap(where(true), [this.range]),
          may: outside(where(false), this.range),
        }));
      }
      case "schoolHoliday": {
        const week = context.winterWeek;
        if (week || !asksWinter(test)) {
          const moments = this.schoolDays(test, [week ?? 7]);
          return { yes: moments, may: moments };
        }
        // Until the week is picked no day in either is taken; the other holidays are known.
        return { yes: this.schoolDays(test, []), may: this.schoolDays(test, WINTER_WEEKS) };
      }
      case "state": {
        const when = context.states?.get(test.state) ?? [];
        if (when.length === 0) return { yes: [], may: [this.range] };
        return holds({ any: when, except: [] }, this.range, (t) => this.truth(t, context));
      }
    }
    const key = JSON.stringify({ ...test, not: undefined });
    // Who it is for changes between searches of the same days; the calendar doesn't.
    const asked = ["group", "member", "groupSize", "notice"].includes(test.fact);
    const moments = (asked ? null : this.known.get(key)) ?? this.moments(test, context);
    if (!asked) this.known.set(key, moments);
    return { yes: moments, may: moments };
  }

  /** The days of a school holiday test (#298), with the winter one in these weeks. */
  private schoolDays(test: SchoolTest, weeks: readonly WinterWeek[]): Moments {
    const key = JSON.stringify([test.when, test.days, test.names, weeks]);
    const known = this.known.get(key);
    if (known || this.days.length === 0) return known ?? [];
    const years = { from: this.days[0].y, to: this.days[this.days.length - 1].y };
    const spans = schoolSpans(test, years, weeks);
    const moments = this.where((d) => spans.some((s) => d.iso >= s.from && d.iso <= s.to));
    this.known.set(key, moments);
    return moments;
  }

  /** Where between `min` and `max` of these people are coming. */
  private howMany(
    people: readonly string[],
    min: number,
    max: number,
    { coming, memberIds }: Context,
  ): Truth {
    // Someone who isn't in the group isn't coming; about the others we may not know.
    const unknown = (id: string): Truth => ({
      yes: [],
      may: memberIds.includes(id) ? [this.range] : [],
    });
    const each = people.map((id) => coming?.get(id) ?? unknown(id));
    const from = (n: number): Truth => ({
      yes: atLeast(
        each.map((t) => t.yes),
        n,
        this.range,
      ),
      may: atLeast(
        each.map((t) => t.may),
        n,
        this.range,
      ),
    });
    return max >= people.length ? from(min) : both(from(min), opposite(from(max + 1), this.range));
  }

  private moments(test: Test, context: Context): Moments {
    const whole = (is: boolean): Moments => (is ? [this.range] : []);
    switch (test.fact) {
      case "weekday":
        return this.where((d) => test.days.includes(d.weekday));
      case "month":
        return this.where((d) => test.months.includes(d.m));
      case "dates":
        return this.where((d) => d.iso >= test.from && d.iso <= test.to);
      case "yearly":
        return this.where((d) => {
          const date = d.iso.slice(5);
          return test.from <= test.to
            ? date >= test.from && date <= test.to
            : date >= test.from || date <= test.to;
        });
      case "nth":
        return this.where((d) => {
          const last = d.d + 7 > daysInMonth(d);
          return test.nth.includes(Math.ceil(d.d / 7)) || (last && test.nth.includes(-1));
        });
      case "monthDay":
        return this.where((d) => {
          const size = daysInMonth(d);
          const day = (n: number) => (n > 0 ? n : size + 1 + n);
          return d.d >= day(test.from) && d.d <= day(test.to);
        });
      case "parity":
        return this.where((d) => isoWeek(d) % 2 === (test.odd ? 1 : 0));
      case "everyWeeks": {
        const [y, m, d] = test.from.split("-").map(Number);
        const first = mondayOf(Date.UTC(y, m - 1, d));
        return this.where((day) => {
          const weeks = Math.round((mondayOf(Date.parse(day.iso)) - first) / (7 * FULL_DAY));
          return weeks >= 0 && weeks % test.every === 0;
        });
      }
      case "holiday": {
        const step = test.when === "before" ? 1 : test.when === "after" ? -1 : 0;
        return this.where((d) => {
          const name = holidayOn(addDays(d, step).iso);
          return !!name && (test.names.length === 0 || test.names.includes(name));
        });
      }
      case "squeezed":
        return this.where((d) => {
          const free = (day: Day) => day.weekday > 5 || !!holidayOn(day.iso);
          const [before, after] = [addDays(d, -1), addDays(d, 1)];
          return (
            !free(d) &&
            free(before) &&
            free(after) &&
            (!!holidayOn(before.iso) || !!holidayOn(after.iso))
          );
        });
      case "clock":
        return union(
          this.days.map((d, i) => {
            const end = test.to === DAY_STARTS ? d.end : this.on(d, test.to);
            const start = this.on(d, test.from);
            if (end > start) return [start, end];
            // "Not between 10 and 16" turned round: from 16 to 10 the next day.
            const next = this.days[i + 1];
            return [start, next ? this.on(next, test.to) : d.end];
          }),
        );
      case "dark":
        return union(
          this.days.map((d) => {
            const next = addDays(d, 1);
            return [daylight(d.y, d.m, d.d).sunset, daylight(next.y, next.m, next.d).sunrise];
          }),
        );
      case "notice": {
        const today = localAt(context.now - 5 * 60 * 60_000, this.zone).day;
        return overlap([this.range], [[-Infinity, at(this.zone, addDays(today, test.days), 5)]]);
      }
      case "group":
        return whole(context.groupId !== null && test.groups.includes(context.groupId));
      case "member":
        return whole(test.people.some((id) => context.memberIds.includes(id)));
      case "groupSize": {
        const size = context.memberIds.length;
        return whole(size >= test.min && size <= test.max);
      }
      // Answered in `truth`, where what nobody knows yet can be said.
      case "schoolHoliday":
      case "coming":
      case "comingCount":
      case "state":
      case "knownComing":
      case "workDay":
      case "emptyDay":
      case "near":
      case "earlyNext":
      case "lateBefore":
      case "already":
      case "row":
      case "keepFree":
      case "away":
      case "named":
      case "event":
      case "place":
      case "length":
      case "repeats":
      case "by":
      case "travel":
      case "answer":
      case "sky":
      case "temperature":
      case "wind":
        return [];
    }
  }
}

const daysInMonth = (d: Day) => new Date(Date.UTC(d.y, d.m, 0)).getUTCDate();

const mondayOf = (ms: number) => ms - ((new Date(ms).getUTCDay() + 6) % 7) * FULL_DAY;

/** The ISO week a date is in: that of its Thursday. */
export function isoWeek(day: Pick<Day, "iso">): number {
  const thursday = mondayOf(Date.parse(day.iso)) + 3 * FULL_DAY;
  const year = new Date(thursday).getUTCFullYear();
  return 1 + Math.floor((thursday - Date.UTC(year, 0, 1)) / (7 * FULL_DAY));
}

// ---------------------------------------------------------------------------
// What a person's rules do.

/** When a person's rules of one effect certainly hold. */
export function whenHeld(
  rules: readonly BuiltRule[],
  effect: Effect,
  days: Days,
  context: Context,
): Moments {
  return union(
    ...rules
      .filter((r) => r.effect === effect)
      .map((r) => holds(r, days.range, (t) => days.truth(t, context)).yes),
  );
}

/**
 * The busy blocks one person's rules make for a group within [from, to):
 * `never` ones for "never" and `skip` ones for "rather not", as
 * personalRules.ts makes for the fixed kinds.
 */
export function builtBlocks(
  rules: readonly BuiltRule[],
  context: Context,
  from: Date,
  to: Date,
  days = new Days(from.getTime(), to.getTime()),
): { start: string; end: string; priority: "never" | "skip" }[] {
  const asked: Moments = [[from.getTime(), to.getTime()]];
  return (["never", "rather"] as const).flatMap((effect) =>
    overlap(whenHeld(rules, effect, days, context), asked).map(([start, end]) => ({
      start: new Date(start).toISOString(),
      end: new Date(end).toISOString(),
      priority: effect === "never" ? ("never" as const) : ("skip" as const),
    })),
  );
}

/** Which dates a person's rules prefer: those where at least half of the date is as they like it. */
export function preferred(
  rules: readonly BuiltRule[],
  context: Context,
  dates: readonly { start: number; end: number }[],
): boolean[] {
  if (dates.length === 0 || !rules.some((r) => r.effect === "prefer"))
    return dates.map(() => false);
  const days = new Days(
    Math.min(...dates.map((d) => d.start)),
    Math.max(...dates.map((d) => d.end)),
  );
  const liked = whenHeld(rules, "prefer", days, context);
  return dates.map(({ start, end }) => {
    const covered = overlap(liked, [[start, end]]).reduce((sum, [s, e]) => sum + e - s, 0);
    return covered * 2 >= end - start;
  });
}

// ---------------------------------------------------------------------------
// The fixed kinds.

/**
 * A rule one of the fixed kinds says just as well ("not before 10 at weekends"),
 * as that kind: it has its own screen to change it in, and older apps show it.
 * Null when it takes more than that.
 */
export function asFixedKind(rule: BuiltRule): PersonalRule | null {
  if (rule.effect !== "never" && rule.effect !== "rather") return null;
  if (rule.any.length !== 1 || rule.except.length > 0) return null;
  const base = { id: rule.id, strength: rule.effect } as const;
  const tests = [...rule.any[0]].sort((a, b) => (a.fact < b.fact ? -1 : 1));
  if (tests.length > 2 || tests.some((t) => t.not)) return null;
  const [a, b] = tests;
  // Your own time (#294): the habits the fixed kinds have had all along.
  if (a.fact === "near" && !b && a.what === "anything" && a.before === a.after) {
    return BUFFER_MINUTES.includes(a.before)
      ? { ...base, kind: "buffer", minutes: a.before }
      : null;
  }
  if (a.fact === "already" && !b) {
    const plain = a.what === "plans" && a.per === "week" && !a.hours && !a.sameGroup;
    return plain && a.atLeast <= 14 ? { ...base, kind: "perWeek", max: a.atLeast } : null;
  }
  if (a.fact === "clock" && b?.fact === "earlyNext" && b.what === "work" && a.to === DAY_STARTS) {
    const quarter = (time: string) => Number(time.slice(3)) % 15 === 0;
    const fits = a.from >= "16:00" && b.before >= "05:00" && b.before < "15:00";
    return fits && quarter(a.from) && quarter(b.before)
      ? { ...base, kind: "earlyStart", evening: a.from, morning: b.before }
      : null;
  }
  if (a.fact === "weekday" && !b) return { ...base, kind: "dayFree", days: a.days };
  if (a.fact === "clock" && (!b || b.fact === "weekday")) {
    const days = b?.fact === "weekday" ? b.days : [1, 2, 3, 4, 5, 6, 7];
    if (a.from === DAY_STARTS) return { ...base, kind: "notBefore", time: a.to, days };
    if (a.to === DAY_STARTS) return { ...base, kind: "notAfter", time: a.from, days };
    return null;
  }
  const dates = a.fact === "dates" ? a : b?.fact === "dates" ? b : null;
  if (!dates || Date.parse(dates.to) - Date.parse(dates.from) > 366 * FULL_DAY) return null;
  const quiet = { ...base, kind: "quiet", from: dates.from, to: dates.to } as const;
  if (!b) return { ...quiet, evenings: false };
  return a.fact === "clock" && a.from === "17:00" && a.to === DAY_STARTS
    ? { ...quiet, evenings: true }
    : null;
}
