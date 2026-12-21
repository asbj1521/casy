/**
 * The weather in a person's own rules (#297, docs/rules-plan.md step 6): "not
 * in the rain", "only if it's sunny", "swimming only over 20 degrees".
 *
 * A forecast is read by the part of the day (morning, afternoon, evening,
 * night), as people speak of it: one cloud between four and five doesn't make
 * an afternoon grey. A part the forecast doesn't cover whole is not known, and
 * neither is anything past its nine days or so; that takes no date away. It is
 * looked at again every day as a date comes closer (events/ruleNotes.ts).
 *
 * Where the forecast comes from is forecasts.ts; this file knows only hours.
 */
import type { BuiltRule } from "./builtRules.ts";
import { addDays, at, localAt } from "./personalRules.ts";

export const SKIES = ["sunny", "cloudy", "rain", "snow", "thunder"] as const;
export type Sky = (typeof SKIES)[number];

export type WeatherTest =
  /** One of these, in the part of the day the plan is in. */
  | { fact: "sky"; is: Sky[] }
  /** Whole degrees, both included. */
  | { fact: "temperature"; min: number; max: number }
  /** Metres a second, both included. */
  | { fact: "wind"; min: number; max: number };

export const COLDEST = -50;
export const HOTTEST = 50;
export const MAX_WIND = 60;

/** One stretch of a forecast, an hour or six. */
export interface Hour {
  start: number;
  end: number;
  temperature: number;
  wind: number;
  /** Percent of the sky. */
  cloud: number;
  /** Rain and snow over the stretch, in millimetres. */
  wet: number;
  falls: "rain" | "snow" | "sleet" | null;
  thunder: boolean;
}

/** One part of a day, as rules see it. */
export interface Part {
  start: number;
  end: number;
  sky: Sky[];
  temperature: number;
  wind: number;
}

const whole = (v: unknown, min: number, max: number): v is number =>
  Number.isInteger(v) && (v as number) >= min && (v as number) <= max;

export const isWeatherTest = <T extends { fact: string }>(test: T): test is T & WeatherTest =>
  test.fact === "sky" || test.fact === "temperature" || test.fact === "wind";

/** Whether a rule asks about the weather, so it needs a town and a forecast to say anything. */
export const asksWeather = (rule: Pick<BuiltRule, "any" | "except">): boolean =>
  [...rule.any, ...rule.except].flat().some(isWeatherTest);

/** The test as stored, or null when anything about it is wrong or it says nothing. */
export function cleanWeatherTest(t: Record<string, unknown>): WeatherTest | null {
  if (t.fact === "sky") {
    if (!Array.isArray(t.is) || !t.is.every((s) => SKIES.includes(s))) return null;
    const is = SKIES.filter((s) => (t.is as Sky[]).includes(s));
    return is.length > 0 && is.length < SKIES.length ? { fact: "sky", is } : null;
  }
  const fact = t.fact === "wind" ? "wind" : "temperature";
  const [least, most] = fact === "wind" ? [0, MAX_WIND] : [COLDEST, HOTTEST];
  const { min, max } = t;
  if (!whole(min, least, most) || !whole(max, least, most) || min > max) return null;
  return min === least && max === most ? null : { fact, min, max };
}

/** Less rain than this over a part of the day is no rain to speak of. */
const WET_MM = 0.5;

/** When each part of a day begins; the last runs to 05:00. */
const PARTS = [5, 11, 17, 23] as const;

/** A forecast by the parts of the days it covers; what is over already is not in it. */
export function partsOf(hours: readonly Hour[], zone: string, now: number): Part[] {
  if (hours.length === 0) return [];
  const last = hours[hours.length - 1].end;
  const out: Part[] = [];
  // From the day before: its night runs on to 05:00.
  let day = addDays(localAt(hours[0].start, zone).day, -1);
  while (at(zone, day, PARTS[0]) < last) {
    const next = addDays(day, 1);
    const edges = [...PARTS.map((h) => at(zone, day, h)), at(zone, next, PARTS[0])];
    for (let i = 0; i < PARTS.length; i++) {
      const part = summed(hours, edges[i], edges[i + 1], now);
      if (part) out.push(part);
    }
    day = next;
  }
  return out;
}

function summed(hours: readonly Hour[], start: number, end: number, now: number): Part | null {
  const from = Math.max(start, Math.min(now, end));
  let known = 0;
  let [temperature, wind, cloud, rain, snow] = [0, 0, 0, 0, 0];
  let thunder = false;
  for (const h of hours) {
    const share = Math.min(h.end, end) - Math.max(h.start, from);
    if (share <= 0) continue;
    known += share;
    temperature += h.temperature * share;
    wind += h.wind * share;
    cloud += h.cloud * share;
    // What falls in six hours falls evenly, as far as anyone can say.
    const wet = (h.wet * share) / (h.end - h.start);
    if (h.falls === "snow" || h.falls === "sleet") snow += wet;
    if (h.falls === "rain" || h.falls === "sleet") rain += wet;
    thunder ||= h.thunder;
  }
  // All of what is left of it, or it isn't known; the forecast begins on a whole hour.
  if (from >= end || known < end - from - 3_600_000 || known === 0) return null;
  const sky: Sky[] = [];
  const wet = Math.max(rain, snow) >= WET_MM;
  if (!wet && !thunder && cloud / known < 50) sky.push("sunny");
  if (cloud / known >= 75) sky.push("cloudy");
  if (rain >= WET_MM) sky.push("rain");
  if (snow >= WET_MM) sky.push("snow");
  if (thunder) sky.push("thunder");
  return {
    start,
    end,
    sky,
    temperature: Math.round(temperature / known),
    wind: Math.round(wind / known),
  };
}

/** Whether a test is so in a part of a day. */
export const fits = (test: WeatherTest, part: Part): boolean =>
  test.fact === "sky"
    ? test.is.some((s) => part.sky.includes(s))
    : part[test.fact] >= test.min && part[test.fact] <= test.max;

/** The opposite, said without `not` where it can be: "not over 20 degrees" is up to 19. */
export function turnedWeather(test: WeatherTest): WeatherTest | null {
  if (test.fact === "sky") return null;
  const [least, most] = test.fact === "wind" ? [0, MAX_WIND] : [COLDEST, HOTTEST];
  if (test.min === least) return { ...test, min: test.max + 1, max: most };
  if (test.max === most) return { ...test, min: least, max: test.min - 1 };
  return null;
}
