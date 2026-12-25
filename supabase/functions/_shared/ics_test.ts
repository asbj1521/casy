// Run with: deno test --node-modules-dir=none --allow-all supabase/functions/_shared/
import { assertEquals, assertThrows } from "jsr:@std/assert@1";
import { readDocuments } from "./appleBusy.ts";
import { IcsError, parseBusyIntervals } from "./ics.ts";
import { wallClockToUtc } from "./timezones.ts";

const FROM = new Date("2026-01-01T00:00:00Z");
const TO = new Date("2027-01-01T00:00:00Z");

const feed = (...eventLines: string[][]) =>
  [
    "BEGIN:VCALENDAR",
    "VERSION:2.0",
    ...eventLines.flatMap((lines, i) => ["BEGIN:VEVENT", `UID:e${i}`, ...lines, "END:VEVENT"]),
    "END:VCALENDAR",
  ].join("\r\n");

const busy = (ics: string) => parseBusyIntervals(ics, FROM, TO).intervals;

Deno.test("a multi-day all-day event shown as free still blocks (Apple's default)", () => {
  const ics = feed([
    "DTSTART;VALUE=DATE:20260713",
    "DTEND;VALUE=DATE:20260720",
    "TRANSP:TRANSPARENT",
  ]);
  // Summer: Danish midnight is 22:00 UTC the day before.
  assertEquals(busy(ics), [{ start: "2026-07-12T22:00:00.000Z", end: "2026-07-19T22:00:00.000Z" }]);
});

Deno.test("a timed event shown as free still doesn't block", () => {
  const ics = feed(["DTSTART:20261001T100000Z", "DTEND:20261001T110000Z", "TRANSP:TRANSPARENT"]);
  assertEquals(busy(ics), []);
});

Deno.test("a cancelled all-day event doesn't block", () => {
  const ics = feed([
    "DTSTART;VALUE=DATE:20261001",
    "DTEND;VALUE=DATE:20261002",
    "STATUS:CANCELLED",
  ]);
  assertEquals(busy(ics), []);
});

Deno.test("all-day dates without a zone are Danish days, in winter too", () => {
  const ics = feed(["DTSTART;VALUE=DATE:20261214", "DTEND;VALUE=DATE:20261216"]);
  assertEquals(busy(ics), [{ start: "2026-12-13T23:00:00.000Z", end: "2026-12-15T23:00:00.000Z" }]);
});

Deno.test("a weekly recurring all-day event shown as free blocks every week", () => {
  const ics = feed([
    "DTSTART;VALUE=DATE:20261005",
    "DTEND;VALUE=DATE:20261006",
    "RRULE:FREQ=WEEKLY;COUNT=2",
    "TRANSP:TRANSPARENT",
  ]);
  assertEquals(busy(ics), [
    { start: "2026-10-04T22:00:00.000Z", end: "2026-10-05T22:00:00.000Z" },
    { start: "2026-10-11T22:00:00.000Z", end: "2026-10-12T22:00:00.000Z" },
  ]);
});

Deno.test("a floating time (no zone, no Z) is read as Danish clock time", () => {
  const ics = feed(["DTSTART:20261001T100000", "DTEND:20261001T110000"]);
  assertEquals(busy(ics), [{ start: "2026-10-01T08:00:00.000Z", end: "2026-10-01T09:00:00.000Z" }]);
});

Deno.test("a feed that declares its own zone still has its dates read there", () => {
  const ics = [
    "BEGIN:VCALENDAR",
    "VERSION:2.0",
    "X-WR-TIMEZONE:UTC",
    "BEGIN:VTIMEZONE",
    "TZID:UTC",
    "BEGIN:STANDARD",
    "DTSTART:19700101T000000",
    "TZOFFSETFROM:+0000",
    "TZOFFSETTO:+0000",
    "END:STANDARD",
    "END:VTIMEZONE",
    "BEGIN:VEVENT",
    "UID:a",
    "DTSTART;VALUE=DATE:20261001",
    "DTEND;VALUE=DATE:20261002",
    "END:VEVENT",
    "END:VCALENDAR",
  ].join("\r\n");
  assertEquals(busy(ics), [{ start: "2026-10-01T00:00:00.000Z", end: "2026-10-02T00:00:00.000Z" }]);
});

Deno.test("wall-clock times convert across daylight saving changes", () => {
  const cph = (y: number, m: number, d: number, h = 0, min = 0) =>
    wallClockToUtc("Europe/Copenhagen", y, m, d, h, min).toISOString();
  assertEquals(cph(2026, 3, 29), "2026-03-28T23:00:00.000Z"); // the night of the change, still winter
  assertEquals(cph(2026, 3, 30), "2026-03-29T22:00:00.000Z"); // the first summer midnight
  assertEquals(cph(2026, 3, 29, 2, 30), "2026-03-29T01:30:00.000Z"); // skipped hour lands an hour later
  assertEquals(cph(2026, 10, 25), "2026-10-24T22:00:00.000Z");
  assertEquals(cph(2026, 10, 26), "2026-10-25T23:00:00.000Z");
});

const LUNCH = ["DTSTART:20261001T100000Z", "DTEND:20261001T110000Z"];
const LUNCH_BUSY = { start: "2026-10-01T10:00:00.000Z", end: "2026-10-01T11:00:00.000Z" };

