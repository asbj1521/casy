import { assertEquals } from "jsr:@std/assert@1";
import {
  cantMake,
  judgeWeek,
  recurrenceOf,
  repeatAt,
  rruleOf,
  ruleOf,
  seriesTimes,
  weekLater,
} from "./series.ts";

// The same cases as CasyCore's RepeatTests: 17:00Z on 20 Oct 2026 is 19:00 in
// Copenhagen (summer time); a week later, after the clocks go back, 18:00Z.
const ms = (iso: string) => Date.parse(iso);

Deno.test("a weekly time stays the same local time across summer time", () => {
  assertEquals(
    new Date(weekLater(ms("2026-10-20T17:00:00.000Z"), 1)).toISOString(),
    "2026-10-27T18:00:00.000Z",
  );
});

Deno.test("a series keeps its next four weeks not yet over", () => {
  const weeks = seriesTimes(
    ms("2026-10-20T17:00:00.000Z"),
    ms("2026-10-20T19:00:00.000Z"),
    ms("2026-11-03T18:00:00.000Z"),
  );
  assertEquals(
    weeks.map((w) => new Date(w.start).toISOString()),
    [
      "2026-11-03T18:00:00.000Z",
      "2026-11-10T18:00:00.000Z",
      "2026-11-17T18:00:00.000Z",
      "2026-11-24T18:00:00.000Z",
    ],
  );
});

Deno.test("a week is missed for anything not skipped, never for Casy's own copy", () => {
  const week = { start: ms("2026-11-10T18:00:00.000Z"), end: ms("2026-11-10T20:00:00.000Z") };
  const copy = { start: "2026-11-10T18:00:00.000Z", end: "2026-11-10T20:00:00.000Z" };
  assertEquals(cantMake([copy], week), false);
  assertEquals(
    cantMake([{ start: "2026-11-10T19:00:00.000Z", end: "2026-11-10T21:00:00.000Z" }], week),
    true,
  );
  assertEquals(
    cantMake(
      [{ start: "2026-11-10T19:00:00.000Z", end: "2026-11-10T21:00:00.000Z", priority: "skip" }],
      week,
    ),
    false,
  );
});

Deno.test("a week is told once, and called off only when asked to and too few can", () => {
  assertEquals(judgeWeek(["m"], 4, undefined, "meet", null), { cancelled: false, news: "clash" });
  assertEquals(judgeWeek(["m"], 4, undefined, "meet", { cancelled: false, told: true }), {
    cancelled: false,
    news: null,
  });
  assertEquals(judgeWeek(["m"], 4, undefined, "cancel", null), {
    cancelled: true,
    news: "cancelled",
  });
  assertEquals(judgeWeek(["m"], 4, 3, "cancel", null), { cancelled: false, news: "clash" });
  assertEquals(judgeWeek([], 4, 3, "cancel", { cancelled: true, told: true }), {
    cancelled: true,
    news: null,
  });
});

const iso = (t: number) => new Date(t).toISOString();
const times = (start: string, end: string, now: string, rule: unknown) =>
  seriesTimes(ms(start), ms(end), ms(now), undefined, ruleOf(rule)).map((t) => iso(t.start));

Deno.test("every other week skips a week", () => {
  assertEquals(
    iso(repeatAt(ms("2026-10-20T17:00:00.000Z"), 1, { every: "week", interval: 2 })),
    "2026-11-03T18:00:00.000Z",
  );
});

Deno.test("a monthly weekday is its place in the month, the fifth the last", () => {
  // Tuesday 20 Oct 2026 is the third Tuesday: 17 Nov, 15 Dec.
  const third = { every: "month" as const, monthBy: "weekday" as const };
  assertEquals(iso(repeatAt(ms("2026-10-20T17:00:00.000Z"), 1, third)), "2026-11-17T18:00:00.000Z");
  assertEquals(iso(repeatAt(ms("2026-10-20T17:00:00.000Z"), 2, third)), "2026-12-15T18:00:00.000Z");
  // Friday 30 Oct 2026 (winter time, 18:00) is the fifth Friday: the last of November is the 27th.
  assertEquals(iso(repeatAt(ms("2026-10-30T17:00:00.000Z"), 1, third)), "2026-11-27T17:00:00.000Z");
});

Deno.test("a monthly date skips a month without it", () => {
  assertEquals(
    times("2027-01-31T17:00:00.000Z", "2027-01-31T19:00:00.000Z", "2027-01-01T00:00:00.000Z", {
      every: "month",
      monthBy: "date",
    }),
    [
      "2027-01-31T17:00:00.000Z",
      "2027-03-31T16:00:00.000Z",
      "2027-05-31T16:00:00.000Z",
      "2027-07-31T16:00:00.000Z",
    ],
  );
});

Deno.test("a daily series on weekdays keeps four weeks ahead, weekends out", () => {
  const days = times(
    "2026-11-02T07:00:00.000Z",
    "2026-11-02T08:00:00.000Z",
    "2026-11-02T06:00:00.000Z",
    { every: "day", days: [1, 2, 3, 4, 5] },
  );
  assertEquals(days.length, 20);
  assertEquals(days.slice(0, 6), [
    "2026-11-02T07:00:00.000Z",
    "2026-11-03T07:00:00.000Z",
    "2026-11-04T07:00:00.000Z",
    "2026-11-05T07:00:00.000Z",
    "2026-11-06T07:00:00.000Z",
    "2026-11-09T07:00:00.000Z",
  ]);
});

Deno.test("a yearly series watches only its next time", () => {
  assertEquals(
    times("2026-12-24T17:00:00.000Z", "2026-12-24T22:00:00.000Z", "2027-01-05T00:00:00.000Z", {
      every: "year",
    }),
    ["2027-12-24T17:00:00.000Z"],
  );
});

Deno.test("calendars are told the rule as RRULE says it", () => {
  const start = ms("2026-10-30T17:00:00.000Z");
  assertEquals(
    rruleOf(recurrenceOf({ every: "week", interval: 2 }, start), "X"),
    "FREQ=WEEKLY;INTERVAL=2;UNTIL=X",
  );
  assertEquals(
    rruleOf(recurrenceOf({ every: "month" }, start), "X"),
    "FREQ=MONTHLY;BYDAY=-1FR;UNTIL=X",
  );
  assertEquals(
    rruleOf(recurrenceOf({ every: "month", monthBy: "date", interval: 3 }, start), "X"),
    "FREQ=MONTHLY;INTERVAL=3;BYMONTHDAY=30;UNTIL=X",
  );
  assertEquals(
    rruleOf(recurrenceOf(ruleOf({ every: "day", days: [5, 1] }), start), "X"),
    "FREQ=WEEKLY;BYDAY=MO,FR;UNTIL=X",
  );
  assertEquals(rruleOf(recurrenceOf({ every: "year" }, start), "X"), "FREQ=YEARLY;UNTIL=X");
});
