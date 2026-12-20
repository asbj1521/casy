import { assertEquals } from "jsr:@std/assert@1";

import {
  asFixedKind,
  builtBlocks,
  type BuiltRule,
  cleanBuilt,
  cleanBuiltRules,
  type Context,
  Days,
  holds,
  MAX_BUILT,
  type Moments,
  preferred,
  storedBuilt,
  type Test,
} from "./builtRules.ts";
import { clock as clockOf, localAt, ruleBlocks } from "./personalRules.ts";
import { DEFAULT_ZONE, wallClockToUtc } from "./timezones.ts";

const now = Date.parse("2027-03-28T10:00:00Z"); // Easter Sunday
const FOOTBALL: Context = { groupId: "football", memberIds: ["me", "anna", "mikkel"], now };
const FAMILY: Context = { groupId: "family", memberIds: ["me", "a", "b", "c", "d", "e"], now };

const weekday = (...days: number[]): Test => ({ fact: "weekday", days });
const clock = (from: string, to: string): Test => ({ fact: "clock", from, to });
const group: Test = { fact: "group", groups: ["football"] };

function rule(effect: string, any: unknown[], except: unknown[] = []): BuiltRule {
  const clean = cleanBuilt({ id: "r", effect, any, except });
  if (!clean) throw new Error("not a rule: " + JSON.stringify({ any, except }));
  return clean;
}

/** Whether a rule takes a time ("2027-04-02 14:00-16:00", Danish time) away. */
function takes(r: BuiltRule, when: string, context = FOOTBALL): boolean {
  const [date, hours] = when.split(" ");
  const [y, m, d] = date.split("-").map(Number);
  const [from, to] = hours
    .split("-")
    .map((h) => wallClockToUtc(DEFAULT_ZONE, y, m, d, ...clockOf(h)).getTime());
  return (
    builtBlocks([r], context, new Date(from), new Date(to <= from ? to + 86_400_000 : to)).length >
    0
  );
}

Deno.test("only the times where every test is true are taken", () => {
  const r = rule("never", [
    [group, weekday(5), { fact: "month", months: [4] }, clock("05:00", "17:00")],
  ]);
  assertEquals(takes(r, "2027-04-02 14:00-16:00"), true);
  assertEquals(takes(r, "2027-04-02 14:00-16:00", FAMILY), false, "another group");
  assertEquals(takes(r, "2027-04-02 18:00-20:00"), false, "after five");
  assertEquals(takes(r, "2027-04-01 14:00-16:00"), false, "a Thursday");
  assertEquals(takes(r, "2027-05-07 14:00-16:00"), false, "May");
});

Deno.test("one of several, and except", () => {
  const either = rule("never", [[weekday(1)], [weekday(6), clock("05:00", "12:00")]]);
  assertEquals(takes(either, "2027-04-05 18:00-20:00"), true);
  assertEquals(takes(either, "2027-04-03 09:00-11:00"), true);
  assertEquals(takes(either, "2027-04-03 13:00-15:00"), false);
  const only = rule("never", [[]], [[weekday(5, 6)]]);
  assertEquals(takes(only, "2027-04-01 18:00-20:00"), true);
  assertEquals(takes(only, "2027-04-02 18:00-20:00"), false);
});

Deno.test("a day runs from 05:00 to 05:00: a Friday night out is Friday's", () => {
  const fridays = rule("never", [[]], [[weekday(5)]]);
  assertEquals(takes(fridays, "2027-04-02 21:00-02:00"), false);
  assertEquals(takes(fridays, "2027-04-03 18:00-20:00"), true);
  const saturdays = rule("never", [[weekday(6)]]);
  assertEquals(takes(saturdays, "2027-04-02 21:00-02:00"), false);
  assertEquals(takes(saturdays, "2027-04-03 21:00-02:00"), true);
});

