import { assertEquals } from "jsr:@std/assert@1";

import { daylight, holidayOn, publicHolidays } from "./danishDays.ts";

/** The same cases run in src/lib/danishHolidays.test.ts. */
const cases = JSON.parse(
  await Deno.readTextFile(new URL("../../testdata/danishDays.json", import.meta.url)),
) as { publicHolidays: Record<string, string[]>; sunsets: Record<string, string> };

Deno.test("the public holidays are the website's", () => {
  for (const [year, dates] of Object.entries(cases.publicHolidays)) {
    assertEquals([...publicHolidays(Number(year)).keys()].sort(), dates);
  }
  assertEquals(holidayOn("2027-05-06"), "ascension");
  assertEquals(holidayOn("2027-05-07"), undefined);
});

Deno.test("sunset is the website's, and the sun rises before it", () => {
  for (const [date, at] of Object.entries(cases.sunsets)) {
    const [y, m, d] = date.split("-").map(Number);
    const { sunrise, sunset } = daylight(y, m, d);
    assertEquals(new Date(sunset).toISOString().slice(0, 16) + "Z", at);
    assertEquals(sunrise < sunset, true);
  }
});
