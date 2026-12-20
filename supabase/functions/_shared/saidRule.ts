/**
 * A built rule (builtRules.ts) as one plain sentence, in Danish or English:
 * "Aldrig med Fodbold på fredage i april før kl. 17:00". Written from the rule
 * itself, never by the AI, so what it says is what will happen. With it the
 * next days it holds on, and each of its tests in words, for the app to show
 * and change one by one: an older app shows a newer kind of test as well.
 */
import {
  type All,
  type BuiltRule,
  type Context,
  Days,
  holds,
  MAX_GROUP,
  overlap,
  type Test,
  union,
} from "./builtRules.ts";
import type { HolidayName } from "./danishDays.ts";
import type { Lang } from "./i18n.ts";
import { DEFAULT_ZONE } from "./timezones.ts";

/** What the ids in a rule are called, and the groups it could meet. */
export interface Names {
  groups: ReadonlyMap<string, string>;
  people: ReadonlyMap<string, string>;
}

const DAYS = {
  da: ["mandag", "tirsdag", "onsdag", "torsdag", "fredag", "lørdag", "søndag"],
  en: ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"],
};
const ORDINALS = {
  da: ["første", "anden", "tredje", "fjerde", "femte"],
  en: ["first", "second", "third", "fourth", "fifth"],
};
const HOLIDAY_NAMES: Record<Lang, Record<HolidayName, string>> = {
  da: {
    newYear: "nytårsdag",
    easter: "påsken",
    ascension: "Kristi himmelfartsdag",
    whitsun: "pinsen",
    christmas: "juledagene",
  },
  en: {
    newYear: "New Year's Day",
    easter: "Easter",
    ascension: "Ascension Day",
    whitsun: "Whitsun",
    christmas: "Christmas Day and Boxing Day",
  },
};

/** "a, b og c", or with "eller". */
function list(words: string[], lang: Lang, or = false): string {
  const last = or ? (lang === "da" ? "eller" : "or") : lang === "da" ? "og" : "and";
  return words.length < 2
    ? (words[0] ?? "")
    : `${words.slice(0, -1).join(", ")} ${last} ${words[words.length - 1]}`;
}

const locale = (lang: Lang) => (lang === "da" ? "da-DK" : "en-GB");

function dateWords(iso: string, lang: Lang, year: boolean): string {
  return new Intl.DateTimeFormat(locale(lang), {
    day: "numeric",
    month: "long",
    ...(year ? { year: "numeric" } : {}),
    timeZone: "UTC",
  }).format(new Date(`${iso}T12:00:00Z`));
}

function monthName(month: number, lang: Lang): string {
  return new Intl.DateTimeFormat(locale(lang), { month: "long", timeZone: "UTC" }).format(
    new Date(Date.UTC(2027, month - 1, 15)),
  );
}

function weekdays(days: number[], lang: Lang): string {
  const key = days.join("");
  if (key === "12345") return lang === "da" ? "på hverdage" : "on weekdays";
  if (key === "67") return lang === "da" ? "i weekenden" : "at weekends";
  const names = days.map((d) => DAYS[lang][d - 1] + (lang === "da" ? "e" : "s"));
  // "mandage til torsdage" reads better than four names.
  if (days.length > 2 && days[days.length - 1] - days[0] === days.length - 1) {
    const [first, last] = [names[0], names[names.length - 1]];
    return lang === "da" ? `på ${first} til ${last}` : `on ${first} to ${last}`;
  }
  return `${lang === "da" ? "på" : "on"} ${list(names, lang)}`;
}

/** "den første og sidste fredag i måneden". */
function nthWords(nth: number[], days: number[] | null, lang: Lang): string {
  const da = lang === "da";
  const which = list(
    nth
      .filter((n) => n > 0)
      .map((n) => ORDINALS[lang][n - 1])
      .concat(nth.includes(-1) ? [da ? "sidste" : "last"] : []),
    lang,
  );
  const named = (days ?? []).map((d) => DAYS[lang][d - 1]);
  const what = days ? list(named, lang, true) : da ? "uge" : "week";
  return da
    ? `den ${which} ${what} i måneden`
    : `${days ? "on" : "in"} the ${which} ${what} of the month`;
}