Deno.test("every test about the calendar", () => {
  const cases: [string, Test, string[], string[]][] = [
    [
      "dates",
      { fact: "dates", from: "2027-04-07", to: "2027-04-08" },
      ["2027-04-08"],
      ["2027-04-09"],
    ],
    [
      "over New Year",
      { fact: "yearly", from: "12-24", to: "01-01" },
      ["2027-12-28", "2028-01-01"],
      ["2028-01-02"],
    ],
    ["the first", { fact: "nth", nth: [1] }, ["2027-04-07"], ["2027-04-08"]],
    ["the last", { fact: "nth", nth: [-1] }, ["2027-04-24"], ["2027-04-23"]],
    [
      "the last days",
      { fact: "monthDay", from: -7, to: -1 },
      ["2027-04-24", "2028-02-29"],
      ["2027-04-23"],
    ],
    ["to the end", { fact: "monthDay", from: 25, to: -1 }, ["2027-04-30"], ["2027-04-24"]],
    ["odd weeks", { fact: "parity", odd: true }, ["2027-04-01"], ["2027-04-05"]],
    [
      "every other week",
      { fact: "everyWeeks", every: 2, from: "2027-04-08" },
      ["2027-04-05", "2027-04-22"],
      ["2027-04-15", "2027-04-01"],
    ],
    ["a holiday", { fact: "holiday", when: "on", names: [] }, ["2027-05-06"], ["2027-05-07"]],
    [
      "the day before one",
      { fact: "holiday", when: "before", names: [] },
      ["2027-05-05"],
      ["2027-05-06"],
    ],
    [
      "the day after one",
      { fact: "holiday", when: "after", names: ["ascension"] },
      ["2027-05-07"],
      ["2027-03-30"],
    ],
    ["squeezed in", { fact: "squeezed" }, ["2027-05-07"], ["2027-05-06", "2027-05-14"]],
    ["short notice", { fact: "notice", days: 3 }, ["2027-03-30"], ["2027-03-31"]],
  ];
  for (const [name, test, yes, no] of cases) {
    for (const day of yes)
      assertEquals(takes(rule("never", [[test]]), `${day} 18:00-20:00`), true, `${name}: ${day}`);
    for (const day of no)
      assertEquals(takes(rule("never", [[test]]), `${day} 18:00-20:00`), false, `${name}: ${day}`);
  }
});

Deno.test("dark goes by the sun", () => {
  const dark = rule("never", [[{ fact: "dark" }]]);
  assertEquals(takes(dark, "2027-06-21 20:00-21:30"), false);
  assertEquals(takes(dark, "2027-12-21 16:00-17:00"), true);
  assertEquals(takes(dark, "2027-12-21 07:00-08:00"), true);
  assertEquals(takes(dark, "2027-12-21 11:00-13:00"), false);
});

Deno.test("who is in the group, and how many", () => {
  const withMikkel = rule("never", [[{ fact: "member", people: ["mikkel"], not: true }]]);
  assertEquals(takes(withMikkel, "2027-04-07 18:00-20:00"), false);
  assertEquals(takes(withMikkel, "2027-04-07 18:00-20:00", FAMILY), true);
  const big = rule("never", [[{ fact: "groupSize", min: 6, max: 20 }]]);
  assertEquals(takes(big, "2027-04-07 18:00-20:00"), false);
  assertEquals(takes(big, "2027-04-07 18:00-20:00", FAMILY), true);
});

Deno.test("hours keep to the clock when it changes", () => {
  // The clocks go forward on 28 March 2027 at 02:00 and back on 31 October at 03:00.
  for (const day of ["2027-03-28", "2027-10-31"]) {
    const [from, to] = [new Date(`${day}T00:00:00Z`), new Date(`${day}T23:00:00Z`)];
    const [block] = builtBlocks([rule("never", [[clock("12:00", "17:00")]])], FOOTBALL, from, to);
    const at = (iso: string) => localAt(Date.parse(iso), DEFAULT_ZONE).hour;
    assertEquals([at(block.start), at(block.end)], [12, 17], day);
  }
});

Deno.test("what isn't known yet never takes a date away, turned round or not", () => {
  const range: [number, number] = [0, 10];
  const known: Record<string, { yes: Moments; may: Moments }> = {
    weekday: { yes: [[0, 6]], may: [[0, 6]] },
    dark: { yes: [], may: [[4, 8]] },
  };
  const on = (any: Test[][], except: Test[][] = []) =>
    holds({ any, except }, range, (t) => known[t.fact]);
  const unsure: Test = { fact: "dark" };
  assertEquals(on([[weekday(1), unsure]]), { yes: [], may: [[4, 6]] });
  assertEquals(on([[weekday(1), { ...unsure, not: true }]]), { yes: [[0, 4]], may: [[0, 6]] });
  assertEquals(on([[weekday(1)]], [[unsure]]), { yes: [[0, 4]], may: [[0, 6]] });
  assertEquals(on([[weekday(1)], [unsure]]), { yes: [[0, 6]], may: [[0, 8]] });
});

