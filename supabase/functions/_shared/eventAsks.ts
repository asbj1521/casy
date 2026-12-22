/**
 * What the plan itself is (#295, docs/rules-plan.md step 4): "dinner only at
 * weekends", "no alcohol the night before a match", "only if it's free",
 * "nothing over three hours on a weeknight".
 *
 * The length, whether it repeats and who suggests it are known from the plan.
 * How long it takes to get there hangs on who asks too (#305, travel.ts).
 * What kind of thing it is, where, and anything else its words tell, the AI
 * answers from its name, place and note: yes, no or can't tell (eventReads.ts).
 * Can't tell takes nothing away, and so does a plan nobody told us about: an
 * older app or the website searches without saying what is planned.
 */
import type { BuiltRule, Test } from "./builtRules.ts";
import { cleanText } from "./text.ts";
import { cleanTravelTest, type Home, type Minutes, travelSays, type TravelTest } from "./travel.ts";

/** What a plan can be, and what it can involve. */
export const EVENT_IS = [
  "dinner",
  "lunch",
  "coffee",
  "drinks",
  "party",
  "birthday",
  "sport",
  "game",
  "culture",
  "walk",
  "study",
  "trip",
  "alcohol",
  "lateNight",
  "exercise",
  "travel",
  "outdoors",
  "online",
  "overnight",
] as const;
export type EventIs = (typeof EVENT_IS)[number];

export type EventTest =
  /** One of these, or one of the things said in the person's own words. */
  | { fact: "event"; is: EventIs[]; words: string[] }
  /** Somewhere in or at one of these places. */
  | { fact: "place"; places: string[] }
  /** How long it is planned to last, in minutes; from `min` up to and with `max`. */
  | { fact: "length"; min: number; max: number }
  /** It is planned again and again, not once. */
  | { fact: "repeats" }
  /** One of these people suggests it. */
  | { fact: "by"; people: string[] }
  /** How long it takes them to get there (#305). */
  | TravelTest;

export const EVENT_FACTS = ["event", "place", "length", "repeats", "by", "travel"] as const;

/** Thirty days, the longest plan there is. */
export const MAX_LENGTH = 30 * 24 * 60;
const MAX_WORDS = 3;
export const MAX_ASK = 60;

/** The plan as far as it is known; what isn't is null. */
export interface EventInfo {
  /** Who suggests it. */
  by: string | null;
  minutes: number | null;
  repeats: boolean | null;
  /** What the AI made of it, by what was asked (`askKey`); null is "can't tell". */
  reads: ReadonlyMap<string, boolean | null>;
  /** How long it takes to get there (#305), by `wayKey`; one not in it, we don't know. */
  travel?: ReadonlyMap<string, Minutes>;
}

/** One thing asked of a plan. */
export type EventAsk = { is: EventIs } | { words: string } | { place: string };

export const askKey = (ask: EventAsk): string =>
  "is" in ask ? `is:${ask.is}` : "words" in ask ? `words:${ask.words}` : `place:${ask.place}`;

/** Words as kept: in small letters, each once. Null when one says nothing. */
function said(value: unknown): string[] | null {
  if (!Array.isArray(value) || value.length > MAX_WORDS) return null;
  const out = value.map((w) => cleanText(w, MAX_ASK)?.normalize("NFC").toLowerCase() ?? "");
  return out.every((w) => /[\p{L}\p{N}]/u.test(w)) ? [...new Set(out)].sort() : null;
}

/** The test as stored, or null when anything about it is wrong. `people` is already checked. */
export function cleanEventTest(
  t: Record<string, unknown>,
  people: (value: unknown) => string[] | null,
): EventTest | null {
  switch (t.fact) {
    case "event": {
      const asked = t.is;
      const words = said(t.words);
      if (!Array.isArray(asked) || !words) return null;
      if (!asked.every((k) => (EVENT_IS as readonly unknown[]).includes(k))) return null;
      const is = EVENT_IS.filter((k) => asked.includes(k));
      return is.length + words.length > 0 ? { fact: "event", is, words } : null;
    }
    case "place": {
      const places = said(t.places);
      return places && places.length > 0 ? { fact: "place", places } : null;
    }
    case "length": {
      const { min, max } = t as { min: unknown; max: unknown };
      const ok = (n: unknown): n is number => Number.isInteger(n) && (n as number) >= 0;
      if (!ok(min) || !ok(max) || max > MAX_LENGTH || min > max) return null;
      return min === 0 && max === MAX_LENGTH ? null : { fact: "length", min, max };
    }
    case "repeats":
      return { fact: "repeats" };
    case "by": {
      const who = people(t.people);
      return who ? { fact: "by", people: who } : null;
    }
    case "travel":
      return cleanTravelTest(t);
    default:
      return null;
  }
}

export const isEventTest = (t: Test): t is EventTest & { not?: true } =>
  (EVENT_FACTS as readonly string[]).includes(t.fact);

/** What a test says of a plan: yes, no, or null for "don't know". `home` is where the rule's owner sets out from. */
export function eventSays(
  test: EventTest,
  event: EventInfo | undefined,
  home?: Home,
): boolean | null {
  if (!event) return null;
  const some = (keys: EventAsk[]): boolean | null => {
    const answers = keys.map((k) => event.reads.get(askKey(k)) ?? null);
    return answers.includes(true) ? true : answers.includes(null) ? null : false;
  };
  switch (test.fact) {
    case "event":
      return some([...test.is.map((is) => ({ is })), ...test.words.map((words) => ({ words }))]);
    case "place":
      return some(test.places.map((place) => ({ place })));
    case "length":
      return event.minutes === null ? null : event.minutes >= test.min && event.minutes <= test.max;
    case "repeats":
      return event.repeats;
    case "by":
      return event.by === null ? null : test.people.includes(event.by);
    case "travel":
      return travelSays(test, home, event.travel);
  }
}

type Parts = Pick<BuiltRule, "any" | "except">;
const testsIn = (rule: Parts) => [...rule.any, ...rule.except].flat().filter(isEventTest);

/** Whether a rule asks anything about the plan itself. */
export const asksEvent = (rule: Parts): boolean => testsIn(rule).length > 0;

/** Whether it asks something only a plan that is being made can say; who makes it is always known. */
export const needsPlan = (rule: Parts): boolean => testsIn(rule).some((t) => t.fact !== "by");

/** What these rules ask the AI of a plan, each thing once. */
export function eventAsksOf(rules: readonly Parts[]): EventAsk[] {
  const asks = rules.flatMap(testsIn).flatMap((t): EventAsk[] => {
    if (t.fact === "event") {
      return [...t.is.map((is) => ({ is })), ...t.words.map((words) => ({ words }))];
    }
    return t.fact === "place" ? t.places.map((place) => ({ place })) : [];
  });
  return [...new Map(asks.map((a) => [askKey(a), a])).values()];
}
