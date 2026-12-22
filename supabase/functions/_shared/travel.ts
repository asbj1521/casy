/**
 * How long it takes to get to a plan (#305, docs/rules-plan.md step 7): "over
 * 40 minutes away only at weekends". From the middle of the person's own town,
 * the way they get around, to the place of the plan.
 *
 * A place as people write it can be more than one ("Tivoli"), so what is known
 * is the shortest and the longest it can be: a test is true only when it is so
 * for both, and false only when it is so for neither. Anything between is not
 * known, and takes no date away.
 *
 * Where the minutes come from is travelTimes.ts; this file knows only numbers.
 */
import type { BuiltRule } from "./builtRules.ts";
import { townOf } from "./towns.ts";

export const TRAVEL_BY = ["car", "transit", "bike"] as const;
export type TravelBy = (typeof TRAVEL_BY)[number];

/** A day, as long as a journey is ever said to be. */
export const MAX_TRAVEL = 24 * 60;

/** Whole minutes one way, both included. `by` only when the rule says how; otherwise the way they picked. */
export type TravelTest = { fact: "travel"; min: number; max: number; by?: TravelBy };

/** Where someone sets out from, a town from towns.ts, and how; null until they have picked. */
export interface Home {
  town: string | null;
  by: TravelBy | null;
}

/** The shortest and the longest it can be, in minutes. */
export interface Minutes {
  min: number;
  max: number;
}

export const travelByOf = (value: unknown): TravelBy | null =>
  TRAVEL_BY.find((by) => by === value) ?? null;

/** Where someone sets out from, as their row of personal_rules has it. */
export const homeOf = (row: { town?: unknown; travel_by?: unknown } | null | undefined): Home => ({
  town: townOf(row?.town)?.id ?? null,
  by: travelByOf(row?.travel_by),
});

/** Whose way it is, in `EventInfo.travel`. */
export const wayKey = (town: string, by: TravelBy): string => `${town}:${by}`;

const whole = (v: unknown): v is number =>
  Number.isInteger(v) && (v as number) >= 0 && (v as number) <= MAX_TRAVEL;

/** The test as stored, or null when anything about it is wrong or it says nothing. */
export function cleanTravelTest(t: Record<string, unknown>): TravelTest | null {
  const { min, max } = t;
  if (!whole(min) || !whole(max) || min > max) return null;
  if (min === 0 && max === MAX_TRAVEL) return null;
  const by = travelByOf(t.by);
  if (t.by !== undefined && !by) return null;
  return { fact: "travel", min, max, ...(by ? { by } : {}) };
}

/** What a test says of a journey: yes, no, or null for "don't know". */
export function travelSays(
  test: TravelTest,
  home: Home | undefined,
  travel: ReadonlyMap<string, Minutes> | undefined,
): boolean | null {
  const by = test.by ?? home?.by;
  const way = home?.town && by ? travel?.get(wayKey(home.town, by)) : undefined;
  if (!way) return null;
  if (way.min >= test.min && way.max <= test.max) return true;
  return way.max < test.min || way.min > test.max ? false : null;
}

type Parts = Pick<BuiltRule, "any" | "except">;
const testsIn = (rule: Parts) =>
  [...rule.any, ...rule.except].flat().filter((t) => t.fact === "travel");

/** Whether a rule asks how far away a plan is, so it needs a town to set out from. */
export const asksTravel = (rule: Parts): boolean => testsIn(rule).length > 0;

/** Whether it needs to know how they get around, as it doesn't say so itself. */
export const asksWay = (rule: Parts): boolean => testsIn(rule).some((t) => !t.by);

/** Every way these people's rules ask about, each once. */
export function waysAsked(
  owners: readonly { rules: readonly Parts[]; home?: Home }[],
): { town: string; by: TravelBy }[] {
  const ways = owners.flatMap(({ rules, home }) =>
    rules.flatMap(testsIn).flatMap((t) => {
      const by = t.by ?? home?.by;
      return home?.town && by ? [{ town: home.town, by }] : [];
    }),
  );
  return [...new Map(ways.map((w) => [wayKey(w.town, w.by), w])).values()];
}