Deno.test("a test turned round becomes its opposite, or an exception", () => {
  assertEquals(rule("never", [[{ ...weekday(1, 2), not: true }]]).any, [[weekday(3, 4, 5, 6, 7)]]);
  assertEquals(rule("never", [[{ ...clock("17:00", "05:00"), not: true }]]).any, [
    [clock("05:00", "17:00")],
  ]);
  const first: Test = { fact: "nth", nth: [1] };
  const r = rule("never", [[weekday(5), { ...first, not: true }]]);
  assertEquals([r.any, r.except], [[[weekday(5)]], [[first]]]);
});

Deno.test("what makes no sense is refused, and so is shutting someone out", () => {
  const refused = (effect: string, any: unknown, except: unknown = []) =>
    assertEquals(cleanBuilt({ id: "r", effect, any, except }), null, JSON.stringify([any, except]));
  refused("never", []);
  refused("never", [[]]); // always
  refused("never", [[weekday(5)]], [[]]); // never anything
  refused("sometimes", [[weekday(5)]]);
  for (const test of [
    { fact: "weather" },
    { fact: "weekday", days: [] },
    { fact: "weekday", days: [8] },
    { fact: "weekday", days: [1, 2, 3, 4, 5, 6, 7] },
    { fact: "clock", from: "17:00", to: "17:00" },
    { fact: "clock", from: "5", to: "17:00" },
    { fact: "dates", from: "2027-02-30", to: "2027-03-01" },
    { fact: "dates", from: "2027-03-02", to: "2027-03-01" },
    { fact: "yearly", from: "02-30", to: "03-01" },
    { fact: "monthDay", from: 0, to: 4 },
    { fact: "monthDay", from: -1, to: -7 },
    { fact: "groupSize", min: 1, max: 20 },
    { fact: "group", groups: [] },
    { fact: "notice", days: 0 },
  ]) {
    refused("never", [[test]]);
  }
  const jonas: Test = { fact: "member", people: ["jonas"] };
  refused("never", [[jonas]]);
  refused("rather", [[weekday(5), jonas]]);
  refused("never", [[weekday(5)]], [[{ ...jonas, not: true }]]);
  assertEquals(rule("prefer", [[jonas]]).any, [[jonas]]);
  assertEquals(rule("never", [[weekday(5)]], [[jonas]]).except, [[jonas]]);
});

Deno.test("rules are checked whole when saved, and read back one by one", () => {
  const good = rule("never", [[weekday(5)]]);
  const other = { ...good, id: "s" };
  assertEquals(cleanBuiltRules([good, other]), [good, other]);
  assertEquals(cleanBuiltRules([good, good]), null);
  assertEquals(cleanBuiltRules([good, { ...other, any: [[{ fact: "weather" }]] }]), null);
  assertEquals(
    cleanBuiltRules(Array.from({ length: MAX_BUILT + 1 }, (_, i) => ({ ...good, id: `r${i}` }))),
    null,
  );
  assertEquals(storedBuilt([good, { ...other, any: [[{ fact: "weather" }]] }, null]), [good]);
  assertEquals(storedBuilt(undefined), []);
});

Deno.test("never and rather are their own kinds of busy time, merged", () => {
  const rules = [
    rule("never", [[weekday(1)]]),
    rule("never", [[weekday(2)]]),
    rule("rather", [[weekday(3)]]),
    rule("prefer", [[weekday(4)]]),
  ];
  assertEquals(
    builtBlocks(
      rules,
      FOOTBALL,
      new Date("2027-04-05T03:00:00Z"),
      new Date("2027-04-12T03:00:00Z"),
    ),
    [
      { start: "2027-04-05T03:00:00.000Z", end: "2027-04-07T03:00:00.000Z", priority: "never" },
      { start: "2027-04-07T03:00:00.000Z", end: "2027-04-08T03:00:00.000Z", priority: "skip" },
    ],
  );
});

Deno.test("a date is preferred when most of it is as they like it", () => {
  const evenings = [rule("prefer", [[clock("17:00", "05:00")]])];
  const date = (from: string, to: string) => ({
    start: Date.parse(`2027-04-07T${from}:00+02:00`),
    end: Date.parse(`2027-04-07T${to}:00+02:00`),
  });
  const dates = [date("18:00", "20:00"), date("16:00", "18:00"), date("14:00", "18:00")];
  assertEquals(preferred(evenings, FOOTBALL, dates), [true, true, false]);
  assertEquals(preferred([rule("never", [[weekday(1)]])], FOOTBALL, dates), [false, false, false]);
});

