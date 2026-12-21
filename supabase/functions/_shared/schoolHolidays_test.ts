import { assertEquals } from "jsr:@std/assert@1";
import {
  asksWinterWeek,
  builtBlocks,
  type BuiltRule,
  cleanBuilt,
  type Context,
  Days,
} from "./builtRules.ts";
import { cleanState, statesById } from "./ruleStates.ts";
import { said, sayRule } from "./saidRule.ts";
import {
  cleanSchoolTest,
  SCHOOL_HOLIDAYS,
  schoolHoliday,
  schoolSpans,
  type SchoolHoliday,
  winterWeekOf,
} from "./schoolHolidays.ts";

const iso = (ms: number) => new Date(ms).toISOString().slice(0, 10);
const span = (name: SchoolHoliday, year: number, week: 7 | 8 = 7) =>
  schoolHoliday(name, year, week).map(iso);

Deno.test(
  "Copenhagen's own plans: every day off is in it, and the school days around it aren't",
  () => {
    // First and last weekday off, as kk.dk gives them.
    const plans: [SchoolHoliday, number, string, string][] = [
      ["autumn", 2026, "2026-10-12", "2026-10-16"],
      ["christmas", 2026, "2026-12-21", "2027-01-01"],
      ["winter", 2027, "2027-02-15", "2027-02-19"],
      ["easter", 2027, "2027-03-22", "2027-03-29"],
      ["summer", 2027, "2027-06-26", "2027-08-06"],
      ["autumn", 2027, "2027-10-18", "2027-10-22"],
      ["christmas", 2027, "2027-12-20", "2027-12-31"],
      ["winter", 2028, "2028-02-14", "2028-02-18"],
      ["easter", 2028, "2028-04-10", "2028-04-17"],
      ["summer", 2028, "2028-06-24", "2028-08-04"],
    ];
    const DAY = 86_400_000;
    const schoolDay = (ms: number) => new Date(ms).getUTCDay() % 6 !== 0;
    for (const [name, year, first, last] of plans) {
      const [start, end] = schoolHoliday(name, year, 7);
      const off: string[] = [];
      for (let day = start; day <= end; day += DAY) if (schoolDay(day)) off.push(iso(day));
      const theirs: string[] = [];
      for (let day = Date.parse(first); day <= Date.parse(last); day += DAY) {
        if (schoolDay(day)) theirs.push(iso(day));
      }
      assertEquals(off, theirs, `${name} ${year}`);
    }
  },
);

Deno.test("each starts on a Saturday, with the weekend before", () => {
  assertEquals(span("autumn", 2027), ["2027-10-16", "2027-10-24"]);
  assertEquals(span("winter", 2027), ["2027-02-13", "2027-02-21"]);
  assertEquals(span("winter", 2027, 8), ["2027-02-20", "2027-02-28"]);
  for (const name of SCHOOL_HOLIDAYS) {
    for (let year = 2026; year < 2050; year++) {
      const [start, end] = schoolHoliday(name, year, 8);
      assertEquals(new Date(start).getUTCDay(), 6, `${name} ${year}`);
      assertEquals(end > start, true);
    }
  }
});

Deno.test("Christmas always holds Christmas Eve to New Year's Day", () => {
  for (let year = 2026; year < 2050; year++) {
    const [from, to] = span("christmas", year);
    assertEquals(from < `${year}-12-24` && from >= `${year}-12-17`, true, from);
    assertEquals(to > `${year + 1}-01-01` && to <= `${year + 1}-01-05`, true, to);
  }
});

Deno.test("so many days before or after one", () => {
  const near = (when: "before" | "after", days: number, name: SchoolHoliday) =>
    schoolSpans(
      { fact: "schoolHoliday", when, days, names: [name] },
      { from: 2027, to: 2027 },
      [7],
    );
  const has = (list: { from: string; to: string }[], from: string, to: string) =>
    assertEquals(
      list.some((s) => s.from === from && s.to === to),
      true,
      JSON.stringify(list),
    );
  has(near("before", 7, "summer"), "2027-06-19", "2027-06-25");
  has(near("after", 1, "christmas"), "2027-01-04", "2027-01-04");
});

Deno.test(
  "cleaned: all of them is any, an unknown name is refused, the days are kept in reach",
  () => {
    const clean = (t: Record<string, unknown>) => cleanSchoolTest({ names: [], days: 0, ...t });
    assertEquals(clean({ when: "on", days: 4, names: ["winter", "autumn"] }), {
      fact: "schoolHoliday",
      when: "on",
      days: 0,
      names: ["autumn", "winter"],
    });
    assertEquals(clean({ when: "on", names: [...SCHOOL_HOLIDAYS] })?.names, []);
    assertEquals(clean({ when: "on", names: ["whitsun"] }), null);
    assertEquals(clean({ when: "before" }), null);
    assertEquals(clean({ when: "before", days: 32 }), null);
    assertEquals(clean({ when: "during" }), null);
  },
);

