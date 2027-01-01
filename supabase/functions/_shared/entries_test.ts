import { assert, assertEquals, assertStringIncludes } from "jsr:@std/assert@1";

import {
  buildEntriesMessage,
  type CasyEntry,
  cleanEntries,
  ENTRIES_SCHEMA,
  entriesFromAnswer,
  MAX_ENTRIES_PER_CALL,
  readEntries,
  readEntriesRequest,
  readEntry,
  storedFrom,
  timesOf,
  toWire,
} from "./entries.ts";

/** 9 October 2026, noon in Copenhagen (summer time, UTC+2). */
const NOW = Date.parse("2026-10-09T10:00:00Z");

/** An entry as the model writes it: whole days unless times are given. */
function wire(fields: Record<string, unknown> = {}) {
  return {
    kind: "away",
    label: "Rejse",
    startDate: "2026-10-12",
    startTime: "",
    endDate: "2026-10-19",
    endTime: "",
    ...fields,
  };
}

Deno.test("the schema has no nullable or union fields and every object is closed", () => {
  assert(!JSON.stringify(ENTRIES_SCHEMA).includes("anyOf"));
  const walk = (node: unknown) => {
    if (!node || typeof node !== "object") return;
    const n = node as Record<string, unknown>;
    if (n.type === "object") {
      assertEquals(n.additionalProperties, false);
      assertEquals(
        [...(n.required as string[])].sort(),
        Object.keys(n.properties as object).sort(),
      );
    }
    Object.values(n).forEach(walk);
  };
  walk(ENTRIES_SCHEMA);
});

Deno.test("whole days run from the first Danish midnight to the one after the last day", () => {
  const { entries } = cleanEntries({ entries: [wire()], message: "" }, NOW);
  assertEquals(entries, [
    {
      kind: "away",
      label: "Rejse",
      start: "2026-10-11T22:00:00.000Z", // 12 Oct 00:00, summer time
      end: "2026-10-19T22:00:00.000Z", // 20 Oct 00:00
      allDay: true,
      // Away is never skipped (#283).
      priority: "never",
    },
  ]);
});

Deno.test("winter time is worked out too: all of December", () => {
  const { entries } = cleanEntries(
    { entries: [wire({ label: "Hjemme", startDate: "2026-12-01", endDate: "2026-12-31" })] },
    NOW,
  );
  assertEquals(entries[0].start, "2026-11-30T23:00:00.000Z");
  assertEquals(entries[0].end, "2026-12-31T23:00:00.000Z");
});

Deno.test("a stretch over the clocks going back keeps its whole days", () => {
  // 25 October 2026 is 25 hours long.
  const { entries } = cleanEntries(
    { entries: [wire({ startDate: "2026-10-24", endDate: "2026-10-26" })] },
    NOW,
  );
  assertEquals(entries[0].start, "2026-10-23T22:00:00.000Z");
  assertEquals(entries[0].end, "2026-10-26T23:00:00.000Z");
});

Deno.test("an empty end date is a single day", () => {
  const { entries } = cleanEntries({ entries: [wire({ endDate: "" })] }, NOW);
  assertEquals(entries[0].start, "2026-10-11T22:00:00.000Z");
  assertEquals(entries[0].end, "2026-10-12T22:00:00.000Z");
});

Deno.test("set hours are read in Danish time", () => {
  const { entries } = cleanEntries(
    {
      entries: [
        wire({
          kind: "busy",
          label: "Kursus",
          startDate: "2026-10-15",
          startTime: "18:00",
          endDate: "",
          endTime: "22:00",
        }),
      ],
    },
    NOW,
  );
  assertEquals(entries[0].start, "2026-10-15T16:00:00.000Z");
  assertEquals(entries[0].end, "2026-10-15T20:00:00.000Z");
  assertEquals(entries[0].allDay, false);
});

Deno.test("an end earlier than the start with no end date ends the next day", () => {
  const { entries } = cleanEntries(
    {
      entries: [
        wire({
          kind: "busy",
          startDate: "2026-10-16",
          startTime: "22:00",
          endDate: "",
          endTime: "02:00",
        }),
      ],
    },
    NOW,
  );
  assertEquals(entries[0].start, "2026-10-16T20:00:00.000Z");
  assertEquals(entries[0].end, "2026-10-17T00:00:00.000Z");
});