Deno.test("what a fixed kind says as well becomes one, with the same times", () => {
  const [from, to] = [new Date("2027-04-05T03:00:00Z"), new Date("2027-04-12T03:00:00Z")];
  const dates: Test = { fact: "dates", from: "2027-04-07", to: "2027-04-08" };
  for (const [any, kind] of [
    [[weekday(5)], "dayFree"],
    [[clock("05:00", "10:00"), weekday(6, 7)], "notBefore"],
    [[clock("05:00", "10:00")], "notBefore"],
    [[clock("22:00", "05:00"), weekday(1)], "notAfter"],
    [[clock("01:00", "05:00"), weekday(5)], "notAfter"],
    [[dates], "quiet"],
    [[dates, clock("17:00", "05:00")], "quiet"],
  ] as [Test[], string][]) {
    const built = rule("never", [any]);
    const fixed = asFixedKind(built);
    assertEquals(fixed?.kind, kind);
    const merged = (list: { start: string; end: string }[]) =>
      list.map((b) => [b.start, b.end]).filter(([s], i, all) => i === 0 || all[i - 1][1] !== s)
        .length;
    const taken = (list: { start: string; end: string }[]) =>
      list.reduce(
        (sum, b) =>
          sum +
          Math.min(Date.parse(b.end), to.getTime()) -
          Math.max(Date.parse(b.start), from.getTime()),
        0,
      );
    const [a, b] = [
      builtBlocks([built], FOOTBALL, from, to),
      ruleBlocks([fixed!], [], [], from, to),
    ];
    assertEquals([taken(a), merged(a)], [taken(b), merged(b)], kind);
  }
  for (const r of [
    rule("never", [[group, weekday(5)]]),
    rule("never", [[weekday(5)]], [[group]]),
    rule("never", [[clock("12:00", "17:00")]]),
    rule("prefer", [[weekday(5)]]),
    rule("never", [[weekday(5)], [weekday(6)]]),
  ]) {
    assertEquals(asFixedKind(r), null);
  }
});

Deno.test("a year for a full group with every rule used is quick", () => {
  const rules = Array.from({ length: MAX_BUILT }, (_, i) =>
    rule(
      "never",
      [[weekday((i % 7) + 1), clock("05:00", `${10 + (i % 10)}:00`), group]],
      [[{ fact: "parity", odd: i % 2 === 0 }]],
    ),
  );
  const [from, to] = [new Date("2027-04-01T00:00:00Z"), new Date("2028-05-01T00:00:00Z")];
  const started = performance.now();
  const days = new Days(from.getTime(), to.getTime());
  for (let person = 0; person < 10; person++) builtBlocks(rules, FOOTBALL, from, to, days);
  // Well under this on any machine; a search must never wait for rules.
  assertEquals(performance.now() - started < 2000, true);
});

Deno.test("who is coming: one of them, all of them, and so many", () => {
  const all: Moments = [[0, 9e15]];
  const coming = (...ids: string[]) =>
    new Map(
      ["anna", "mikkel"].map((id) => [
        id,
        ids.includes(id) ? { yes: all, may: all } : { yes: [], may: [] },
      ]),
    );
  const at = "2027-04-07 18:00-20:00";
  const onlyMikkel = rule("never", [
    [{ fact: "coming", people: ["mikkel"], all: false, not: true }],
  ]);
  assertEquals(onlyMikkel.except, [[{ fact: "coming", people: ["mikkel"], all: false }]]);
  assertEquals(takes(onlyMikkel, at, { ...FOOTBALL, coming: coming("mikkel") }), false);
  assertEquals(takes(onlyMikkel, at, { ...FOOTBALL, coming: coming("anna") }), true);
  assertEquals(takes(onlyMikkel, at), false, "nobody knows yet, so nothing is taken");
  assertEquals(takes(onlyMikkel, at, FAMILY), true, "he isn't in that group");
  const both = { fact: "coming", people: ["mikkel", "anna"], all: true };
  const either = { ...both, all: false };
  assertEquals(
    takes(rule("never", [[]], [[both]]), at, { ...FOOTBALL, coming: coming("anna") }),
    true,
  );
  assertEquals(
    takes(rule("never", [[]], [[either]]), at, { ...FOOTBALL, coming: coming("anna") }),
    false,
  );
  // The person themself is one of "us", and not one of "two of them".
  const few = rule("never", [[{ fact: "comingCount", min: 1, max: 2 }]]);
  assertEquals(takes(few, at, { ...FOOTBALL, coming: coming("anna") }), true);
  assertEquals(takes(few, at, { ...FOOTBALL, coming: coming("anna", "mikkel") }), false);
  assertEquals(takes(few, at), false);
  const twoOf = { fact: "comingCount", min: 2, max: 2, of: ["anna", "mikkel"] };
  assertEquals(
    takes(rule("never", [[]], [[twoOf]]), at, { ...FOOTBALL, coming: coming("anna") }),
    true,
  );
});

