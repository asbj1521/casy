import { assertEquals } from "jsr:@std/assert@1";

import {
  cleanRules,
  MAX_RULES,
  type PersonalRule,
  ruleBlocks,
  storedRules,
} from "./personalRules.ts";

// A week in November 2026 (winter time, UTC+1): Monday 9th to Sunday 15th.
const from = new Date("2026-11-09T00:00:00+01:00");
const to = new Date("2026-11-16T00:00:00+01:00");

const blocks = (
  rules: PersonalRule[],
  own: { start: string; end: string; category?: string }[] = [],
  agreed: { start: string; end: string }[] = [],
) => ruleBlocks(rules, own, agreed, from, to).map((b) => [b.start, b.end, b.priority]);

Deno.test("not before a time blocks the mornings of the chosen days", () => {
  const rule: PersonalRule = {
    id: "a",
    strength: "never",
    kind: "notBefore",
    time: "10:00",
    days: [6, 7],
  };
  assertEquals(blocks([rule]), [
    ["2026-11-14T04:00:00.000Z", "2026-11-14T09:00:00.000Z", "never"],
    ["2026-11-15T04:00:00.000Z", "2026-11-15T09:00:00.000Z", "never"],
  ]);
});

Deno.test("rather not makes skippable blocks", () => {
  const rule: PersonalRule = { id: "a", strength: "rather", kind: "dayFree", days: [7] };
  // The Sunday before too: its night out reaches into Monday the 9th.
  assertEquals(blocks([rule]), [
    ["2026-11-08T04:00:00.000Z", "2026-11-09T04:00:00.000Z", "skip"],
    ["2026-11-15T04:00:00.000Z", "2026-11-16T04:00:00.000Z", "skip"],
  ]);
});

Deno.test("not after a time blocks from it into the small hours", () => {
  const rule: PersonalRule = {
    id: "a",
    strength: "never",
    kind: "notAfter",
    time: "22:00",
    days: [3],
  };
  assertEquals(blocks([rule]), [["2026-11-11T21:00:00.000Z", "2026-11-12T04:00:00.000Z", "never"]]);
});

Deno.test("not after a time past midnight is the night after the day, not its morning", () => {
  const rule = (time: string): PersonalRule => ({
    id: "a",
    strength: "never",
    kind: "notAfter",
    time,
    days: [5],
  });
  // Friday the 13th's night: Saturday 00:00 or 01:00 until 05:00.
  assertEquals(blocks([rule("00:00")]), [
    ["2026-11-13T23:00:00.000Z", "2026-11-14T04:00:00.000Z", "never"],
  ]);
  assertEquals(blocks([rule("01:00")]), [
    ["2026-11-14T00:00:00.000Z", "2026-11-14T04:00:00.000Z", "never"],
  ]);
});

Deno.test("a summer-time day keeps its local hours", () => {
  const rule: PersonalRule = {
    id: "a",
    strength: "never",
    kind: "notBefore",
    time: "08:00",
    days: [7],
  };
  // Sunday 25 October 2026: clocks go back at 03:00, so 08:00 is 07:00 UTC.
  const got = ruleBlocks(
    [rule],
    [],
    [],
    new Date("2026-10-25T00:00:00Z"),
    new Date("2026-10-26T00:00:00Z"),
  );
  assertEquals(
    got.map((b) => [b.start, b.end]),
    [["2026-10-25T04:00:00.000Z", "2026-10-25T07:00:00.000Z"]],
  );
});

Deno.test("a quiet period blocks its days, or only their evenings", () => {
  const whole: PersonalRule = {
    id: "a",
    strength: "never",
    kind: "quiet",
    from: "2026-11-12",
    to: "2026-11-13",
    evenings: false,
  };
  assertEquals(blocks([whole]), [
    ["2026-11-12T04:00:00.000Z", "2026-11-13T04:00:00.000Z", "never"],
    ["2026-11-13T04:00:00.000Z", "2026-11-14T04:00:00.000Z", "never"],
  ]);
  const evenings: PersonalRule = { ...whole, evenings: true };
  assertEquals(blocks([evenings]), [
    ["2026-11-12T16:00:00.000Z", "2026-11-13T04:00:00.000Z", "never"],
    ["2026-11-13T16:00:00.000Z", "2026-11-14T04:00:00.000Z", "never"],
  ]);
});

Deno.test("a buffer goes around other busy time, but not around whole days away", () => {
  const rule: PersonalRule = { id: "a", strength: "rather", kind: "buffer", minutes: 30 };
  const own = [
    { start: "2026-11-10T17:00:00Z", end: "2026-11-10T18:00:00Z" },
    { start: "2026-11-11T23:00:00Z", end: "2026-11-12T23:00:00Z" },
  ];
  assertEquals(blocks([rule], own), [
    ["2026-11-10T16:30:00.000Z", "2026-11-10T17:00:00.000Z", "skip"],
    ["2026-11-10T18:00:00.000Z", "2026-11-10T18:30:00.000Z", "skip"],
  ]);
});

Deno.test("an early start keeps the evening before short, once a day", () => {
  const rule: PersonalRule = { id: "a", strength: "never", kind: "earlyStart" };
  const own = [
    { start: "2026-11-10T07:00:00Z", end: "2026-11-10T15:00:00Z", category: "work" }, // 08:00 local
    { start: "2026-11-10T07:30:00Z", end: "2026-11-10T08:00:00Z", category: "work" }, // same morning
    { start: "2026-11-11T09:00:00Z", end: "2026-11-11T15:00:00Z", category: "school" }, // 10:00: not early
    { start: "2026-11-12T06:00:00Z", end: "2026-11-12T07:00:00Z" }, // early, but not work or school
  ];
  assertEquals(blocks([rule], own), [
    ["2026-11-09T21:00:00.000Z", "2026-11-10T07:00:00.000Z", "never"],
  ]);
});

