import { assertEquals } from "jsr:@std/assert@1";
import {
  daytimeOf,
  duplicates,
  isOneWholeDay,
  levelOf,
  overrides,
  priorityFor,
} from "./eventPriority.ts";

Deno.test("priority applies to a single exact span, never a neighbour or duplicate", () => {
  const a = { source_id: "x", start_at: "2026-12-14T08:00:00Z", end_at: "2026-12-14T09:00:00Z" };
  const b = { ...a, end_at: "2026-12-14T10:00:00Z" };
  const choices = overrides([{ ...a, priority: "free" }]);
  const unique = duplicates([a, b]);
  assertEquals(priorityFor("x", "2026-12-14T09:00:00+01:00", a.end_at, choices, unique), "free");
  assertEquals(priorityFor("x", b.start_at, b.end_at, choices, unique), undefined);
  assertEquals(priorityFor("x", a.start_at, a.end_at, choices, duplicates([a, a])), undefined);
});

Deno.test(
  "their own choice first, then the guess, and only in a calendar left at normal (#310)",
  () => {
    assertEquals(levelOf("free", "normal", "normal"), "free");
    assertEquals(levelOf("normal", "free", "normal"), "normal");
    for (const guess of ["free", "day", "maybe", "normal"]) {
      assertEquals(levelOf(undefined, guess, "normal"), guess);
      // Never opened by a guess, and nothing is known to be less than free.
      assertEquals(levelOf(undefined, guess, "never"), "never");
      assertEquals(levelOf(undefined, guess, "free"), "free");
    }
    assertEquals(levelOf(undefined, "day", "skip"), "skip");
    assertEquals(levelOf(undefined, "free", "skip"), "free");
    assertEquals(levelOf(undefined, null, "normal"), "normal");
  },
);

Deno.test("the working hours of each day are Danish ones, across the clocks changing", () => {
  // Friday to Monday, with summer time ending on the Sunday.
  assertEquals(daytimeOf("2026-10-22T22:00:00Z", "2026-10-26T23:00:00Z"), [
    { start: "2026-10-23T06:00:00.000Z", end: "2026-10-23T15:00:00.000Z" },
    { start: "2026-10-24T06:00:00.000Z", end: "2026-10-24T15:00:00.000Z" },
    { start: "2026-10-25T07:00:00.000Z", end: "2026-10-25T16:00:00.000Z" },
    { start: "2026-10-26T07:00:00.000Z", end: "2026-10-26T16:00:00.000Z" },
  ]);
  // Never outside the event itself.
  assertEquals(daytimeOf("2026-12-01T10:00:00Z", "2026-12-01T12:00:00Z"), [
    { start: "2026-12-01T10:00:00.000Z", end: "2026-12-01T12:00:00.000Z" },
  ]);
  assertEquals(daytimeOf("2026-12-01T18:00:00Z", "2026-12-01T21:00:00Z"), []);
});

Deno.test("one whole day is from a Danish midnight to the next, however long that day is", () => {
  assertEquals(isOneWholeDay("2026-12-14T23:00:00Z", "2026-12-15T23:00:00Z"), true);
  // The clocks go back on 25 October and forward on 28 March: 25 hours, and 23.
  assertEquals(isOneWholeDay("2026-10-24T22:00:00Z", "2026-10-25T23:00:00Z"), true);
  assertEquals(isOneWholeDay("2027-03-27T23:00:00Z", "2027-03-28T22:00:00Z"), true);
  // Two days, 24 hours from noon, and nothing at all.
  assertEquals(isOneWholeDay("2026-12-14T23:00:00Z", "2026-12-16T23:00:00Z"), false);
  assertEquals(isOneWholeDay("2026-12-14T11:00:00Z", "2026-12-15T11:00:00Z"), false);
  assertEquals(isOneWholeDay("2026-12-14T23:00:00Z", "2026-12-14T23:00:00Z"), false);
});