Deno.test("a rule never says no because a certain person is coming", () => {
  const coming = { fact: "coming", people: ["jonas"], all: false };
  const bad = (any: unknown[], except: unknown[] = [], effect = "never") =>
    cleanBuilt({ id: "r", effect, any, except }) === null;
  assertEquals(bad([[coming]]), true);
  assertEquals(bad([[coming]], [], "rather"), true);
  assertEquals(bad([[coming, { fact: "comingCount", min: 1, max: 2 }]]), true, "just me and Jonas");
  assertEquals(bad([[]], [[{ ...coming, not: true }]]), true);
  assertEquals(bad([[{ fact: "comingCount", min: 1, max: 2, of: ["jonas", "ida"] }]]), true);
  assertEquals(bad([[{ ...coming, not: true }]]), false, "only if Jonas is there");
  assertEquals(bad([[{ fact: "comingCount", min: 0, max: 1, of: ["jonas", "ida"] }]]), false);
  assertEquals(bad([[{ fact: "comingCount", min: 9, max: 20 }]]), false, "a crowd is nobody");
  assertEquals(bad([[coming]], [], "prefer"), false);
});

Deno.test("counts turn round, and ones that say nothing are refused", () => {
  const not = (t: Record<string, unknown>) =>
    cleanBuilt({
      id: "r",
      effect: "prefer",
      any: [[{ ...t, not: true }], [weekday(1)]],
      except: [],
    })?.any[0][0];
  assertEquals(not({ fact: "comingCount", min: 1, max: 3 }), {
    fact: "comingCount",
    min: 4,
    max: 20,
  });
  assertEquals(not({ fact: "comingCount", min: 2, max: 3, of: ["a", "b", "c"] }), {
    fact: "comingCount",
    min: 0,
    max: 1,
    of: ["a", "b", "c"],
  });
  for (const t of [
    { fact: "comingCount", min: 1, max: 20 },
    { fact: "comingCount", min: 0, max: 2, of: ["a", "b"] },
    { fact: "comingCount", min: 3, max: 3, of: ["a", "b"] },
    { fact: "coming", people: [], all: false },
    { fact: "state", state: "" },
  ])
    assertEquals(cleanBuilt({ id: "r", effect: "never", any: [[t]], except: [] }), null);
});

Deno.test("a state holds on its days, and takes nothing while it has none", () => {
  const exams = rule("never", [[{ fact: "state", state: "exams" }]]);
  const childFree = rule("never", [[{ fact: "state", state: "exams" }]], [[weekday(6)]]);
  const states = (when: Test[][]) => ({ ...FOOTBALL, states: new Map([["exams", when]]) });
  const january: Test = { fact: "dates", from: "2028-01-10", to: "2028-01-20" };
  assertEquals(takes(exams, "2028-01-12 18:00-20:00", states([[january]])), true);
  assertEquals(takes(exams, "2028-01-25 18:00-20:00", states([[january]])), false);
  assertEquals(takes(childFree, "2028-01-15 18:00-20:00", states([[january]])), false);
  assertEquals(takes(exams, "2028-01-12 18:00-20:00", states([])), false);
  assertEquals(takes(exams, "2028-01-12 18:00-20:00"), false, "a deleted one");
  // "Only during it" takes nothing either, until we know when it is.
  const only = rule("never", [[]], [[{ fact: "state", state: "exams" }]]);
  assertEquals(takes(only, "2028-01-25 18:00-20:00", states([])), false);
  assertEquals(takes(only, "2028-01-25 18:00-20:00", states([[january]])), true);
});

Deno.test(
  "a time of day turned round keeps its small hours, and cleaning twice changes nothing",
  () => {
    const rule = cleanBuilt({
      id: "r",
      effect: "never",
      any: [
        [
          { fact: "clock", from: "12:00", to: "01:00", not: true },
          { fact: "weekday", days: [5] },
        ],
      ],
      except: [],
    })!;
    assertEquals(cleanBuilt(rule), rule);
  },
);
