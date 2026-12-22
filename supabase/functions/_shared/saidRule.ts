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
  dependsOnOwn,
  asksWinterWeek,
  dependsOnPeople,
  holds,
  MAX_GROUP,
  type Moments,
  overlap,
  statesAsked,
  type Test,
  union,
} from "./builtRules.ts";
import { questionsOf } from "./askMe.ts";
import { asksEvent, type EventIs, MAX_LENGTH } from "./eventAsks.ts";
import type { HolidayName } from "./danishDays.ts";
import type { Lang } from "./i18n.ts";
import type { Kind } from "./labelAi.ts";
import { type NamedTest, waitsForPhone } from "./namedTime.ts";
import { type RuleState, statesById } from "./ruleStates.ts";
import type { SetPart } from "./setups.ts";
import { DEFAULT_ZONE } from "./timezones.ts";
import type { SchoolHoliday, SchoolTest, WinterWeek } from "./schoolHolidays.ts";
import { asksTravel, asksWay, MAX_TRAVEL, type TravelBy, type TravelTest } from "./travel.ts";
import { asksWeather, COLDEST, HOTTEST, MAX_WIND, type Sky, type WeatherTest } from "./weather.ts";

/** What the ids in a rule are called, and the groups it could meet. */
export interface Names {
  groups: ReadonlyMap<string, string>;
  people: ReadonlyMap<string, string>;
  /** The person's own states (#293). */
  states: ReadonlyMap<string, string>;
  /** The person's own town (#297), for the weather; none picked yet. */
  town?: string;
  /** The week the winter holiday is in where they live (#298); none picked yet. */
  winterWeek?: WinterWeek | null;
  /** How they get around (#305); without it such a rule can't say anything. */
  travelBy?: TravelBy | null;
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

const SCHOOL_NAMES: Record<Lang, Record<SchoolHoliday, string>> = {
  da: {
    autumn: "efterårsferien",
    christmas: "juleferien",
    winter: "vinterferien",
    easter: "påskeferien",
    summer: "sommerferien",
  },
  en: {
    autumn: "the autumn holiday",
    christmas: "the Christmas holiday",
    winter: "the winter holiday",
    easter: "the Easter holiday",
    summer: "the summer holiday",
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
      case "coming":
        return comingWords(test.people, test.all, true, names, lang);
      case "state":
        return stateWords(test.state, true, names, lang);
      case "workDay":
      case "emptyDay":
      case "knownComing":
        return ownWords(plain, true, lang);
      case "event":
      case "place":
      case "repeats":
      case "by":
        return eventWords(plain, true, names, lang);
      case "answer":
        return answerWords(test.question, false, lang);
      case "sky":
        return skyWords(test.is, true, lang);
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
    case "schoolHoliday":
      return schoolWords(test, lang);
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
      const size = howMany(min, max, 1, MAX_GROUP, lang);
      return da ? `med grupper på ${size}` : `with groups of ${size}`;
    }
    case "coming":
      return comingWords(test.people, test.all, false, names, lang);
    case "comingCount": {
      const { min, max, of } = test;
      if (!of) {
        const size = howMany(min, max, 1, MAX_GROUP, lang);
        return da ? `når vi er ${size}` : `when there are ${size} of us`;
      }
      const size = howMany(min, max, 0, of.length, lang);
      const who = personNames(of, names, lang, false);
      if (max === 0) return da ? `når ingen af ${who} kommer` : `when none of ${who} come`;
      return da ? `når ${size} af ${who} kommer` : `when ${size} of ${who} come`;
    }
    case "state":
      return stateWords(test.state, false, names, lang);
    case "named":
      return namedWords(test, lang);
    case "event":
    case "place":
    case "length":
    case "repeats":
    case "by":
    case "travel":
      return eventWords(test, false, names, lang);
    case "answer":
      return answerWords(test.question, true, lang);
    case "sky":
      return skyWords(test.is, false, lang);
    case "temperature":
    case "wind":
      return measureWords(test, lang);
    default:
      return ownWords(test, false, lang);
  }
}

/** A school holiday (#298): "i efterårsferien", "i ugen før sommerferien". */
function schoolWords({ when, days, names }: SchoolTest, lang: Lang): string {
  const da = lang === "da";
  const named = list(
    names.map((n) => SCHOOL_NAMES[lang][n]),
    lang,
    true,
  );
  if (when === "on") {
    if (da) return `i ${named || "skoleferierne"}`;
    return `in ${named || "the school holidays"}`;
  }
  const what = named || (da ? "en skoleferie" : "a school holiday");
  if (da) {
    const span = days === 1 ? "dagen" : days === 7 ? "i ugen" : `i de ${days} dage`;
    return `${span} ${when === "before" ? "før" : "efter"} ${what}`;
  }
  const span = days === 1 ? "the day" : days === 7 ? "in the week" : `in the ${days} days`;
  return `${span} ${when} ${what}`;
}

