/**
 * Danish public holidays and daylight, worked out rather than fetched: the
 * server's half of src/lib/danishHolidays.ts and dateComfort.ts (sunset),
 * which Edge Functions can't import. Both sides run the same cases
 * (supabase/testdata/danishDays.json), so they can't drift apart.
 */

const DAY_MS = 86_400_000;
/** Copenhagen. */
const LATITUDE = 55.68;
const LONGITUDE = 12.57;

/** The holidays that can be named in a rule, each with all its public days. */
export const HOLIDAYS = ["newYear", "easter", "ascension", "whitsun", "christmas"] as const;
export type HolidayName = (typeof HOLIDAYS)[number];

const iso = (ms: number) => new Date(ms).toISOString().slice(0, 10);

/** Easter Sunday (Gregorian, Meeus/Jones/Butcher), as UTC midnight. */
export function easterSunday(year: number): number {
  const a = year % 19;
  const b = Math.floor(year / 100);
  const c = year % 100;
  const d = Math.floor(b / 4);
  const e = b % 4;
  const f = Math.floor((b + 8) / 25);
  const g = Math.floor((b - f + 1) / 3);
  const h = (19 * a + b - d - g + 15) % 30;
  const i = Math.floor(c / 4);
  const k = c % 4;
  const l = (32 + 2 * e + 2 * i - h - k) % 7;
  const m = Math.floor((a + 11 * h + 22 * l) / 451);
  const month = Math.floor((h + l - 7 * m + 114) / 31);
  return Date.UTC(year, month - 1, ((h + l - 7 * m + 114) % 31) + 1);
}

const years = new Map<number, Map<string, HolidayName>>();

/** A year's public holidays (official helligdage, from 2024 on) by date ("2027-05-06"). */
export function publicHolidays(year: number): Map<string, HolidayName> {
  const known = years.get(year);
  if (known) return known;
  const easter = easterSunday(year);
  const days = new Map<string, HolidayName>([[`${year}-01-01`, "newYear"]]);
  for (const [after, name] of [
    [-3, "easter"],
    [-2, "easter"],
    [0, "easter"],
    [1, "easter"],
    [39, "ascension"],
    [49, "whitsun"],
    [50, "whitsun"],
  ] as const) {
    days.set(iso(easter + after * DAY_MS), name);
  }
  days.set(`${year}-12-25`, "christmas");
  days.set(`${year}-12-26`, "christmas");
  years.set(year, days);
  return days;
}

/** The holiday on a date, or undefined. */
export function holidayOn(date: string): HolidayName | undefined {
  return publicHolidays(Number(date.slice(0, 4))).get(date);
}

/** Sunrise and sunset in Copenhagen on a calendar date (NOAA's approximation), as instants. */
export function daylight(y: number, m: number, d: number): { sunrise: number; sunset: number } {
  const midnight = Date.UTC(y, m - 1, d);
  const dayOfYear = (midnight - Date.UTC(y, 0, 1)) / DAY_MS + 1;
  const g = ((2 * Math.PI) / 365) * (dayOfYear - 1 + 0.5);
  const eqTime =
    229.18 *
    (0.000075 +
      0.001868 * Math.cos(g) -
      0.032077 * Math.sin(g) -
      0.014615 * Math.cos(2 * g) -
      0.040849 * Math.sin(2 * g));
  const decl =
    0.006918 -
    0.399912 * Math.cos(g) +
    0.070257 * Math.sin(g) -
    0.006758 * Math.cos(2 * g) +
    0.000907 * Math.sin(2 * g) -
    0.002697 * Math.cos(3 * g) +
    0.00148 * Math.sin(3 * g);
  const lat = (LATITUDE * Math.PI) / 180;
  const cosHa =
    Math.cos((90.833 * Math.PI) / 180) / (Math.cos(lat) * Math.cos(decl)) -
    Math.tan(lat) * Math.tan(decl);
  const ha = (Math.acos(Math.min(1, Math.max(-1, cosHa))) * 180) / Math.PI;
  const at = (angle: number) => midnight + (720 - 4 * (LONGITUDE + angle) - eqTime) * 60_000;
  return { sunrise: at(ha), sunset: at(-ha) };
}
