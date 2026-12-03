import { assertEquals } from "jsr:@std/assert@1";
import { cantMake, judgeWeek, seriesWeeks, weekLater } from "./series.ts";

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
  const weeks = seriesWeeks(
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