function monthDayWords(from: number, to: number, lang: Lang): string {
  const da = lang === "da";
  if (to === -1 && from < 0) {
    if (from === -1) return da ? "den sidste dag i måneden" : "on the last day of the month";
    return da ? `de sidste ${-from} dage i måneden` : `the last ${-from} days of the month`;
  }
  const day = (n: number) =>
    n > 0
      ? da
        ? `den ${n}.`
        : `the ${n}${ordinalEnd(n)}`
      : da
        ? n === -1
          ? "den sidste"
          : `${-n - 1} dage før den sidste`
        : n === -1
          ? "the last day"
          : `${-n - 1} days before the last`;
  if (from === to) return da ? `${day(from)} i måneden` : `on ${day(from)} of the month`;
  return da
    ? `fra ${day(from)} til ${day(to)} i måneden`
    : `from ${day(from)} to ${day(to)} of the month`;
}

const ordinalEnd = (n: number) =>
  n % 100 >= 11 && n % 100 <= 13 ? "th" : (["th", "st", "nd", "rd"][n % 10] ?? "th");

/** One test as words that fit in a sentence: "på fredage", "før kl. 17:00". */
export function testWords(test: Test, names: Names, lang: Lang): string {
  const da = lang === "da";
  if (test.not) {
    const plain = { ...test, not: undefined } as Test;
    switch (test.fact) {
      case "group":
        return da
          ? `med andre end ${groupNames(test.groups, names, lang)}`
          : `with anyone but ${groupNames(test.groups, names, lang)}`;
      case "member":
        return da
          ? `med grupper uden ${personNames(test.people, names, lang)}`
          : `with groups without ${personNames(test.people, names, lang)}`;
      case "dark":
        return da ? "mens det er lyst" : "while it is light";
      case "notice":
        return da
          ? `når der er ${test.days} dage til eller mere`
          : `when it is ${test.days} days away or more`;
      default:
        return `${da ? "undtagen" : "except"} ${testWords(plain, names, lang)}`;
    }
  }
  switch (test.fact) {
    case "weekday":
      return weekdays(test.days, lang);
    case "clock":
      if (test.from === "05:00") return da ? `før kl. ${test.to}` : `before ${test.to}`;
      if (test.to === "05:00") return da ? `efter kl. ${test.from}` : `after ${test.from}`;
      return da ? `mellem kl. ${test.from} og ${test.to}` : `between ${test.from} and ${test.to}`;
    case "month":
      return `${da ? "i" : "in"} ${list(
        test.months.map((m) => monthName(m, lang)),
        lang,
      )}`;
    case "dates": {
      if (test.from === test.to) {
        return `${da ? "den" : "on"} ${dateWords(test.from, lang, true)}`;
      }
      const [from, to] = [dateWords(test.from, lang, false), dateWords(test.to, lang, true)];
      return da ? `fra ${from} til ${to}` : `from ${from} to ${to}`;
    }
    case "yearly": {
      const [from, to] = [test.from, test.to].map((d) => dateWords(`2028-${d}`, lang, false));
      if (test.from === test.to) return da ? `den ${from} hvert år` : `on ${from} every year`;
      return da ? `fra ${from} til ${to} hvert år` : `from ${from} to ${to} every year`;
    }
    case "nth":
      return nthWords(test.nth, null, lang);
    case "monthDay":
      return monthDayWords(test.from, test.to, lang);
    case "parity":
      if (da) return test.odd ? "i ulige uger" : "i lige uger";
      return test.odd ? "in odd weeks" : "in even weeks";
    case "everyWeeks": {
      const from = dateWords(test.from, lang, false);
      if (da) return `${test.every === 2 ? "hver anden" : `hver ${test.every}.`} uge fra ${from}`;
      return test.every === 2
        ? `every other week from ${from}`
        : `every ${test.every} weeks from ${from}`;
    }
    case "holiday": {
      const named = list(
        test.names.map((n) => HOLIDAY_NAMES[lang][n]),
        lang,
        true,
      );
      if (test.when === "on") {
        if (da)
          return named ? `i ${named}`.replace(/^i (nytårsdag|Kristi)/, "på $1") : "på helligdage";
        return named ? `at ${named}`.replace(/^at (New|Asc|Chr)/, "on $1") : "on public holidays";
      }
      const what = named || (da ? "en helligdag" : "a public holiday");
      if (da) return `dagen ${test.when === "before" ? "før" : "efter"} ${what}`;
      return `the day ${test.when} ${what}`;
    }
    case "squeezed":
      return da ? "på indeklemte dage" : "on days squeezed between holidays";
    case "dark":
      return da ? "når det er mørkt" : "when it is dark";
    case "notice":
      if (da) return `med under ${test.days === 1 ? "en dags" : `${test.days} dages`} varsel`;
      return `with less than ${test.days === 1 ? "a day's" : `${test.days} days'`} notice`;
    case "group":
      return `${da ? "med" : "with"} ${groupNames(test.groups, names, lang)}`;
    case "member":
      return da
        ? `med grupper, hvor ${personNames(test.people, names, lang)} er med`
        : `with groups ${personNames(test.people, names, lang)} is in`;
    case "groupSize": {
      const { min, max } = test;
      const size =
        min === max
          ? String(min)
          : max === MAX_GROUP
            ? da
              ? `mindst ${min}`
              : `at least ${min}`
            : min === 1
              ? da
                ? `højst ${max}`
                : `at most ${max}`
              : da
                ? `${min} til ${max}`
                : `${min} to ${max}`;
      return da ? `med grupper på ${size}` : `with groups of ${size}`;
    }
  }
}