Deno.test(
  "junk in both time fields is read as whole days; a real time with junk is dropped",
  () => {
    const { entries } = cleanEntries(
      {
        entries: [
          wire({ startTime: "", endTime: "','" }), // seen from the model: no times at all
          wire({ startTime: "later", endTime: "" }),
          wire({ startTime: "18:00", endTime: "','" }), // a start with no end: unclear
        ],
      },
      NOW,
    );
    assertEquals(entries.length, 2);
    assert(entries.every((e) => e.allDay));
  },
);

Deno.test("an entry with only one time is dropped rather than guessed", () => {
  const { entries } = cleanEntries(
    {
      entries: [
        wire({ startTime: "18:00", endTime: "" }),
        wire({ startTime: "", endTime: "18:00" }),
      ],
    },
    NOW,
  );
  assertEquals(entries, []);
});

Deno.test(
  "what isn't worth keeping is dropped: the past, impossible dates, too long, too far",
  () => {
    const { entries } = cleanEntries(
      {
        entries: [
          wire({ startDate: "2026-09-01", endDate: "2026-09-05" }), // over
          wire({ startDate: "2026-02-30", endDate: "" }), // no such day
          wire({ startDate: "2026-10-12", endDate: "2027-03-01" }), // over 120 days
          wire({ startDate: "2028-01-10", endDate: "" }), // beyond the months searched
          wire({ startDate: "12 October", endDate: "" }), // not a date
          wire({ kind: "free" }), // not a kind
          wire({ label: "  " }), // nothing to call it
          wire({ label: "Ok", startDate: "2026-10-12", endDate: "2026-10-12" }),
        ],
      },
      NOW,
    );
    assertEquals(
      entries.map((e) => e.label),
      ["Ok"],
    );
  },
);

Deno.test("one that has started but not ended still counts", () => {
  const { entries } = cleanEntries(
    { entries: [wire({ startDate: "2026-10-05", endDate: "2026-10-12" })] },
    NOW,
  );
  assertEquals(entries.length, 1);
});

Deno.test("labels are plain text without dashes, and entries come out soonest first", () => {
  const { entries } = cleanEntries(
    {
      entries: [
        wire({ label: "Senere", startDate: "2026-11-02", endDate: "" }),
        wire({ label: "Rom – tur 12–19\n", startDate: "2026-10-12", endDate: "" }),
      ],
      message: "Hvilken måned — mener du?",
    },
    NOW,
  );
  assertEquals(
    entries.map((e) => e.label),
    ["Rom, tur 12-19", "Senere"],
  );
});

Deno.test("a message is cleaned like a label, and none is null", () => {
  assertEquals(cleanEntries({ entries: [], message: "Hvilken måned — mener du?" }, NOW), {
    entries: [],
    remember: [],
    message: "Hvilken måned, mener du?",
  });
  assertEquals(cleanEntries({ entries: [], message: "" }, NOW).message, null);
});

Deno.test("an answer holds at most one call's worth of entries", () => {
  const many = Array.from({ length: 30 }, (_, i) =>
    wire({ label: `Dag ${i}`, startDate: "2026-11-02", endDate: "" }),
  );
  assertEquals(cleanEntries({ entries: many }, NOW).entries.length, MAX_ENTRIES_PER_CALL);
});

Deno.test("anything that isn't the answer's shape comes out empty", () => {
  assertEquals(cleanEntries(null, NOW), { entries: [], remember: [], message: null });
  assertEquals(cleanEntries({ entries: "x", message: 3 }, NOW), {
    entries: [],
    remember: [],
    message: null,
  });
  assertEquals(cleanEntries({ entries: [null, 1, []] }, NOW).entries, []);
});

