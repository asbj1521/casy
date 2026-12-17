import { assertEquals } from "jsr:@std/assert@1";

import {
  type AvailableWindow,
  cleanWindows,
  freeByWindows,
  MAX_WINDOWS,
  storedWindows,
} from "./availableWindows.ts";

// Friday 13 November 2026, winter time (UTC+1).
const fridayEvenings: AvailableWindow = {
  id: "w",
  from: "2026-11-01",
  to: "2026-11-30",
  days: [5],
  start: "17:00",
  end: "23:00",
  includeNever: false,
};

type B = { start: string; end: string; priority?: string; category?: string; away?: boolean };
const cut = (blocks: B[], windows: AvailableWindow[] = [fridayEvenings]) =>
  freeByWindows(blocks, windows, (b) => b.away === true).map((b) => [
    b.start,
    b.end,
    b.priority,
    b.category,
  ]);

Deno.test("a block inside a window is freed", () => {
  assertEquals(cut([{ start: "2026-11-13T17:00:00Z", end: "2026-11-13T19:00:00Z" }]), []);
});

Deno.test("a block partly in a window keeps the rest, with its tags", () => {
  // Work 14:00 to 20:00 local (13:00 to 19:00 UTC); the window opens at 17:00 local.
  assertEquals(
    cut([
      {
        start: "2026-11-13T13:00:00Z",
        end: "2026-11-13T19:00:00Z",
        category: "work",
        priority: "skip",
      },
    ]),
    [["2026-11-13T13:00:00.000Z", "2026-11-13T16:00:00.000Z", "skip", "work"]],
  );
});

Deno.test("a block over a whole window keeps both ends", () => {
  assertEquals(cut([{ start: "2026-11-13T12:00:00Z", end: "2026-11-13T23:30:00Z" }]), [
    ["2026-11-13T12:00:00.000Z", "2026-11-13T16:00:00.000Z", undefined, undefined],
    ["2026-11-13T22:00:00.000Z", "2026-11-13T23:30:00.000Z", undefined, undefined],
  ]);
});

Deno.test("other days, other months and blocks outside the hours stay", () => {
  const blocks: B[] = [
    { start: "2026-11-12T17:00:00Z", end: "2026-11-12T19:00:00Z" }, // Thursday
    { start: "2026-12-04T17:00:00Z", end: "2026-12-04T19:00:00Z" }, // a Friday in December
    { start: "2026-11-13T08:00:00Z", end: "2026-11-13T10:00:00Z" }, // Friday morning
  ];
  assertEquals(cut(blocks).length, 3);
});

Deno.test("never blocks stay unless the window includes them", () => {
  const never: B = {
    start: "2026-11-13T17:00:00Z",
    end: "2026-11-13T19:00:00Z",
    priority: "never",
  };
  assertEquals(cut([never]).length, 1);
  assertEquals(cut([never], [{ ...fridayEvenings, includeNever: true }]), []);
});

Deno.test("away entries are never freed", () => {
  const away: B = {
    start: "2026-11-12T23:00:00Z",
    end: "2026-11-13T23:00:00Z",
    priority: "never",
    away: true,
  };
  assertEquals(cut([away], [{ ...fridayEvenings, includeNever: true }]).length, 1);
});

Deno.test("a whole-day window frees the whole local day", () => {
  const whole: AvailableWindow = { ...fridayEvenings, start: undefined, end: undefined };
  delete whole.start;
  delete whole.end;
  // 07:00 Friday local to 03:00 Saturday local: only Saturday's small hours stay.
  assertEquals(cut([{ start: "2026-11-13T06:00:00Z", end: "2026-11-14T02:00:00Z" }], [whole]), [
    ["2026-11-13T23:00:00.000Z", "2026-11-14T02:00:00.000Z", undefined, undefined],
  ]);
});

Deno.test("overlapping windows free their union", () => {
  const early: AvailableWindow = { ...fridayEvenings, id: "e", start: "15:00", end: "18:00" };
  assertEquals(
    cut([{ start: "2026-11-13T13:00:00Z", end: "2026-11-13T23:00:00Z" }], [fridayEvenings, early]),
    [
      ["2026-11-13T13:00:00.000Z", "2026-11-13T14:00:00.000Z", undefined, undefined],
      ["2026-11-13T22:00:00.000Z", "2026-11-13T23:00:00.000Z", undefined, undefined],
    ],
  );
});

Deno.test("local hours hold across the change to winter time", () => {
  // Sunday 25 October 2026 is 25 hours long; 17:00 is UTC+1 then, 16:00 UTC.
  const sunday: AvailableWindow = {
    ...fridayEvenings,
    from: "2026-10-24",
    to: "2026-10-26",
    days: [6, 7],
  };
  assertEquals(
    cut(
      [
        { start: "2026-10-24T14:00:00Z", end: "2026-10-24T16:00:00Z" }, // Saturday 16-18 summer time
        { start: "2026-10-25T15:00:00Z", end: "2026-10-25T17:00:00Z" }, // Sunday 16-18 winter time
      ],
      [sunday],
    ),
    [
      ["2026-10-24T14:00:00.000Z", "2026-10-24T15:00:00.000Z", undefined, undefined],
      ["2026-10-25T15:00:00.000Z", "2026-10-25T16:00:00.000Z", undefined, undefined],
    ],
  );
});

Deno.test("windows are checked whole when saved", () => {
  assertEquals(cleanWindows([fridayEvenings]), [fridayEvenings]);
  assertEquals(cleanWindows([{ ...fridayEvenings, days: [5, 5, 1] }])?.[0].days, [1, 5]);
  const whole = { id: "w", from: "2026-11-01", to: "2026-11-30", days: [5], includeNever: false };
  assertEquals(cleanWindows([whole]), [whole]);
  for (const bad of [
    { ...fridayEvenings, end: "16:00" }, // ends before it starts
    { ...fridayEvenings, start: undefined }, // only one of the two hours
    { ...fridayEvenings, to: "2026-10-01" }, // ends before it begins
    { ...fridayEvenings, to: "2027-12-31" }, // more than a year
    { ...fridayEvenings, days: [] },
    { ...fridayEvenings, days: [8] },
    { ...fridayEvenings, from: "2026-02-30" },
    { ...fridayEvenings, includeNever: "yes" },
    { ...fridayEvenings, id: "no spaces" },
  ]) {
    assertEquals(cleanWindows([bad]), null, JSON.stringify(bad));
  }
  assertEquals(cleanWindows([fridayEvenings, fridayEvenings]), null); // the same id twice
  const many = Array.from({ length: MAX_WINDOWS + 1 }, (_, i) => ({
    ...fridayEvenings,
    id: `w${i}`,
  }));
  assertEquals(cleanWindows(many), null);
});

Deno.test("stored windows keep the valid ones", () => {
  assertEquals(storedWindows(null), []);
  assertEquals(storedWindows([fridayEvenings, { id: "x" }]), [fridayEvenings]);
});