Deno.test("moving one weekly meeting leaves another at the same time alone (#319)", () => {
  const weekly = (uid: string, ...more: string[]) => [
    "BEGIN:VEVENT",
    `UID:${uid}`,
    "DTSTART:20261005T100000Z",
    "DTEND:20261005T110000Z",
    ...more,
    "END:VEVENT",
  ];
  const ics = [
    "BEGIN:VCALENDAR",
    "VERSION:2.0",
    ...weekly("moved", "RRULE:FREQ=WEEKLY;COUNT=2"),
    ...weekly("other", "RRULE:FREQ=WEEKLY;COUNT=2"),
    "BEGIN:VEVENT",
    "UID:moved",
    "RECURRENCE-ID:20261012T100000Z",
    "DTSTART:20261013T140000Z",
    "DTEND:20261013T150000Z",
    "END:VEVENT",
    "END:VCALENDAR",
  ].join("\r\n");
  assertEquals(busy(ics), [
    { start: "2026-10-05T10:00:00.000Z", end: "2026-10-05T11:00:00.000Z" },
    { start: "2026-10-12T10:00:00.000Z", end: "2026-10-12T11:00:00.000Z" }, // the other one
    { start: "2026-10-13T14:00:00.000Z", end: "2026-10-13T15:00:00.000Z" }, // the moved one
  ]);
});

Deno.test("a meeting moved past the window doesn't end its series", () => {
  const ics = [
    "BEGIN:VCALENDAR",
    "VERSION:2.0",
    "BEGIN:VEVENT",
    "UID:a",
    "DTSTART:20261005T100000Z",
    "DTEND:20261005T110000Z",
    "RRULE:FREQ=WEEKLY;COUNT=2",
    "END:VEVENT",
    "BEGIN:VEVENT",
    "UID:a",
    "RECURRENCE-ID:20261005T100000Z",
    "DTSTART:20270205T100000Z",
    "DTEND:20270205T110000Z",
    "END:VEVENT",
    "END:VCALENDAR",
  ].join("\r\n");
  assertEquals(busy(ics), [{ start: "2026-10-12T10:00:00.000Z", end: "2026-10-12T11:00:00.000Z" }]);
});

Deno.test("one event that can't be read is counted, and the rest are used (#319)", () => {
  const odd: Record<string, string[]> = {
    "no start": ["DTEND:20261002T110000Z"],
    "a bad date": ["DTSTART:not-a-date", "DTEND:20261002T110000Z"],
    "a line without a value": ["DTSTART", "DTEND:20261002T110000Z"],
    "a zone nobody knows": ["DTSTART;TZID=Mars/Base:20261002T100000", "DTEND:20261002T110000Z"],
    "a bad rule": ["DTSTART:20261002T100000Z", "RRULE:FREQ=SOMETIMES"],
  };
  for (const [name, lines] of Object.entries(odd)) {
    const parsed = parseBusyIntervals(feed(LUNCH, lines), FROM, TO);
    assertEquals([parsed.intervals, parsed.skipped], [[LUNCH_BUSY], 1], name);
  }
});

Deno.test("a feed where nothing can be read isn't an empty calendar", () => {
  assertThrows(() => busy(feed(["DTSTART;TZID=Mars/Base:20261002T100000"])), IcsError, "Mars/Base");
});

Deno.test("a zone named but not defined is filled in", () => {
  const cph = "TZID=Europe/Copenhagen";
  const ics = feed([`DTSTART;${cph}:20261001T120000`, `DTEND;${cph}:20261001T130000`]);
  assertEquals(busy(ics), [LUNCH_BUSY]);
});

Deno.test("a daily event begun in 2012 still counts today", () => {
  const ics = feed(["DTSTART:20120101T100000Z", "DTEND:20120101T110000Z", "RRULE:FREQ=DAILY"]);
  assertEquals(busy(ics).length, 365);
});

Deno.test("Apple's events read as one text are the same as one at a time (#322)", () => {
  const zone = (offset: string) => [
    "BEGIN:VTIMEZONE",
    "TZID:Customized Time Zone",
    "BEGIN:STANDARD",
    "DTSTART:19700101T000000",
    `TZOFFSETFROM:${offset}`,
    `TZOFFSETTO:${offset}`,
    "END:STANDARD",
    "END:VTIMEZONE",
  ];
  const doc = (uid: string, zones: string[], ...lines: string[]) =>
    [
      "BEGIN:VCALENDAR",
      ...zones,
      "BEGIN:VEVENT",
      `UID:${uid}`,
      ...lines,
      "END:VEVENT",
      "END:VCALENDAR",
    ].join("\r\n");
  const own = ["DTSTART;TZID=Customized Time Zone:20261003T100000", "DURATION:PT1H"];
  const { intervals, skipped } = readDocuments(
    [
      doc("a", [], ...LUNCH),
      doc("b", [], "DTSTART;TZID=Europe/Copenhagen:20261002T120000", "DURATION:PT1H"),
      // The same name for two zones: each keeps its own.
      doc("c", zone("+0200"), ...own),
      doc("d", zone("-0500"), ...own),
      doc("e", [], "DTEND:20261002T110000Z"),
      "not a calendar",
    ],
    FROM,
    TO,
  );
  assertEquals(intervals, [
    LUNCH_BUSY,
    { start: "2026-10-02T10:00:00.000Z", end: "2026-10-02T11:00:00.000Z" },
    { start: "2026-10-03T08:00:00.000Z", end: "2026-10-03T09:00:00.000Z" },
    { start: "2026-10-03T15:00:00.000Z", end: "2026-10-03T16:00:00.000Z" },
  ]);
  assertEquals(skipped, 1);
});