Deno.test("entriesFromAnswer: a usable answer, or null", () => {
  const ok = JSON.stringify({ entries: [wire()], message: "" });
  assertEquals(entriesFromAnswer("end_turn", ok, NOW)?.entries.length, 1);
  assertEquals(entriesFromAnswer("max_tokens", ok, NOW), null); // cut off
  assertEquals(entriesFromAnswer("refusal", ok, NOW), null);
  assertEquals(entriesFromAnswer("end_turn", "not json", NOW), null);
  assertEquals(entriesFromAnswer("end_turn", undefined, NOW), null);
  // Nothing to keep and nothing to say: not an answer.
  assertEquals(
    entriesFromAnswer("end_turn", JSON.stringify({ entries: [], message: "" }), NOW),
    null,
  );
  // A question alone is one.
  assertEquals(
    entriesFromAnswer("end_turn", JSON.stringify({ entries: [], message: "Hvilken måned?" }), NOW),
    { entries: [], remember: [], message: "Hvilken måned?" },
  );
});

const SAVED: CasyEntry = {
  kind: "away",
  label: "Rejse",
  start: "2026-10-11T22:00:00.000Z",
  end: "2026-10-19T22:00:00.000Z",
  allDay: true,
};

/** What the model writes for an entry without anything of #348. */
const NOTHING_MORE = {
  repeat: { every: "" as const, interval: 1, days: [], nth: 0, until: "" },
  place: "",
  reminder: -1,
  calendar: "",
  habit: 0,
};

Deno.test("readEntry keeps a valid entry and allDay only for Danish midnights", () => {
  assertEquals(readEntry(SAVED, NOW), SAVED);
  assertEquals(readEntry({ ...SAVED, start: "2026-10-11T21:00:00.000Z" }, NOW)?.allDay, false);
  assertEquals(readEntry({ ...SAVED, allDay: "yes" }, NOW)?.allDay, false);
});

Deno.test("readEntry refuses what the app would never send", () => {
  for (const bad of [
    null,
    "x",
    [],
    { ...SAVED, kind: "free" },
    { ...SAVED, label: "" },
    { ...SAVED, label: 5 },
    { ...SAVED, start: "soon" },
    { ...SAVED, end: SAVED.start }, // no length
    { ...SAVED, end: "2026-10-01T00:00:00.000Z" }, // end before start
    { ...SAVED, start: "2026-08-01T00:00:00.000Z", end: "2026-08-02T00:00:00.000Z" }, // over
    { ...SAVED, start: "2029-01-01T00:00:00.000Z", end: "2029-01-02T00:00:00.000Z" }, // far off
    { ...SAVED, start: "2026-10-12T00:00:00.000Z", end: "2027-06-01T00:00:00.000Z" }, // too long
  ]) {
    assertEquals(readEntry(bad, NOW), null, JSON.stringify(bad));
  }
});

Deno.test("readEntries is all or nothing, and bounded", () => {
  assertEquals(readEntries([SAVED, SAVED], NOW)?.length, 2);
  assertEquals(readEntries([SAVED, { ...SAVED, kind: "x" }], NOW), null);
  assertEquals(readEntries([], NOW), null);
  assertEquals(readEntries("x", NOW), null);
  assertEquals(readEntries(Array(MAX_ENTRIES_PER_CALL + 1).fill(SAVED), NOW), null);
});

Deno.test(
  "toWire writes an entry the way people say it, and reading it back gives the same entry",
  () => {
    const timed: CasyEntry = {
      kind: "busy",
      label: "Kursus",
      start: "2026-10-15T16:00:00.000Z",
      end: "2026-10-15T20:00:00.000Z",
      allDay: false,
    };
    assertEquals(toWire(SAVED), {
      kind: "away",
      label: "Rejse",
      startDate: "2026-10-12",
      startTime: "",
      endDate: "2026-10-19",
      endTime: "",
      purpose: "",
      priority: "never",
      ...NOTHING_MORE,
    });
    assertEquals(toWire(timed), {
      kind: "busy",
      label: "Kursus",
      startDate: "2026-10-15",
      startTime: "18:00",
      endDate: "",
      endTime: "22:00",
      purpose: "",
      priority: "normal",
      ...NOTHING_MORE,
    });
    // Read back, each has the priority its kind gave it, written out.
    assertEquals(cleanEntries({ entries: [SAVED, timed].map(toWire) }, NOW).entries, [
      { ...SAVED, priority: "never" },
      { ...timed, priority: "normal" },
    ]);
  },
);

