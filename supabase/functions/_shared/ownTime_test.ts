import { assertEquals } from "jsr:@std/assert@1";

import { type BuiltRule, builtBlocks, cleanBuilt, Days, type Test } from "./builtRules.ts";
import type { OwnTime } from "./ownTime.ts";

// Monday 5 April 2027 to Sunday 2 May, Danish summer time (UTC+2).
const from = new Date("2027-04-05T03:00:00Z");
const to = new Date("2027-05-03T03:00:00Z");
const days = new Days(from.getTime(), to.getTime());
const now = Date.parse("2027-04-01T10:00:00Z");
/** "2027-04-07 18:00" in Danish time. */
const t = (local: string) => Date.parse(local.replace(" ", "T") + ":00+02:00");
const span = (a: string, b: string) => ({ start: t(a), end: t(b) });

const own: OwnTime = {
  busy: [
    // Work Monday to Wednesday the first week, from 08:00; Thursday from 07:00 at school.
    { ...span("2027-04-05 08:00", "2027-04-05 16:00"), work: "work" },
    { ...span("2027-04-06 08:00", "2027-04-06 16:00"), work: "work" },
    { ...span("2027-04-07 10:00", "2027-04-07 16:00"), work: "work" },
    { ...span("2027-04-08 07:00", "2027-04-08 12:00"), work: "school" },
    // A dentist on Friday.
    span("2027-04-09 09:00", "2027-04-09 10:00"),
  ],
  plans: [
    { ...span("2027-04-12 19:00", "2027-04-12 22:00"), groupId: "g-football" },
    { ...span("2027-04-13 19:00", "2027-04-14 01:00"), groupId: "g-family" },
    { ...span("2027-04-17 12:00", "2027-04-17 15:00"), groupId: "g-family" },
    { ...span("2027-04-24 12:00", "2027-04-24 15:00"), groupId: "g-football" },
  ],
  away: [span("2027-04-19 08:00", "2027-04-21 20:00")],
  known: new Set(["p-anna"]),
};

const context = { groupId: "g-family", memberIds: ["me", "p-anna", "p-bo"], now, own };

/** The days a rule of these tests takes, never. */
function taken(tests: unknown[], except: unknown[][] = [], ctx: object = context): string[] {
  const rule = cleanBuilt({ id: "r", effect: "never", any: [tests], except }) as BuiltRule;
  if (!rule) throw new Error("not a rule");
  const blocks = builtBlocks([rule], ctx as never, from, to, days);
  const out = new Set<string>();
  for (const b of blocks) {
    for (let ms = Date.parse(b.start); ms < Date.parse(b.end); ms += 3_600_000) {
      out.add(new Date(ms - 3 * 3_600_000).toISOString().slice(5, 10));
    }
  }
  return [...out].sort();
}

Deno.test("days with work or school, and the days off between them", () => {
  assertEquals(taken([{ fact: "workDay", kinds: ["work"] }]), ["04-05", "04-06", "04-07"]);
  assertEquals(taken([{ fact: "workDay", kinds: ["school"] }]), ["04-08"]);
  const off = taken([{ fact: "workDay", kinds: ["work", "school"], not: true }]);
  assertEquals(off.includes("04-05"), false);
  assertEquals(off.includes("04-09"), true);
});

Deno.test("a day with nothing at all in it", () => {
  const empty = taken([{ fact: "emptyDay" }]);
  for (const busy of ["04-05", "04-09", "04-12", "04-13", "04-19", "04-20", "04-21"])
    assertEquals(empty.includes(busy), false, busy);
  assertEquals(empty.includes("04-10"), true);
});

Deno.test("air around things: an hour after work", () => {
  const rule = cleanBuilt({
    id: "r",
    effect: "never",
    any: [[{ fact: "near", what: "work", before: 0, after: 60 }]],
    except: [],
  })!;
  const blocks = builtBlocks([rule], context, from, to, days);
  assertEquals(blocks[0], {
    start: new Date(t("2027-04-05 16:00")).toISOString(),
    end: new Date(t("2027-04-05 17:00")).toISOString(),
    priority: "never",
  });
  assertEquals(blocks.length, 4);
});

Deno.test("an early start the next day makes a short evening, with the clock", () => {
  const short = [
    { fact: "earlyNext", what: "work", before: "09:00" },
    { fact: "clock", from: "22:00", to: "05:00" },
  ];
  // Work at 08:00 on Monday and Tuesday, school at 07:00 Thursday: the evenings before.
  assertEquals(
    taken(short),
    ["04-04", "04-05", "04-07"].filter((d) => d >= "04-05"),
  );
});

Deno.test("the day after a late night", () => {
  assertEquals(taken([{ fact: "lateBefore", what: "plan", after: "23:00" }]), ["04-14"]);
  assertEquals(taken([{ fact: "lateBefore", what: "plan", after: "21:00" }]), ["04-13", "04-14"]);
});

