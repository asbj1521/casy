/**
 * Danish school holidays in a rule (#298), worked out for any year rather than
 * fetched or kept: each municipality decides its own, but nearly all follow the
 * same pattern. The one that really differs is the winter holiday, in week 7 or
 * week 8, so that one the person picks (`personal_rules.winter_week`); until
 * then no rule takes a day in either week.
 *
 * Each holiday runs from the Saturday it starts with to the last day before
 * school. Christmas and summer can be a day or two off in some places. Checked
 * against Copenhagen's plans for 2026/27 and 2027/28 (schoolHolidays_test.ts).
 * What is already in the calendar, and the engine around it, is in builtRules.ts.
 */
import { easterSunday } from "./danishDays.ts";

const DAY_MS = 86_400_000;

export const SCHOOL_HOLIDAYS = ["autumn", "christmas", "winter", "easter", "summer"] as const;
export type SchoolHoliday = (typeof SCHOOL_HOLIDAYS)[number];

/** The weeks a winter holiday is in nearly everywhere, by municipality; a school may have another. */
export const WINTER_WEEKS = [7, 8] as const;
export type WinterWeek = number;
/** The weeks that can be picked. */
export const FIRST_WINTER_WEEK = 5;
export const LAST_WINTER_WEEK = 12;

/** In a school holiday, or so many days before or after one; no names is any of them. */
export interface SchoolTest {
  fact: "schoolHoliday";
  when: "on" | "before" | "after";
  /** Before or after: how many days; 0 for in it. */
  days: number;
  names: SchoolHoliday[];
}

export const MAX_SCHOOL_DAYS = 31;

/** The week as stored, or null when it isn't one of the two. */
export const winterWeekOf = (value: unknown): WinterWeek | null =>
  Number.isInteger(value) &&
  (value as number) >= FIRST_WINTER_WEEK &&
  (value as number) <= LAST_WINTER_WEEK
    ? (value as number)
    : null;

/** The test as stored, or null when it is no test. */
export function cleanSchoolTest(t: Record<string, unknown>): SchoolTest | null {
  const { when, names, days } = t;
  if (when !== "on" && when !== "before" && when !== "after") return null;
  if (!Array.isArray(names)) return null;
  const known = SCHOOL_HOLIDAYS.filter((n) => names.includes(n));
  // A name we don't know must not turn into "any of them".
  if (known.length !== new Set(names).size) return null;
  const n = when === "on" ? 0 : days;
  if (!Number.isInteger(n) || (n as number) > MAX_SCHOOL_DAYS) return null;
  if (when !== "on" && (n as number) < 1) return null;
  return {
    fact: "schoolHoliday",
    when,
    days: n as number,
    names: known.length === SCHOOL_HOLIDAYS.length ? [] : known,
  };
}

/** Whether a test hangs on which week the winter holiday is in. */
export const asksWinter = (test: { fact: string }): boolean => {
  if (test.fact !== "schoolHoliday") return false;
  const { names } = test as SchoolTest;
  return names.length === 0 || names.includes("winter");
};

type Span = [from: number, to: number];

const weekday = (ms: number) => new Date(ms).getUTCDay() || 7;

/** The Saturday on or before a day. */
const saturday = (ms: number) => ms - ((weekday(ms) + 1) % 7) * DAY_MS;

/** An ISO week, with the weekend it starts after: Saturday to Sunday. */
function week(year: number, n: number): Span {
  const fourth = Date.UTC(year, 0, 4);
  const monday = fourth - (weekday(fourth) - 1) * DAY_MS + (n - 1) * 7 * DAY_MS;
  return [monday - 2 * DAY_MS, monday + 6 * DAY_MS];
}

/** One school holiday that starts in a year: its first and last day, as UTC midnights. */
export function schoolHoliday(name: SchoolHoliday, year: number, winter: WinterWeek): Span {
  switch (name) {
    case "autumn":
      return week(year, 42);
    case "winter":
      return week(year, winter);
    case "easter": {
      const sunday = easterSunday(year);
      return [sunday - 8 * DAY_MS, sunday + DAY_MS];
    }
    case "summer": {
      const start = saturday(Date.UTC(year, 5, 30));
      return [start, start + 43 * DAY_MS];
    }
    case "christmas": {
      const newYear = Date.UTC(year + 1, 0, 1);
      const day = weekday(newYear);
      // School starts again the Monday after, or on the 3rd when New Year is early in the week.
      const end = day >= 3 && day <= 6 ? newYear + (7 - day) * DAY_MS : newYear + DAY_MS;
      return [saturday(Date.UTC(year, 11, 23)), end];
    }
  }
}

/** The stretches of days a test is about, near some years, with the winter holiday in these weeks. */
export function schoolSpans(
  test: SchoolTest,
  years: { from: number; to: number },
  winterWeeks: readonly WinterWeek[],
): { from: string; to: string }[] {
  const iso = (ms: number) => new Date(ms).toISOString().slice(0, 10);
  const names = test.names.length === 0 ? SCHOOL_HOLIDAYS : test.names;
  const out: { from: string; to: string }[] = [];
  // Christmas runs into the next year, and the days before one may be in the year before.
  for (let year = years.from - 1; year <= years.to + 1; year++) {
    for (const name of names) {
      for (const winter of name === "winter" ? winterWeeks : [7]) {
        const [start, end] = schoolHoliday(name, year, winter);
        const [from, to] = {
          on: [start, end],
          before: [start - test.days * DAY_MS, start - DAY_MS],
          after: [end + DAY_MS, end + test.days * DAY_MS],
        }[test.when];
        out.push({ from: iso(from), to: iso(to) });
      }
    }
  }
  return out;
}