Deno.test("an entry keeps a real category and priority, and drops made-up ones (#283)", () => {
  assertEquals(readEntry({ ...SAVED, purpose: "work", priority: "skip" }, NOW), {
    ...SAVED,
    purpose: "work",
    priority: "skip",
  });
  assertEquals(readEntry({ ...SAVED, purpose: "hobby", priority: "maybe" }, NOW), SAVED);
  assertEquals(readEntry({ ...SAVED, purpose: null, priority: null }, NOW), SAVED);
});

Deno.test("the AI's category and priority are kept, and away is never skipped (#283)", () => {
  const wire = {
    kind: "busy",
    label: "Fodbold",
    startDate: "2026-10-15",
    startTime: "18:00",
    endDate: "",
    endTime: "20:00",
    purpose: "personal",
    priority: "skip",
  };
  const [busy] = cleanEntries({ entries: [wire] }, NOW).entries;
  assertEquals([busy.purpose, busy.priority], ["personal", "skip"]);
  const [away] = cleanEntries(
    { entries: [{ ...wire, kind: "away", startTime: "", endTime: "", priority: "skip" }] },
    NOW,
  ).entries;
  assertEquals(away.priority, "never");
  const [unsure] = cleanEntries({ entries: [{ ...wire, purpose: "" }] }, NOW).entries;
  assertEquals(unsure.purpose, undefined);
});

Deno.test("a stored row gives its category and priority only when it has them (#283)", () => {
  const row = {
    id: "e1",
    kind: "busy" as const,
    label: "Kursus",
    start_at: "2026-10-15T16:00:00+00:00",
    end_at: "2026-10-15T20:00:00+00:00",
    all_day: false,
  };
  assertEquals(storedFrom({ ...row, purpose: null, priority: null }), {
    id: "e1",
    kind: "busy",
    label: "Kursus",
    start: "2026-10-15T16:00:00.000Z",
    end: "2026-10-15T20:00:00.000Z",
    allDay: false,
  });
  assertEquals(storedFrom({ ...row, purpose: "school", priority: "never" }).priority, "never");
});

Deno.test("the message names today, the language and the entries so far", () => {
  const first = buildEntriesMessage(
    { text: "Jeg rejser", earlier: [], current: null, habits: [], detailed: true },
    "da",
    NOW,
  );
  assertStringIncludes(first, "Friday, 9 October 2026");
  assertStringIncludes(first, "The coming days: sat 2026-10-10, sun 2026-10-11, mon 2026-10-12,");
  assertStringIncludes(first, "Danish");
  assertStringIncludes(first, "<description>Jeg rejser</description>");
  assert(!first.includes("The entries so far"));

  const next = buildEntriesMessage(
    { text: "til den 21.", earlier: ["Jeg rejser"], current: [SAVED], habits: [], detailed: true },
    "en",
    NOW,
  );
  assertStringIncludes(next, "English");
  assertStringIncludes(next, "The entries so far: ");
  assertStringIncludes(next, '"endDate":"2026-10-19"');
  assertStringIncludes(next, "Written earlier: <description>Jeg rejser</description>");
});

Deno.test("readEntriesRequest: text required, bounded, earlier and current checked", () => {
  assertEquals(readEntriesRequest({ text: "  " }, NOW), null);
  assertEquals(readEntriesRequest({}, NOW), null);
  assertEquals(readEntriesRequest({ text: "x".repeat(2000) }, NOW), null);
  assertEquals(readEntriesRequest({ text: "hej", earlier: ["a", "b", "c", "d", "e"] }, NOW), null);
  assertEquals(readEntriesRequest({ text: "hej", earlier: [3] }, NOW), null);
  assertEquals(readEntriesRequest({ text: "hej", current: [{ kind: "x" }] }, NOW), null);
  assertEquals(readEntriesRequest({ text: "hej", current: "x" }, NOW), null);
  assertEquals(readEntriesRequest({ text: " hej\u0000 " }, NOW), {
    text: "hej",
    earlier: [],
    current: null,
    habits: [],
    detailed: false,
  });
  assertEquals(readEntriesRequest({ text: "hej", current: [SAVED] }, NOW)?.current, [SAVED]);
  assertEquals(readEntriesRequest({ text: "hej", current: [] }, NOW)?.current, null);
});