/** What only the person can answer (#296): 'når du svarer ja til "Har du fået løn?"'. */
function answerWords(question: string, yes: boolean, lang: Lang): string {
  if (lang === "da") return `når du svarer ${yes ? "ja" : "nej"} til "${question}"`;
  return `when you answer ${yes ? "yes" : "no"} to "${question}"`;
}

const SKY_WORDS: Record<Lang, Record<Sky, string>> = {
  da: {
    sunny: "solskin eller klart vejr",
    cloudy: "gråvejr",
    rain: "regn",
    snow: "sne",
    thunder: "torden",
  },
  en: {
    sunny: "sunny or clear",
    cloudy: "overcast",
    rain: "raining",
    snow: "snowing",
    thunder: "thundering",
  },
};

/** "når der er regn eller sne", "when it isn't sunny or clear". */
function skyWords(is: readonly Sky[], not: boolean, lang: Lang): string {
  const what = list(
    is.map((s) => SKY_WORDS[lang][s]),
    lang,
    true,
  );
  if (lang === "da") return `når der ${not ? "ikke er" : "er"} ${what}`;
  return `when it ${not ? "isn't" : "is"} ${what}`;
}

/** "når der er mindst 20 grader", "when the wind is under 10 m/s". */
function measureWords(test: Extract<WeatherTest, { min: number }>, lang: Lang): string {
  const da = lang === "da";
  const wind = test.fact === "wind";
  const [least, most] = wind ? [0, MAX_WIND] : [COLDEST, HOTTEST];
  const { min, max } = test;
  // Whole numbers: up to 9 is under 10.
  const size =
    max === most
      ? `${da ? "mindst" : "at least"} ${min}`
      : min === least
        ? `under ${max + 1}`
        : `${min} ${da ? "til" : "to"} ${max}`;
  if (wind) return da ? `når vinden er ${size} m/s` : `when the wind is ${size} m/s`;
  return da ? `når der er ${size} grader` : `when it is ${size} degrees`;
}

/** What a plan is or involves (#295), as it is said after "når det er" or "when it is"; the rest say it whole. */
const EVENT_WORDS: Record<Lang, Record<EventIs, string>> = {
  da: {
    dinner: "en middag",
    lunch: "en frokost",
    coffee: "en kaffe",
    drinks: "drinks",
    party: "en fest",
    birthday: "en fødselsdag",
    sport: "sport",
    game: "spil",
    culture: "en koncert, film eller lignende",
    walk: "en gåtur",
    study: "læsning",
    trip: "en tur",
    alcohol: "noget med alkohol",
    lateNight: "en sen aften",
    exercise: "noget hårdt for kroppen",
    travel: "noget med en lang rejse",
    outdoors: "udendørs",
    online: "online",
    overnight: "med overnatning",
  },
  en: {
    dinner: "a dinner",
    lunch: "a lunch",
    coffee: "a coffee",
    drinks: "drinks",
    party: "a party",
    birthday: "a birthday",
    sport: "sport",
    game: "a game",
    culture: "a concert, film or the like",
    walk: "a walk",
    study: "studying",
    trip: "a trip",
    alcohol: "something with alcohol",
    lateNight: "a late night",
    exercise: "hard on the body",
    travel: "a long journey away",
    outdoors: "outdoors",
    online: "online",
    overnight: "overnight",
  },
};

/** "3 timer", "2 dage", "1 time og 30 minutter". */
function lengthWords(minutes: number, lang: Lang): string {
  const da = lang === "da";
  const some = (n: number, one: string, more: string) => `${n} ${n === 1 ? one : more}`;
  if (minutes >= 1440 && minutes % 1440 === 0) {
    return some(minutes / 1440, da ? "dag" : "day", da ? "dage" : "days");
  }
  const [h, m] = [Math.floor(minutes / 60), minutes % 60];
  const parts = [
    ...(h > 0 ? [some(h, da ? "time" : "hour", da ? "timer" : "hours")] : []),
    ...(m > 0 || h === 0 ? [some(m, da ? "minut" : "minute", da ? "minutter" : "minutes")] : []),
  ];
  return list(parts, lang);
}