Deno.test("plans already that week, weekend or month, and with the same group", () => {
  const atMost = (per: string, n: number, sameGroup = false) =>
    taken([
      { fact: "already", what: "plans", per, within: 0, atLeast: n, hours: false, sameGroup },
    ]);
  const week2 = ["04-12", "04-13", "04-14", "04-15", "04-16", "04-17", "04-18"];
  assertEquals(atMost("week", 2), week2, "two this week");
  assertEquals(atMost("week", 3), week2, "three: the 12th, 13th and 17th");
  assertEquals(atMost("week", 4), []);
  assertEquals(atMost("weekend", 1), ["04-17", "04-18", "04-24", "04-25"]);
  // Family: the week of the 12th has two family plans, the week of the 19th none.
  assertEquals(atMost("week", 2, true), week2, "family");
  assertEquals(atMost("month", 4).length, 26);
  assertEquals(
    taken([
      {
        fact: "already",
        what: "plans",
        per: "days",
        within: 3,
        atLeast: 1,
        hours: false,
        sameGroup: true,
      },
    ]),
    [
      "04-10",
      "04-11",
      "04-12",
      "04-13",
      "04-14",
      "04-15",
      "04-16",
      "04-17",
      "04-18",
      "04-19",
      "04-20",
    ],
  );
});

Deno.test("hours of plans in a week", () => {
  const hours = (n: number) =>
    taken([
      {
        fact: "already",
        what: "plans",
        per: "week",
        within: 0,
        atLeast: n,
        hours: true,
        sameGroup: false,
      },
    ]);
  assertEquals(hours(12).length, 7);
  assertEquals(hours(13), []);
});

Deno.test("not three evenings in a row", () => {
  assertEquals(taken([{ fact: "row", days: 3 }]), ["04-11", "04-14"]);
});

Deno.test("keep a free weekend a month", () => {
  // April's weekends: 3/4, 10/11, 17/18 (a plan), 24/25 (a plan). Two free.
  assertEquals(taken([{ fact: "keepFree", per: "weekend", keep: 1 }]), []);
  assertEquals(taken([{ fact: "keepFree", per: "weekend", keep: 2 }]), ["04-10", "04-11"]);
});

Deno.test("away, and the day you come home", () => {
  assertEquals(taken([{ fact: "away", when: "home" }]), ["04-21"]);
  assertEquals(taken([{ fact: "away", when: "after" }]), ["04-22"]);
  assertEquals(taken([{ fact: "away", when: "before" }]), ["04-18"]);
  assertEquals(taken([{ fact: "away", when: "during" }]), ["04-19", "04-20", "04-21"]);
});

Deno.test("only if someone I know is coming; never against them", () => {
  const known: Test = { fact: "knownComing" };
  assertEquals(cleanBuilt({ id: "r", effect: "never", any: [[known]], except: [] }), null);
  const only = cleanBuilt({ id: "r", effect: "never", any: [[]], except: [[known]] })!;
  const anna = new Map([["p-anna", { yes: [], may: [] }]]);
  const away = builtBlocks([only], { ...context, coming: anna }, from, to, days);
  assertEquals(away.length > 0, true, "Anna isn't coming, and she's the only one I know");
  const there = new Map([["p-anna", { yes: [days.range], may: [days.range] }]]);
  assertEquals(builtBlocks([only], { ...context, coming: there }, from, to, days), []);
});

Deno.test("without the person's time nothing is known, and nothing is taken", () => {
  const none = { ...context, own: undefined };
  assertEquals(taken([{ fact: "workDay", kinds: ["work"] }], [], none), []);
  assertEquals(taken([], [[{ fact: "emptyDay" }]], none), []);
});

Deno.test("what can't be: no air, a count of none, an unknown thing", () => {
  const bad = (test: unknown) =>
    cleanBuilt({ id: "r", effect: "never", any: [[test]], except: [] });
  assertEquals(bad({ fact: "near", what: "work", before: 0, after: 0 }), null);
  assertEquals(bad({ fact: "near", what: "dinner", before: 30, after: 0 }), null);
  assertEquals(
    bad({
      fact: "already",
      what: "busy",
      per: "week",
      within: 0,
      atLeast: 2,
      hours: false,
      sameGroup: true,
    }),
    null,
  );
  assertEquals(bad({ fact: "row", days: 1 }), null);
});

Deno.test("an all-day entry is about its own dates, not the evening before them", () => {
  const whole = { ...span("2027-04-10 00:00", "2027-04-11 00:00") };
  const ctx = {
    ...context,
    own: { ...own, busy: [{ ...whole, work: "work" }], plans: [], away: [whole] },
  };
  const day = (test: unknown) => taken([test], [], ctx);
  assertEquals(day({ fact: "workDay", kinds: ["work"] }), ["04-10"]);
  assertEquals(day({ fact: "away", when: "leave" }), ["04-10"]);
  assertEquals(day({ fact: "away", when: "before" }), ["04-09"]);
  assertEquals(day({ fact: "emptyDay" }).includes("04-09"), true);
  assertEquals(day({ fact: "lateBefore", what: "anything", after: "23:00" }), []);
  const busy = { fact: "already", what: "busy", per: "day", within: 0, atLeast: 1 };
  assertEquals(day({ ...busy, hours: false, sameGroup: false }), ["04-10"]);
});