// ---------------------------------------------------------------------------
// Does what was said (#348).

const REPEAT = { every: "", interval: 1, days: [] as string[], nth: 0, until: "" };

/** A shift as the model writes it, 18:00 to 20:00 on Thursday 15 October unless said otherwise. */
const shift = (fields: Record<string, unknown> = {}) =>
  wire({
    kind: "busy",
    label: "Vagt",
    startDate: "2026-10-15",
    startTime: "18:00",
    endDate: "",
    endTime: "20:00",
    priority: "normal",
    ...fields,
  });
const starts = (entries: CasyEntry[]) => entries.map((e) => e.start.slice(0, 16));

Deno.test("the calendar, place, reminder and habit are kept, and nothings are left out", () => {
  const [full] = cleanEntries(
    {
      entries: [shift({ calendar: "arbejde, iCloud", place: "Havnen 3", reminder: 60, habit: 2 })],
    },
    NOW,
  ).entries;
  assertEquals(
    [full.calendar, full.place, full.reminder, full.habit],
    ["arbejde, iCloud", "Havnen 3", 60, 2],
  );
  const [bare] = cleanEntries({ entries: [shift(NOTHING_MORE)] }, NOW).entries;
  assertEquals(Object.keys(bare).sort(), ["allDay", "end", "kind", "label", "priority", "start"]);
});

Deno.test("a weekly entry starts on its own weekday and reads back the same", () => {
  // Said as Thursday, dated a Wednesday by the model.
  const repeat = { ...REPEAT, every: "week", days: ["thu"], until: "2026-11-30" };
  const [entry] = cleanEntries(
    { entries: [shift({ startDate: "2026-10-14", repeat })] },
    NOW,
  ).entries;
  assertEquals(entry.start, "2026-10-15T16:00:00.000Z");
  assertEquals(entry.repeat, { every: "week", interval: 1, monthBy: "weekday" });
  assertEquals(entry.repeatUntil, "2026-11-30");
  assertEquals(cleanEntries({ entries: [toWire(entry)] }, NOW).entries, [entry]);
});

Deno.test("several weekdays are one entry, or one each when it is every other week", () => {
  const days = ["thu", "tue"];
  const weekly = cleanEntries(
    { entries: [shift({ startDate: "2026-10-12", repeat: { ...REPEAT, every: "week", days } })] },
    NOW,
  ).entries;
  assertEquals(weekly.length, 1);
  assertEquals(weekly[0].repeat?.days, [2, 4]);
  assertEquals(starts(weekly), ["2026-10-13T16:00"]);
  assertEquals(toWire(weekly[0]).repeat.days, ["tue", "thu"]);
  const other = cleanEntries(
    {
      entries: [
        shift({ startDate: "2026-10-12", repeat: { ...REPEAT, every: "week", interval: 2, days } }),
      ],
    },
    NOW,
  ).entries;
  assertEquals(starts(other), ["2026-10-13T16:00", "2026-10-15T16:00"]);
  assertEquals(
    other.map((e) => e.repeat?.interval),
    [2, 2],
  );
});

Deno.test("something repeating that began earlier goes on from its next time", () => {
  const repeat = { ...REPEAT, every: "week", days: ["fri"] };
  // Friday 9 October at 08:00 is over by noon.
  const [entry] = cleanEntries(
    { entries: [shift({ startDate: "2026-10-09", startTime: "08:00", endTime: "09:00", repeat })] },
    NOW,
  ).entries;
  assertEquals(entry.start, "2026-10-16T06:00:00.000Z");
  const over = shift({ startDate: "2026-09-04", repeat: { ...repeat, until: "2026-09-30" } });
  assertEquals(cleanEntries({ entries: [over] }, NOW).entries, []);
});

