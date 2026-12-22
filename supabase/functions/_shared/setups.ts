/**
 * What a rule fills in when a plan is begun (#299): "football is always two
 * hours at the pitch". Its tests say which plans, a group or a word in the
 * plan's name, and these parts say what the plan then holds. Only the
 * person's own Planlæg reads it, on their phone: it takes no time away, asks
 * the AI nothing, and nobody else sees there was a rule.
 *
 * The parts are Planlæg's own settings with its own steps: half hours, a
 * start on the hour.
 *
 * A `nudge` rule ("if we haven't met for a month, find a Saturday") holds the
 * same parts, and first of all how long it may be: nudges.ts finds the day.
 */
import { cleanText } from "./text.ts";

export type SetPart =
  /** Days without a plan with the group before we find one; on a `nudge` rule, always. */
  | { fact: "unmet"; days: number }
  | { fact: "lasts"; minutes: number }
  /** The hour it starts, 0 to 23. */
  | { fact: "starts"; hour: number }
  | { fact: "where"; place: string }
  /** 1 is Monday, as in a rule's own test. */
  | { fact: "weekday"; days: number[] };

export const SET_FACTS = ["unmet", "weekday", "starts", "lasts", "where"] as const;
export const MAX_SET_MINUTES = 720;
export const MAX_SET_PLACE = 60;
export const MIN_UNMET = 7;
export const MAX_UNMET = 365;

const whole = (v: unknown, min: number, max: number): v is number =>
  Number.isInteger(v) && (v as number) >= min && (v as number) <= max;

function cleanPart(value: unknown): SetPart | null {
  if (typeof value !== "object" || value === null) return null;
  const p = value as Record<string, unknown>;
  switch (p.fact) {
    case "unmet":
      return whole(p.days, MIN_UNMET, MAX_UNMET) ? { fact: "unmet", days: p.days } : null;
    case "lasts":
      return whole(p.minutes, 30, MAX_SET_MINUTES) && p.minutes % 30 === 0
        ? { fact: "lasts", minutes: p.minutes }
        : null;
    case "starts":
      return whole(p.hour, 0, 23) ? { fact: "starts", hour: p.hour } : null;
    case "where": {
      const place = cleanText(p.place, MAX_SET_PLACE);
      return place ? { fact: "where", place } : null;
    }
    case "weekday": {
      if (!Array.isArray(p.days) || !p.days.every((d) => whole(d, 1, 7))) return null;
      const days = [...new Set(p.days as number[])].sort((a, b) => a - b);
      return days.length > 0 && days.length < 7 ? { fact: "weekday", days } : null;
    }
    default:
      return null;
  }
}

/** What is filled in, one of each kind at most, always in the same order; null when any of it is wrong. */
export function cleanSet(value: unknown): SetPart[] | null {
  if (!Array.isArray(value) || value.length === 0 || value.length > SET_FACTS.length) return null;
  const parts = value.map(cleanPart);
  if (parts.some((p) => p === null)) return null;
  const sorted = SET_FACTS.flatMap((fact) => parts.filter((p) => p!.fact === fact) as SetPart[]);
  return new Set(sorted.map((p) => p.fact)).size === sorted.length ? sorted : null;
}