function groupNames(ids: string[], names: Names, lang: Lang): string {
  const gone = lang === "da" ? "en gruppe, du ikke er i længere" : "a group you have left";
  return list([...new Set(ids.map((id) => names.groups.get(id) ?? gone))], lang, true);
}

function personNames(ids: string[], names: Names, lang: Lang): string {
  const gone = lang === "da" ? "en, der ikke er her længere" : "someone who is gone";
  return list([...new Set(ids.map((id) => names.people.get(id) ?? gone))], lang, true);
}

/** Who, then which days, then which hours: the order people say them in. */
const ORDER: Test["fact"][] = [
  "group",
  "member",
  "groupSize",
  "nth",
  "weekday",
  "holiday",
  "squeezed",
  "parity",
  "everyWeeks",
  "monthDay",
  "month",
  "yearly",
  "dates",
  "clock",
  "dark",
  "notice",
];

/**
 * Tests that must all be true, as one phrase: "med Fodbold på fredage i april
 * før kl. 17:00". `outer` is the weekday the rule itself is about, so its
 * exception can say "den første fredag" and not "den første uge".
 */
function allWords(all: All, names: Names, lang: Lang, outer?: Test): string {
  const sorted = [...all].sort(
    (a, b) => Number(!!a.not) - Number(!!b.not) || ORDER.indexOf(a.fact) - ORDER.indexOf(b.fact),
  );
  const nth = sorted.find((t) => t.fact === "nth" && !t.not);
  const day = sorted.find((t) => t.fact === "weekday") ?? outer;
  return sorted
    .filter((t) => !(nth && t === day))
    .map((t) =>
      nth && t === nth && nth.fact === "nth" && day?.fact === "weekday"
        ? nthWords(nth.nth, day.days, lang)
        : testWords(t, names, lang),
    )
    .join(" ");
}

/** "Only ...": it always holds, but for its exceptions. */
const isAlways = (rule: BuiltRule) => rule.any.length === 1 && rule.any[0].length === 0;