Deno.test("a winter week is one from 5 to 12", () => {
  assertEquals([7, 8, 9, 5, 12, 4, 13, 7.5, "7", null].map(winterWeekOf), [
    7,
    8,
    9,
    5,
    12,
    null,
    null,
    null,
    null,
    null,
  ]);
});

// ---------------------------------------------------------------------------
// In a rule.

// Friday 1 January 2027, noon in Denmark.
const now = Date.parse("2027-01-01T11:00:00Z");
const rule = (any: unknown[], except: unknown[] = [], effect = "never"): BuiltRule =>
  cleanBuilt({ id: "r", effect, any, except })!;
const school = (names: string[], when = "on", days = 0) => ({
  fact: "schoolHoliday",
  when,
  days,
  names,
});
/** Whether a rule takes the evening of each of these days. */
const evenings = (
  r: BuiltRule,
  winterWeek: 7 | 8 | null,
  days: string[],
  states?: Context["states"],
) =>
  days.map((day) => {
    const [from, to] = [`${day}T17:00:00Z`, `${day}T19:00:00Z`].map((t) => new Date(t));
    const context = { groupId: "g", memberIds: ["me"], now, winterWeek, states };
    return builtBlocks([r], context, from, to).length > 0;
  });

Deno.test("the winter holiday takes the picked week, and neither until one is picked", () => {
  const never = rule([[school(["winter"])]]);
  const days = ["2027-02-17", "2027-02-24", "2027-03-03"];
  assertEquals(evenings(never, 7, days), [true, false, false]);
  assertEquals(evenings(never, 8, days), [false, true, false]);
  assertEquals(evenings(never, null, days), [false, false, false]);
  // The same days worked out once are not used for someone with the other week.
  const both = new Days(now, now + 90 * 86_400_000);
  const held = (winterWeek: 7 | 8 | null) =>
    both.truth(never.any[0][0], { groupId: null, memberIds: [], now, winterWeek }).yes.length;
  assertEquals([held(7), held(null), held(8), held(null)], [1, 0, 1, 0]);
});

Deno.test(
  "only in the school holidays: the other weeks are taken, and an unpicked winter week isn't",
  () => {
    const only = rule([[]], [[school([])]]);
    const days = ["2027-02-03", "2027-02-17", "2027-02-24", "2027-03-24", "2027-07-14"];
    assertEquals(evenings(only, 8, days), [true, true, false, false, false]);
    assertEquals(evenings(only, null, days), [true, false, false, false, false]);
  },
);

Deno.test("a period of your life can be a school holiday", () => {
  const theirs = cleanState({ id: "s", name: "The kids are here", when: [[school(["winter"])]] })!;
  const states = statesById([theirs]);
  const never = rule([[{ fact: "state", state: "s" }]]);
  assertEquals(evenings(never, 7, ["2027-02-17", "2027-02-24"], states), [true, false]);
  assertEquals(asksWinterWeek(never, states), true);
  assertEquals(asksWinterWeek(rule([[school(["summer"])]]), states), false);
});

Deno.test("said in both languages, with the days it is about", () => {
  const names = { groups: new Map(), people: new Map(), states: new Map() };
  const say = (r: BuiltRule) => (["da", "en"] as const).map((lang) => sayRule(r, names, lang));
  assertEquals(say(rule([[school(["autumn"])]])), [
    "Aldrig i efterårsferien",
    "Never in the autumn holiday",
  ]);
  assertEquals(say(rule([[]], [[school([])]])), [
    "Kun i skoleferierne",
    "Only in the school holidays",
  ]);
  assertEquals(say(rule([[school(["summer"], "before", 7)]], [], "rather")), [
    "Helst ikke i ugen før sommerferien",
    "Rather not in the week before the summer holiday",
  ]);
  assertEquals(say(rule([[school([], "after", 1)]])), [
    "Aldrig dagen efter en skoleferie",
    "Never the day after a school holiday",
  ]);
  const shown = (r: BuiltRule, winterWeek: 7 | 8 | null) => {
    const context = { groupId: null, memberIds: ["me"], now, winterWeek };
    const { depends, next } = said(r, { ...names, winterWeek }, [context], now, "da");
    return [depends, next[0] ?? null];
  };
  assertEquals(shown(rule([[school(["winter"])]]), 8), [null, "2027-02-20"]);
  assertEquals(shown(rule([[school(["winter"])]]), null), ["winterWeek", null]);
  // What is certain without the week is still shown.
  assertEquals(shown(rule([[school(["winter", "easter"])]]), null), ["winterWeek", "2027-03-20"]);
  assertEquals(shown(rule([[school(["autumn"])]]), null), [null, "2027-10-16"]);
});
