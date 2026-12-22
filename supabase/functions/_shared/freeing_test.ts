import { assertEquals } from "jsr:@std/assert@1";

import { type BuiltRule, cleanBuilt, Days } from "./builtRules.ts";
import { freeByRules } from "./freeing.ts";
import { asksOf } from "./namedTime.ts";
import { sayRule } from "./saidRule.ts";

// The week of Monday 5 April 2027, Danish summer time (UTC+2).
const days = new Days(Date.parse("2027-04-05T03:00:00Z"), Date.parse("2027-04-12T03:00:00Z"));
const iso = (local: string) => new Date(local.replace(" ", "T") + ":00+02:00").toISOString();
const block = (
  day: number,
  from: string,
  to: string,
  more: { priority?: string; category?: string } = {},
) => ({
  start: iso(`2027-04-0${day} ${from}`),
  end: iso(`2027-04-0${day} ${to}`),
  ...more,
});
const hours = (blocks: { start: string; end: string }[]) =>
  blocks.map((b) =>
    [b.start, b.end]
      .map((x) => new Date(Date.parse(x) + 2 * 3_600_000).toISOString().slice(8, 16))
      .join("-"),
  );

const gym = { fact: "named", kinds: [], words: ["gym"], night: false, when: "during", days: 0 };
const old = { fact: "group", groups: ["old"] };
const can = (any: object[][], except: object[][] = []) =>
  cleanBuilt({ id: "r", effect: "can", any, except });
const names = {
  groups: new Map([["old", "Den gamle bande"]]),
  people: new Map(),
  states: new Map(),
};

/** What is left of `blocks`, planning for `groupId`, when the phone found the gym on Tuesday 17 to 18:30. */
function left(rule: BuiltRule, blocks: ReturnType<typeof block>[], groupId = "old", phone = true) {
  const named = new Map(
    asksOf([rule]).map((a) => [
      a.key,
      [
        {
          start: Date.parse(iso("2027-04-06 17:00")),
          end: Date.parse(iso("2027-04-06 18:30")),
        },
      ],
    ]),
  );
  const context = { groupId, memberIds: ["me"], now: 0, named };
  const pinned = (b: { priority?: string }) => b.priority === "away";
  return hours(freeByRules(blocks, [rule], context, days, { pinned, phone: () => phone }));
}

Deno.test("a named thing gives way to the group it is about, and to no other", () => {
  const rule = can([[gym, old]])!;
  assertEquals(left(rule, [block(6, "17:00", "18:30")]), []);
  assertEquals(left(rule, [block(6, "17:00", "18:30")], "other"), ["06T17:00-06T18:30"]);
  assertEquals(left(rule, [block(7, "17:00", "18:30")]), ["07T17:00-07T18:30"]);
});

Deno.test("only the thing's own time is freed from what it is stored together with", () => {
  const rule = can([[gym, old]])!;
  // Work until five and the gym after it are one block in the calendar.
  assertEquals(left(rule, [block(6, "09:00", "18:30")]), ["06T09:00-06T17:00"]);
  assertEquals(left(rule, [block(6, "17:00", "18:30", { priority: "never" })]), []);
  assertEquals(left(rule, [block(6, "17:00", "18:30", { priority: "away" })]).length, 1);
  // Another calendar's block at that hour may be something else.
  assertEquals(left(rule, [block(6, "17:00", "18:30")], "old", false).length, 1);
});

Deno.test("nothing is freed until the phone has answered", () => {
  const rule = can([[gym, old]])!;
  const blocks = [block(6, "17:00", "18:30")];
  const context = { groupId: "old", memberIds: ["me"], now: 0 };
  const which = { pinned: () => false, phone: () => true };
  assertEquals(freeByRules(blocks, [rule], context, days, which), blocks);
});

Deno.test("without a named thing the calendar gives way, but not what is never skipped", () => {
  const rule = can(
    [[old, { fact: "weekday", days: [2] }]],
    [[{ fact: "clock", from: "05:00", to: "12:00" }]],
  )!;
  assertEquals(left(rule, [block(6, "09:00", "18:30"), block(7, "09:00", "10:00")]), [
    "06T09:00-06T12:00",
    "07T09:00-07T10:00",
  ]);
  assertEquals(left(rule, [block(6, "13:00", "14:00", { priority: "never" })]).length, 1);
});

Deno.test("work gives way in every calendar that is for work", () => {
  const rule = can([[{ ...gym, words: [], kinds: ["work"] }, old]])!;
  const work = block(7, "09:00", "16:00", { category: "work" });
  assertEquals(left(rule, [work, block(7, "17:00", "18:00")], "old", false), ["07T17:00-07T18:00"]);
});

Deno.test("a rule can't free everything, nor by asking what hangs on the freeing", () => {
  assertEquals(can([[]]), null);
  assertEquals(can([[]], [[old]]), null);
  assertEquals(can([[{ fact: "coming", people: ["a"], all: false }]]), null);
  assertEquals(can([[old, { fact: "emptyDay" }]]), null);
  assertEquals(can([[old, { fact: "answer", question: "Er du frisk?" }]]), null);
});

Deno.test("what is a thing's alone is asked for apart, and only for a rule that frees", () => {
  const free = can([[gym, old]])!;
  const never = cleanBuilt({ ...free, id: "n", effect: "never" })!;
  assertEquals(
    asksOf([free, never]).map((a) => a.alone ?? false),
    [true, false],
  );
});

Deno.test("it is said as what you can", () => {
  assertEquals(
    sayRule(can([[gym, old]])!, names, "da"),
    'Du kan godt mødes med Den gamle bande mens du har "Gym" i din kalender',
  );
  assertEquals(
    sayRule(can([[old]])!, names, "en"),
    "You can meet with Den gamle bande, even when your calendar is busy",
  );
});