Deno.test("timesOf: single times, at the same hour over the change of the clocks", () => {
  const repeat = { ...REPEAT, every: "week", days: ["thu"], until: "2026-11-05" };
  const [entry] = cleanEntries(
    { entries: [shift({ repeat, place: "Havnen", calendar: "x" })] },
    NOW,
  ).entries;
  const times = timesOf(entry, NOW);
  assertEquals(starts(times), [
    "2026-10-15T16:00",
    "2026-10-22T16:00",
    "2026-10-29T17:00",
    "2026-11-05T17:00",
  ]);
  assert(times.every((t) => !("repeat" in t) && !("place" in t) && !("calendar" in t)));
  assertEquals(timesOf({ ...entry, repeatUntil: undefined }, NOW).length, 12);
});

Deno.test("timesOf: whole days stay whole over the change of the clocks", () => {
  const repeat = { ...REPEAT, every: "week", days: ["sat"], until: "2026-10-31" };
  const [entry] = cleanEntries(
    { entries: [wire({ startDate: "2026-10-17", endDate: "2026-10-18", repeat })] },
    NOW,
  ).entries;
  const times = timesOf(entry, NOW);
  assertEquals(times.length, 3);
  // Each can be saved as whole days: both ends are Danish midnights.
  assertEquals(
    readEntries(times, NOW)?.every((t) => t.allDay),
    true,
  );
});

Deno.test("what to remember needs what it is, and a name or a calendar", () => {
  const { remember } = cleanEntries(
    {
      entries: [],
      remember: [
        { when: "arbejde", label: "MÅNEN", calendar: "arbejde, iCloud" },
        { when: "tandlæge", label: "", calendar: "Privat" },
        { when: "", label: "X", calendar: "" },
        { when: "løb", label: "", calendar: "" },
        null,
      ],
    },
    NOW,
  );
  assertEquals(
    remember.map((h) => h.when),
    ["arbejde", "tandlæge"],
  );
  // Something to remember alone is an answer.
  const only = JSON.stringify({ entries: [], remember, message: "" });
  assertEquals(entriesFromAnswer("end_turn", only, NOW)?.remember.length, 2);
});

Deno.test("what the phone remembers reaches the AI by number, never with its calendar", () => {
  const request = readEntriesRequest(
    {
      text: "arbejde fredag 10-15",
      detailed: true,
      habits: [7, { when: "arbejde", label: "MÅNEN", calendar: "Hemmelig" }],
    },
    NOW,
  )!;
  assertEquals(request.detailed, true);
  // One that isn't whole keeps its place.
  assertEquals(request.habits, [
    { when: "", label: "" },
    { when: "arbejde", label: "MÅNEN" },
  ]);
  const message = buildEntriesMessage(request, "da", NOW);
  assertStringIncludes(message, '{"habit":2,"when":"arbejde","label":"MÅNEN"}');
  assert(!message.includes("Hemmelig"));
});

Deno.test("the first and the last weekday of the month are found here, not by the model", () => {
  const monthly = (fields: Record<string, unknown>) =>
    cleanEntries(
      {
        entries: [
          shift({ startDate: "2026-10-16", repeat: { ...REPEAT, every: "month", ...fields } }),
        ],
      },
      NOW,
    ).entries[0];
  const first = monthly({ days: ["fri"], nth: 1 });
  assertEquals(toWire(first).startDate, "2026-11-06");
  assertEquals(first.repeat?.monthBy, "weekday");
  assertEquals(toWire(first).repeat.nth, 1);
  assertEquals(toWire(monthly({ days: ["sat"], nth: 5 })).startDate, "2026-10-31");
  // October has four Tuesdays left of its own, the last the 27th.
  assertEquals(toWire(monthly({ days: ["tue"], nth: 5 })).startDate, "2026-10-27");
  // The same date each month: the one written.
  const date = monthly({});
  assertEquals([toWire(date).startDate, date.repeat?.monthBy], ["2026-10-16", "date"]);
});