/** What the plan itself is (#295): "når det er en middag", "når det varer over 3 timer". */
function eventWords(test: Test, not: boolean, names: Names, lang: Lang): string {
  const da = lang === "da";
  switch (test.fact) {
    case "event": {
      // "ikke er en middag eller en frokost": or, whichever way round.
      const kinds = list(
        test.is.map((k) => EVENT_WORDS[lang][k]),
        lang,
        true,
      );
      const words = list(
        test.words.map((w) => `"${w}"`),
        lang,
        true,
      );
      const parts = da
        ? [
            ...(kinds ? [`det ${not ? "ikke er" : "er"} ${kinds}`] : []),
            ...(words ? [`${words} ${not ? "ikke passer" : "passer"}`] : []),
          ]
        : [
            ...(kinds ? [`it ${not ? "isn't" : "is"} ${kinds}`] : []),
            ...(words ? [`${words} ${not ? "doesn't fit" : "fits"}`] : []),
          ];
      const link = not ? (da ? " og " : " and ") : da ? " eller " : " or ";
      return `${da ? "når" : "when"} ${parts.join(link)}`;
    }
    case "place": {
      const where = list(
        test.places.map((p) => p.replace(/(^|[ -])\p{L}/gu, (c) => c.toUpperCase())),
        lang,
        true,
      );
      if (da) return not ? `når stedet ikke er ${where}` : `når stedet er ${where}`;
      return not ? `when the place isn't ${where}` : `when the place is ${where}`;
    }
    case "length": {
      const { min, max } = test;
      // Kept to the minute: "over 3 timer" is from 181, "under 3 timer" to 179.
      const over = min % 60 === 1 || min % 1440 === 1;
      const under = max % 60 === 59;
      if (max === MAX_LENGTH) {
        const n = lengthWords(over ? min - 1 : min, lang);
        if (da) return `når det varer ${over ? "over" : "mindst"} ${n}`;
        return `when it lasts ${over ? "over" : "at least"} ${n}`;
      }
      if (min === 0) {
        const n = lengthWords(under ? max + 1 : max, lang);
        if (da) return `når det varer ${under ? "under" : "højst"} ${n}`;
        return `when it lasts ${under ? "under" : "at most"} ${n}`;
      }
      const [a, b] = [lengthWords(min, lang), lengthWords(max, lang)];
      return da ? `når det varer ${a} til ${b}` : `when it lasts ${a} to ${b}`;
    }
    case "repeats":
      if (da) return not ? "når det kun er en enkelt gang" : "når det er noget fast";
      return not ? "when it is a one-off" : "when it is a regular thing";
    case "by": {
      const who = personNames(test.people, names, lang);
      if (da) return `når ${who} ${not ? "ikke foreslår" : "foreslår"} det`;
      return `when ${who} ${not ? "doesn't suggest" : "suggests"} it`;
    }
    case "travel":
      return travelWords(test, not, lang);
    default:
      return "";
  }
}

const BY_WORDS: Record<Lang, Record<TravelBy, string>> = {
  da: { car: "i bil", transit: "med bus og tog", bike: "på cykel" },
  en: { car: "by car", transit: "by bus and train", bike: "by bike" },
};

/** How long it takes to get there (#305): "når der er over 40 minutter dertil på cykel". */
function travelWords({ min, max, by }: TravelTest, not: boolean, lang: Lang): string {
  const da = lang === "da";
  // Kept to the minute: "over 40" is from 41, "under 30" to 29.
  const [over, under] = [min % 5 === 1, max % 5 === 4];
  const size =
    max === MAX_TRAVEL
      ? `${over ? "over" : da ? "mindst" : "at least"} ${lengthWords(over ? min - 1 : min, lang)}`
      : min === 0
        ? `${under ? "under" : da ? "højst" : "at most"} ${lengthWords(under ? max + 1 : max, lang)}`
        : `${lengthWords(min, lang)} ${da ? "til" : "to"} ${lengthWords(max, lang)}`;
  const how = by ? ` ${BY_WORDS[lang][by]}` : "";
  if (da) return `når der ${not ? "ikke er" : "er"} ${size} dertil${how}`;
  return `when it ${not ? "doesn't take" : "takes"} ${size} to get there${how}`;
}