Deno.test("a week holding the most plans is full", () => {
  const rule: PersonalRule = { id: "a", strength: "never", kind: "perWeek", max: 2 };
  const agreed = [
    { start: "2026-11-10T18:00:00Z", end: "2026-11-10T20:00:00Z" },
    { start: "2026-11-15T12:00:00Z", end: "2026-11-15T14:00:00Z" },
  ];
  assertEquals(blocks([rule], [], agreed), [
    ["2026-11-08T23:00:00.000Z", "2026-11-15T23:00:00.000Z", "never"],
  ]);
  assertEquals(blocks([{ ...rule, max: 3 }], [], agreed), []);
});

Deno.test("a late night rests the next evening", () => {
  const rule: PersonalRule = { id: "a", strength: "rather", kind: "restAfterLate" };
  const agreed = [
    { start: "2026-11-13T19:00:00Z", end: "2026-11-14T01:00:00Z" }, // Fri 20:00 to Sat 02:00
    { start: "2026-11-10T17:00:00Z", end: "2026-11-10T20:00:00Z" }, // Tue to 21:00: not late
    { start: "2026-11-11T19:00:00Z", end: "2026-11-11T22:00:00Z" }, // Wed to 23:00: late
  ];
  assertEquals(blocks([rule], [], agreed), [
    ["2026-11-14T16:00:00.000Z", "2026-11-15T04:00:00.000Z", "skip"],
    ["2026-11-12T16:00:00.000Z", "2026-11-13T04:00:00.000Z", "skip"],
  ]);
});

Deno.test("rules are checked whole when saved", () => {
  const ok = {
    id: "a",
    strength: "never",
    kind: "notBefore",
    time: "09:30",
    days: [7, 6, 6],
  } as const;
  assertEquals(cleanRules([ok]), [{ ...ok, days: [6, 7] }] as PersonalRule[]);
  assertEquals(cleanRules([{ ...ok, time: "9:30" }]), null);
  assertEquals(cleanRules([{ ...ok, days: [] }]), null);
  assertEquals(cleanRules([{ ...ok, days: [8] }]), null);
  assertEquals(cleanRules([{ ...ok, strength: "maybe" }]), null);
  assertEquals(cleanRules([ok, ok]), null);
  assertEquals(cleanRules([{ id: "b", strength: "never", kind: "buffer", minutes: 20 }]), null);
  assertEquals(cleanRules([{ id: "b", strength: "never", kind: "perWeek", max: 0 }]), null);
  assertEquals(
    cleanRules([
      {
        id: "b",
        strength: "never",
        kind: "quiet",
        from: "2026-02-30",
        to: "2026-03-02",
        evenings: false,
      },
    ]),
    null,
  );
  assertEquals(
    cleanRules([
      {
        id: "b",
        strength: "never",
        kind: "quiet",
        from: "2026-03-02",
        to: "2026-03-01",
        evenings: false,
      },
    ]),
    null,
  );
  assertEquals(cleanRules([{ id: "b", strength: "never", kind: "soon" }]), null);
  assertEquals(
    cleanRules(Array.from({ length: MAX_RULES + 1 }, (_, i) => ({ ...ok, id: `r${i}` }))),
    null,
  );
  assertEquals(cleanRules("nope"), null);
});

Deno.test("stored rules drop what is no longer valid", () => {
  assertEquals(
    storedRules([{ id: "a", strength: "never", kind: "earlyStart" }, { kind: "gone" }]),
    [{ id: "a", strength: "never", kind: "earlyStart" }],
  );
  assertEquals(storedRules(null), []);
});

Deno.test("editable evening and morning thresholds use the local clock", () => {
  const early: PersonalRule = {
    id: "x",
    strength: "never",
    kind: "earlyStart",
    evening: "21:45",
    morning: "08:15",
  };
  assertEquals(cleanRules([early]), [early]);
  assertEquals(cleanRules([{ ...early, morning: "08:16" }]), null);
  assertEquals(cleanRules([{ ...early, evening: undefined }]), null);
  assertEquals(
    blocks(
      [early],
      [
        {
          start: "2026-11-10T07:14:00Z",
          end: "2026-11-10T15:00:00Z",
          category: "work",
        },
        {
          start: "2026-11-11T07:15:00Z",
          end: "2026-11-11T15:00:00Z",
          category: "school",
        },
      ],
    ),
    [["2026-11-09T20:45:00.000Z", "2026-11-10T07:14:00.000Z", "never"]],
  );
  const rest: PersonalRule = {
    ...early,
    kind: "restAfterLate",
    evening: "22:30",
    morning: "11:15",
  };
  assertEquals(
    blocks(
      [rest],
      [],
      [
        { start: "2026-11-13T19:00:00Z", end: "2026-11-14T00:30:00Z" },
        { start: "2026-11-11T19:00:00Z", end: "2026-11-11T21:30:00Z" },
        { start: "2026-11-10T19:00:00Z", end: "2026-11-10T21:29:00Z" },
      ],
    ),
    [
      ["2026-11-14T00:30:00.000Z", "2026-11-14T10:15:00.000Z", "never"],
      ["2026-11-11T21:30:00.000Z", "2026-11-12T10:15:00.000Z", "never"],
    ],
  );
});