/** The whole rule in one sentence, without a full stop. */
export function sayRule(rule: BuiltRule, names: Names, lang: Lang): string {
  const da = lang === "da";
  const outer = rule.any.length === 1 ? rule.any[0].find((t) => t.fact === "weekday") : undefined;
  const either = (lists: All[], day?: Test) =>
    lists.map((all) => allWords(all, names, lang, day)).join(da ? ", eller " : ", or ");
  if (isAlways(rule)) {
    const only = { never: da ? "Kun" : "Only", rather: da ? "Helst kun" : "Preferably only" };
    // "I like every day but Mondays" says no more than that.
    const start =
      rule.effect === "prefer" ? (da ? "Helst ikke" : "Preferably not") : only[rule.effect];
    return `${start} ${either(rule.except)}`;
  }
  const start = {
    never: da ? "Aldrig" : "Never",
    rather: da ? "Helst ikke" : "Rather not",
    prefer: da ? "Helst" : "Preferably",
  }[rule.effect];
  const except =
    rule.except.length > 0 ? `, ${da ? "undtagen" : "except"} ${either(rule.except, outer)}` : "";
  return `${start} ${either(rule.any)}${except}`;
}

// ---------------------------------------------------------------------------
// The days it holds on.

/** How far ahead a rule's days are shown, and how many. */
const AHEAD_MS = 400 * 86_400_000;
const SHOWN = 3;
/** A day's waking hours, for telling whether a rule leaves anything. */
const WAKING_FROM = 3 * 60 * 60_000;
const WAKING_TO = 18 * 60 * 60_000;

export interface SaidTest {
  text: string;
  /** Where it stands in the rule: rule[in][all][test]. */
  in: "any" | "except";
  all: number;
  test: number;
}

/** A rule and everything a screen shows of it. */
export interface SaidRule {
  rule: BuiltRule;
  say: string;
  tests: SaidTest[];
  /**
   * The next days it is about ("2027-04-09"), at most three; empty when there
   * are none within a year. The days it holds on, but for an "only" rule the
   * days it leaves (`only`): the others are nearly all of them.
   */
  next: string[];
  only: boolean;
  /** A never rule that leaves next to nothing, whoever the plan is with. */
  leavesNothing: boolean;
}

/** The calendar ahead, shared by every rule said at once. */
export const daysAhead = (now: number) => new Days(now, now + AHEAD_MS, DEFAULT_ZONE);

export function said(
  rule: BuiltRule,
  names: Names,
  contexts: readonly Context[],
  now: number,
  lang: Lang,
  days = daysAhead(now),
): SaidRule {
  const held = contexts.map((c) => holds(rule, days.range, (t) => days.truth(t, c)).yes);
  const only = isAlways(rule);
  const about = only
    ? contexts.map((c) => {
        const left = { any: rule.except, except: [] };
        return holds(left, days.range, (t) => days.truth(t, c)).yes;
      })
    : held;
  const somewhere = overlap(union(...about), [[now, days.range[1]]]);
  const next: string[] = [];
  let at = 0;
  for (const day of days.all) {
    while (at < somewhere.length && somewhere[at][1] <= day.start) at++;
    if (at >= somewhere.length || next.length === SHOWN) break;
    if (somewhere[at][0] < day.end) next.push(day.iso);
  }
  const waking = days.all
    .slice(1, 91)
    .map((d): [number, number] => [d.start + WAKING_FROM, d.start + WAKING_TO]);
  const asked = waking.reduce((sum, [s, e]) => sum + e - s, 0);
  const leavesNothing =
    rule.effect === "never" &&
    held.every((h) => overlap(h, waking).reduce((sum, [s, e]) => sum + e - s, 0) > 0.97 * asked);
  const tests = (["any", "except"] as const).flatMap((where) =>
    rule[where].flatMap((all, a) =>
      all.map((t, i) => ({ text: testWords(t, names, lang), in: where, all: a, test: i })),
    ),
  );
  return { rule, say: sayRule(rule, names, lang), tests, next, only, leavesNothing };
}