/** Each kind of thing in a calendar, as it is said after "dagen efter". */
const THING_WORDS: Record<Lang, Partial<Record<Kind, string>>> = {
  da: {
    exam: "en eksamen",
    deadline: "en aflevering",
    presentation: "en fremlæggelse",
    interview: "en jobsamtale",
    lecture: "undervisning",
    study: "læsning",
    work: "arbejde",
    shift: "en vagt",
    meeting: "et møde",
    appointment: "en aftale som læge eller frisør",
    flight: "en flyrejse",
    travel: "en rejse",
    stay: "en overnatning",
    wedding: "et bryllup",
    funeral: "en begravelse",
    birthday: "en fødselsdag",
    party: "en fest",
    dinner: "en middag",
    social: "noget socialt",
    sport: "træning",
    competition: "en kamp eller konkurrence",
    show: "en koncert eller forestilling",
    vacation: "en ferie",
    family: "noget med familien",
    chores: "gøremål",
  },
  en: {
    exam: "an exam",
    deadline: "a deadline",
    presentation: "a presentation",
    interview: "a job interview",
    lecture: "a class",
    study: "studying",
    work: "work",
    shift: "a shift",
    meeting: "a meeting",
    appointment: "an appointment",
    flight: "a flight",
    travel: "a journey",
    stay: "a night away",
    wedding: "a wedding",
    funeral: "a funeral",
    birthday: "a birthday",
    party: "a party",
    dinner: "a dinner",
    social: "something social",
    sport: "training",
    competition: "a match or competition",
    show: "a concert or show",
    vacation: "a holiday",
    family: "something with the family",
    chores: "chores",
  },
};

/** A named thing in your calendar (#301): "dagen efter en nattevagt", "på dage med "Kor" i din kalender". */
function namedWords(test: NamedTest, lang: Lang): string {
  const da = lang === "da";
  const nightShift = test.night && test.kinds.length === 1 && test.kinds[0] === "shift";
  const what = list(
    [
      ...(nightShift
        ? [da ? "en nattevagt" : "a night shift"]
        : test.kinds.map((k) => THING_WORDS[lang][k] ?? k)),
      ...test.words.map((w) => `"${w[0].toUpperCase()}${w.slice(1)}"`),
    ],
    lang,
    true,
  );
  const through = test.night && !nightShift ? (da ? " om natten" : " at night") : "";
  // A word from a title says where it stands; a kind says itself what it is.
  const where = test.words.length > 0 ? (da ? " i din kalender" : " in your calendar") : "";
  const thing = `${what}${through}${where}`;
  const n = test.days;
  switch (test.when) {
    case "during":
      return da ? `mens du har ${thing}` : `while you have ${thing}`;
    case "sameDay":
      return da ? `på dage med ${thing}` : `on days with ${thing}`;
    case "before":
      if (n === 1) return da ? `dagen før ${thing}` : `the day before ${thing}`;
      return da ? `i de ${n} dage før ${thing}` : `in the ${n} days before ${thing}`;
    case "after":
      if (n === 1) return da ? `dagen efter ${thing}` : `the day after ${thing}`;
      return da ? `i de ${n} dage efter ${thing}` : `in the ${n} days after ${thing}`;
  }
}

/** A test about your own time (#294), in words; `not` only for the ones with an opposite of their own. */
function ownWords(test: Test, not: boolean, lang: Lang): string {
  const da = lang === "da";
  const thing = (what: "anything" | "work" | "plan") =>
    ({
      anything: da ? "noget i din kalender" : "something in your calendar",
      work: da ? "arbejde eller skole" : "work or school",
      plan: da ? "en aftale" : "a plan",
    })[what];
  const minutes = (n: number) => {
    if (n === 60) return da ? "en time" : "an hour";
    if (n % 60 === 0) return da ? `${n / 60} timer` : `${n / 60} hours`;
    return da ? `${n} minutter` : `${n} minutes`;
  };
  switch (test.fact) {
    case "workDay": {
      const both = test.kinds.length === 2;
      if (not) {
        if (da)
          return both
            ? "på dage, hvor du har fri"
            : test.kinds[0] === "work"
              ? "på dage, hvor du ikke arbejder"
              : "på dage uden skole";
        return both
          ? "on your days off"
          : test.kinds[0] === "work"
            ? "on days you don't work"
            : "on days without school";
      }
      if (da)
        return both
          ? "på dage med arbejde eller skole"
          : test.kinds[0] === "work"
            ? "på dage, hvor du arbejder"
            : "på dage med skole";
      return both
        ? "on days with work or school"
        : test.kinds[0] === "work"
          ? "on days you work"
          : "on school days";
    }
    case "emptyDay":
      if (not)
        return da ? "på dage med noget i din kalender" : "on days with something in your calendar";
      return da ? "på helt tomme dage" : "on completely empty days";
    case "knownComing":
      if (not) return da ? "når ingen, du kender, kommer" : "when nobody you know is coming";
      return da ? "når en, du kender, kommer" : "when someone you know is coming";
    case "near": {
      const what = thing(test.what);
      const [b, a] = [minutes(test.before), minutes(test.after)];
      if (test.before > 0 && test.after > 0) {
        return da ? `i ${b} før og ${a} efter ${what}` : `${b} before and ${a} after ${what}`;
      }
      if (test.before > 0) {
        return da ? `i ${b} før ${what}` : `in the ${b.replace(/^an /, "")} before ${what}`;
      }
      return da ? `i ${a} efter ${what}` : `for ${a} after ${what}`;
    }
    case "earlyNext":
      return da
        ? `når du har ${thing(test.what)} før kl. ${test.before} dagen efter`
        : `when you have ${thing(test.what)} before ${test.before} the next day`;
    case "lateBefore":
      return da
        ? `dagen efter ${thing(test.what)}, der sluttede efter kl. ${test.after}`
        : `the day after ${thing(test.what)} that ended after ${test.after}`;
    case "already": {
      const n = test.atLeast;
      const what = test.hours
        ? da
          ? `${n} ${n === 1 ? "times" : "timers"} ${test.what === "plans" ? "aftaler" : "ting i kalenderen"}`
          : `${n} hour${n === 1 ? "" : "s"} of ${test.what === "plans" ? "plans" : "things in your calendar"}`
        : test.what === "plans"
          ? da
            ? n === 1
              ? "en aftale"
              : `${n} aftaler`
            : n === 1
              ? "a plan"
              : `${n} plans`
          : da
            ? n === 1
              ? "noget i kalenderen"
              : `${n} ting i kalenderen`
            : n === 1
              ? "something in your calendar"
              : `${n} things in your calendar`;
      const group = test.sameGroup ? (da ? " med samme gruppe" : " with the same group") : "";
      const when = {
        day: da ? "samme dag" : "that day",
        week: da ? "samme uge" : "that week",
        weekend: da ? "samme weekend" : "that weekend",
        month: da ? "samme måned" : "that month",
        days: da ? `inden for ${test.within} dage` : `within ${test.within} days`,
      }[test.per];
      return da
        ? `når du allerede har ${what}${group} ${when}`
        : `when you already have ${what}${group} ${when}`;
    }
    case "row":
      return da
        ? `når det bliver ${test.days} dage i træk med aftaler`
        : `when it would make ${test.days} days in a row with plans`;
    case "keepFree": {
      const weekend = test.per === "weekend";
      if (test.keep === 1) {
        return da
          ? `når det tager din sidste frie ${weekend ? "weekend i måneden" : "aften i ugen"}`
          : `when it takes your last free ${weekend ? "weekend that month" : "evening that week"}`;
      }
      return da
        ? `når du ellers får under ${test.keep} frie ${weekend ? "weekender i måneden" : "aftener i ugen"}`
        : `when it would leave fewer than ${test.keep} free ${weekend ? "weekends that month" : "evenings that week"}`;
    }
    case "away":
      return {
        during: da ? "mens du er væk" : "while you are away",
        leave: da ? "den dag, du rejser" : "the day you leave",
        home: da ? "den dag, du kommer hjem" : "the day you come home",
        before: da ? "dagen før, du rejser" : "the day before you leave",
        after: da ? "dagen efter, du er kommet hjem" : "the day after you come home",
      }[test.when];
    default:
      return "";
  }
}

/** "mindst 4", "højst 3", "2", "3 til 5". */
function howMany(min: number, max: number, least: number, most: number, lang: Lang): string {
  const da = lang === "da";
  if (min === max) return String(min);
  if (max >= most) return da ? `mindst ${min}` : `at least ${min}`;
  if (min <= least) return da ? `højst ${max}` : `at most ${max}`;
  return da ? `${min} til ${max}` : `${min} to ${max}`;
}

/** "når Anders kommer", "når hverken Anders eller Ida kommer". */
function comingWords(
  people: string[],
  all: boolean,
  not: boolean,
  names: Names,
  lang: Lang,
): string {
  const da = lang === "da";
  const who = personNames(people, names, lang, !all);
  if (people.length === 1) {
    if (da) return `når ${who} ${not ? "ikke kommer" : "kommer"}`;
    return `when ${who} ${not ? "isn't coming" : "is coming"}`;
  }
  if (all) {
    const two = people.length === 2;
    if (da) return `når ${not ? "ikke " : ""}${two ? "både" : "alle af"} ${who} kommer`;
    return `when ${not ? "not " : ""}${two ? "both" : "all of"} ${who} are coming`;
  }
  if (da) return not ? `når hverken ${who} kommer` : `når ${who} kommer`;
  return not ? `when neither ${who} is coming` : `when ${who} is coming`;
}

function stateWords(id: string, not: boolean, names: Names, lang: Lang): string {
  const name = names.states.get(id);
  if (lang === "da") {
    const what = name ? `"${name}"` : "en periode, du har slettet,";
    return `når ${what} ${not ? "ikke gælder" : "gælder"}`;
  }
  const what = name ? `"${name}"` : "a period you deleted";
  return `when ${what} ${not ? "doesn't apply" : "applies"}`;
}

function groupNames(ids: string[], names: Names, lang: Lang): string {
  const gone = lang === "da" ? "en gruppe, du ikke er i længere" : "a group you have left";
  return list([...new Set(ids.map((id) => names.groups.get(id) ?? gone))], lang, true);
}

function personNames(ids: string[], names: Names, lang: Lang, or = true): string {
  const gone = lang === "da" ? "en, der ikke er her længere" : "someone who is gone";
  return list([...new Set(ids.map((id) => names.people.get(id) ?? gone))], lang, or);
}

/** Who, then which days, then which hours: the order people say them in. */
const ORDER: Test["fact"][] = [
  "group",
  "member",
  "groupSize",
  "by",
  "event",
  "place",
  "length",
  "travel",
  "repeats",
  "nth",
  "weekday",
  "holiday",
  "schoolHoliday",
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
  "coming",
  "comingCount",
  "state",
  "knownComing",
  "workDay",
  "emptyDay",
  "away",
  "earlyNext",
  "lateBefore",
  "near",
  "already",
  "row",
  "keepFree",
  "named",
  "sky",
  "temperature",
  "wind",
  "answer",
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

/** Asked, or told (#296): "Du får besked om datoer dagen før en eksamen". */
const ABOUT = {
  da: { ask: "Du bliver spurgt først om", tell: "Du får besked om" },
  en: { ask: "You are asked first about", tell: "You are told about" },
};

/** "Only ...": it always holds, but for its exceptions. */
const isAlways = (rule: BuiltRule) => rule.any.length === 1 && rule.any[0].length === 0;

/** How long it may be: "en måned", "6 uger", "10 dage". */
function spanWords(days: number, lang: Lang): string {
  const da = lang === "da";
  if (days === 365) return da ? "et år" : "a year";
  if (days % 30 === 0) {
    const n = days / 30;
    return n === 1 ? (da ? "en måned" : "a month") : `${n} ${da ? "måneder" : "months"}`;
  }
  if (days % 7 === 0) {
    const n = days / 7;
    return n === 1 ? (da ? "en uge" : "a week") : `${n} ${da ? "uger" : "weeks"}`;
  }
  return `${days} ${da ? "dage" : "days"}`;
}

/** What a rule fills in (#299), a part at a time: "2 timer", "kl. 19:00". */
function setWords(part: SetPart, lang: Lang): string {
  switch (part.fact) {
    case "unmet":
      return spanWords(part.days, lang);
    case "weekday":
      return weekdays(part.days, lang);
    case "starts":
      return `${lang === "da" ? "kl." : "at"} ${String(part.hour).padStart(2, "0")}:00`;
    case "lasts":
      return lengthWords(part.minutes, lang);
    case "where":
      return part.place;
  }
}

/** Which plans it fills in: the group, or the word in the plan's name. */
const planWords = (test: Test, names: Names, lang: Lang): string =>
  test.fact === "event"
    ? list(
        test.words.map((w) => `"${w}"`),
        lang,
        true,
      )
    : testWords(test, names, lang);

/** "Når du planlægger med Fodbold: 2 timer, Banen". */
function saySetup(rule: BuiltRule, names: Names, lang: Lang): string {
  const da = lang === "da";
  const which = rule.any
    .map((all) => all.map((t) => planWords(t, names, lang)).join(" "))
    .join(da ? " eller " : " or ");
  const what = (rule.set ?? []).map((p) => setWords(p, lang)).join(", ");
  return `${da ? "Når du planlægger" : "When you plan"} ${which}: ${what}`;
}

/** "Når der er gået en måned uden en aftale med Fodbold, finder vi en dag: på lørdage". */
function sayNudge(rule: BuiltRule, names: Names, lang: Lang): string {
  const da = lang === "da";
  const which = rule.any
    .map((all) => all.map((t) => planWords(t, names, lang)).join(" "))
    .join(da ? " eller " : " or ");
  const part = (rule.set ?? []).find((p) => p.fact === "unmet");
  const span = part ? setWords(part, lang) : "";
  const rest = (rule.set ?? []).filter((p) => p !== part).map((p) => setWords(p, lang));
  const like = rest.length > 0 ? `: ${rest.join(", ")}` : "";
  return da
    ? `Når der er gået ${span} uden en aftale ${which}, finder vi en dag${like}`
    : `After ${span} without plans ${which}, we find you a day${like}`;
}

/** The whole rule in one sentence, without a full stop. */
export function sayRule(rule: BuiltRule, names: Names, lang: Lang): string {
  if (rule.effect === "set") return saySetup(rule, names, lang);
  if (rule.effect === "nudge") return sayNudge(rule, names, lang);
  const da = lang === "da";
  const outer = rule.any.length === 1 ? rule.any[0].find((t) => t.fact === "weekday") : undefined;
  const either = (lists: All[], day?: Test) =>
    lists.map((all) => allWords(all, names, lang, day)).join(da ? ", eller " : ", or ");
  if (isAlways(rule)) {
    if (rule.effect === "ask" || rule.effect === "tell") {
      const all = da ? "alle datoer undtagen" : "every date except";
      return `${ABOUT[lang][rule.effect]} ${all} ${either(rule.except)}`;
    }
    const only = { never: da ? "Kun" : "Only", rather: da ? "Helst kun" : "Preferably only" };
    // "I like every day but Mondays" says no more than that.
    const start =
      rule.effect === "never" || rule.effect === "rather"
        ? only[rule.effect]
        : da
          ? "Helst ikke"
          : "Preferably not";
    return `${start} ${either(rule.except)}`;
  }
  const start = {
    never: da ? "Aldrig" : "Never",
    rather: da ? "Helst ikke" : "Rather not",
    prefer: da ? "Helst" : "Preferably",
    ask: `${ABOUT[lang].ask} ${da ? "datoer" : "dates"}`,
    tell: `${ABOUT[lang].tell} ${da ? "datoer" : "dates"}`,
    can: da ? "Du kan godt mødes" : "You can meet",
    yes: da ? "Dit ja er klar til datoer" : "Your yes is ready for dates",
  }[rule.effect];
  // A named thing says itself what gives way; without one it is the whole calendar.
  const whatever = (all: All) =>
    rule.effect === "can" && !all.some((t) => t.fact === "named" && t.when === "during" && !t.not);
  const despite = rule.any.some(whatever)
    ? da
      ? ", selvom din kalender er optaget"
      : ", even when your calendar is busy"
    : "";
  const except =
    rule.except.length > 0 ? `, ${da ? "undtagen" : "except"} ${either(rule.except, outer)}` : "";
  const when = either(rule.any);
  // Only who suggests it: "Dit ja er klar, når Ida foreslår det".
  if (rule.effect === "yes" && /^(når|when) /.test(when)) {
    return `${da ? "Dit ja er klar," : "Your yes is ready"} ${when}${except}`;
  }
  return `${start} ${when}${despite}${except}`;
}

/** When a rule holds, without what it does: "dagen før en eksamen", for a note on a date (#296). */
export function sayWhen(rule: BuiltRule, names: Names, lang: Lang): string {
  const da = lang === "da";
  const either = (lists: All[]) =>
    lists.map((all) => allWords(all, names, lang)).join(da ? ", eller " : ", or ");
  const when = isAlways(rule) ? (da ? "alle datoer" : "every date") : either(rule.any);
  if (rule.except.length === 0) return when;
  return `${when}${isAlways(rule) ? "" : ","} ${da ? "undtagen" : "except"} ${either(rule.except)}`;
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
  /** Where it stands in the rule: rule[in][all][test], and for "set" rule.set[test]. */
  in: "any" | "except" | "set";
  all: number;
  test: number;
}

/**
 * Days in a row from `from`, a figure for each: 0 for none of it, 1 for some
 * of the day, 2 for all its waking hours. Ends with the last day marked.
 */
export interface Marks {
  from: string;
  days: string;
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
  /** Every day it is felt on, for the calendar the app shows it in (#304). */
  marks: Marks;
  /** A never rule that leaves next to nothing, whoever the plan is with. */
  leavesNothing: boolean;
  /**
   * What its days hang on that isn't known until a date is looked for (who is
   * coming, #293, what is planned, #295, or what they answer, #296), only days before (the weather, #297), or at all
   * (a state without days, weather without a town, how far away it is without a way to get there, #305). `next` is then the days it may hold on, but for
   * a winter holiday whose week isn't picked (#298): the days that are certain without it.
   */
  depends:
    | "people"
    | "days"
    | "calendar"
    | "event"
    | "answer"
    | "town"
    | "travelBy"
    | "winterWeek"
    | "weather"
    | null;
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
  // About no days at all (#299): only which plans, and what they get.
  if (rule.set) {
    return {
      rule,
      say: sayRule(rule, names, lang),
      tests: [
        ...rule.any.flatMap((all, a) =>
          all.map((t, i): SaidTest => ({
            text: planWords(t, names, lang),
            in: "any",
            all: a,
            test: i,
          })),
        ),
        ...(rule.set ?? []).map((p, i): SaidTest => ({
          text: setWords(p, lang),
          in: "set",
          all: 0,
          test: i,
        })),
      ],
      next: [],
      only: false,
      marks: { from: days.all[0]?.iso ?? "", days: "" },
      leavesNothing: false,
      depends: null,
    };
  }
  const truths = contexts.map((c) => holds(rule, days.range, (t) => days.truth(t, c)));
  const held = truths.map((t) => t.yes);
  const dayless = statesAsked(rule).some((id) => !contexts[0]?.states?.get(id)?.length);
  const winterless = !names.winterWeek && asksWinterWeek(rule, contexts[0]?.states);
  const depends =
    (asksWeather(rule) || asksTravel(rule)) && !names.town
      ? "town"
      : asksWay(rule) && !names.travelBy
        ? "travelBy"
        : winterless
          ? "winterWeek"
          : dependsOnPeople(rule)
            ? "people"
            : (dependsOnOwn(rule) && !contexts[0]?.own) || waitsForPhone(rule, contexts[0]?.named)
              ? "calendar"
              : dayless
                ? "days"
                : asksEvent(rule) && !contexts[0]?.event
                  ? "event"
                  : questionsOf([rule]).length > 0
                    ? "answer"
                    : asksWeather(rule)
                      ? "weather"
                      : null;
  const only = isAlways(rule);
  const sure = depends === "winterWeek" ? "yes" : "may";
  const about = only
    ? contexts.map((c) => {
        const left = { any: rule.except, except: [] };
        return holds(left, days.range, (t) => days.truth(t, c))[sure];
      })
    : truths.map((t) => t[sure]);
  const next = nextDays(union(...about), now, days);
  // For an "only" rule the days nobody can get, whoever the plan is with: with one group
  // it may leave a day the others can't have.
  const felt = only ? held.reduce((all, one) => overlap(all, one), [days.range]) : union(...about);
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
  return {
    rule,
    say: sayRule(rule, names, lang),
    tests,
    next,
    only,
    marks: marksOf(felt, now, days),
    leavesNothing,
    depends,
  };
}

function marksOf(moments: Moments, now: number, days: Days): Marks {
  const left = days.all.filter((d) => d.end > now);
  const length = (all: Moments) => all.reduce((sum, [s, e]) => sum + e - s, 0);
  const somewhere = overlap(moments, [[now, days.range[1]]]);
  let at = 0;
  const marks = left.map((day) => {
    while (at < somewhere.length && somewhere[at][1] <= day.start) at++;
    const here: Moments = [];
    for (let i = at; i < somewhere.length && somewhere[i][0] < day.end; i++)
      here.push(somewhere[i]);
    if (here.length === 0) return "0";
    const waking: Moments = [[Math.max(now, day.start + WAKING_FROM), day.start + WAKING_TO]];
    const awake = waking[0][1] - waking[0][0];
    return awake > 0 && length(overlap(here, waking)) >= awake ? "2" : "1";
  });
  return { from: left[0]?.iso ?? "", days: marks.join("").replace(/0+$/, "") };
}

/** The first days any of it falls on, from now. */
function nextDays(moments: Moments, now: number, days: Days): string[] {
  const somewhere = overlap(moments, [[now, days.range[1]]]);
  const next: string[] = [];
  let at = 0;
  for (const day of days.all) {
    while (at < somewhere.length && somewhere[at][1] <= day.start) at++;
    if (at >= somewhere.length || next.length === SHOWN) break;
    if (somewhere[at][0] < day.end) next.push(day.iso);
  }
  return next;
}

/** A state (#293) and everything a screen shows of it. */
export interface SaidState {
  state: RuleState;
  /** Its days in words: "i lige uger". Empty while it has none. */
  say: string;
  /** Each of its tests in words; `in` is always "any". */
  tests: SaidTest[];
  /** The next days it is, at most three. */
  next: string[];
  /** Whether any of the rules given asks about it. */
  used: boolean;
}

export function saidState(
  state: RuleState,
  rules: readonly BuiltRule[],
  now: number,
  lang: Lang,
  days = daysAhead(now),
  winterWeek?: WinterWeek | null,
): SaidState {
  const none: Names = { groups: new Map(), people: new Map(), states: new Map() };
  const nobody: Context = {
    groupId: null,
    memberIds: [],
    now,
    states: statesById([state]),
    winterWeek,
  };
  const held = days.truth({ fact: "state", state: state.id }, nobody).yes;
  return {
    state,
    say: state.when
      .map((all) => allWords(all, none, lang))
      .join(lang === "da" ? ", eller " : ", or "),
    tests: state.when.flatMap((all, a) =>
      all.map((t, i) => ({ text: testWords(t, none, lang), in: "any" as const, all: a, test: i })),
    ),
    next: nextDays(held, now, days),
    used: rules.some((r) => statesAsked(r).includes(state.id)),
  };
}
