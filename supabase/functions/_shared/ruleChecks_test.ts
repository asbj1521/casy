import { assertEquals } from "jsr:@std/assert@1";
import { type BuiltRule, cleanBuilt, Days, type Test } from "./builtRules.ts";
import type { EventInfo } from "./eventAsks.ts";
import { checkDate } from "./ruleChecks.ts";
import { type Answer, answered } from "./whoComes.ts";

const now = Date.parse("2027-03-28T10:00:00Z");
const hour = (h: number) => `2027-04-07T${String(h).padStart(2, "0")}:00:00.000Z`;
const days = new Days(Date.parse(hour(10)), Date.parse(hour(22)));

function rule(any: unknown[], except: unknown[] = [], effect = "never"): BuiltRule {
  const clean = cleanBuilt({ id: "r", effect, any, except });
  if (!clean) throw new Error("not a rule");
  return clean;
}
const only = (...people: string[]) => rule([[]], [[{ fact: "coming", people, all: false }]]);

const date = { start: Date.parse(hour(16)), end: Date.parse(hour(18)) };
const unmet = (
  rules: BuiltRule[],
  answers: Record<string, Answer>,
  invited = ["me", "anders", "ida"],
) => {
  const others = ["anders", "ida"];
  const coming = answered(others, new Set(invited), (id) => answers[id], days.range);
  const context = { groupId: "g", memberIds: ["me", ...others], now, coming };
  return checkDate(rules, context, date, days).find((f) => f.kind === "unmet") ?? null;
};

Deno.test("once people answer, a rule is told when it no longer fits", () => {
  assertEquals(unmet([only("anders")], {}), null);
  assertEquals(unmet([only("anders")], { anders: "maybe", ida: "declined" }), null);
  assertEquals(unmet([only("anders")], { anders: "declined" })?.missing, ["anders"]);
  assertEquals(unmet([only("anders")], {}, ["me", "ida"])?.missing, ["anders"], "never asked");
  const few = rule([[{ fact: "comingCount", min: 1, max: 2 }]]);
  assertEquals(unmet([few], { anders: "declined" })?.missing, []);
  assertEquals(unmet([few], { anders: "accepted", ida: "accepted" }), null);
});

Deno.test("not told of what was so whatever anyone answers, or only rather not", () => {
  const wednesday: Test = { fact: "weekday", days: [3] };
  const always = rule([
    [wednesday],
    [{ fact: "coming", people: ["anders"], all: false, not: true }],
  ]);
  assertEquals(unmet([always], { anders: "declined" }), null);
  const rather = { ...only("anders"), effect: "rather" as const };
  assertEquals(unmet([rather], { anders: "declined" }), null);
});

const PAID = { fact: "answer", question: "Er du blevet betalt?" };
const found = (
  rules: BuiltRule[],
  answers: Record<string, boolean> = {},
  told: Record<string, Answer> = {},
  event?: EventInfo,
) => {
  const coming = answered(["jonas"], new Set(["me", "jonas"]), (id) => told[id], days.range);
  const context = {
    groupId: "g",
    memberIds: ["me", "jonas"],
    now,
    coming,
    event,
    answers: new Map(Object.entries(answers)),
  };
  return checkDate(rules, context, date, days).map(({ kind, question, answer }) =>
    kind === "question" ? [question, answer] : kind,
  );
};

Deno.test("a question is asked while its answer decides, and a no then turns the rule", () => {
  const paid = rule([[]], [[PAID]]);
  assertEquals(found([paid]), [["Er du blevet betalt?", undefined]]);
  assertEquals(found([paid], { "er du blevet betalt": true }), [["Er du blevet betalt?", true]]);
  assertEquals(found([paid], { "er du blevet betalt": false }), [
    ["Er du blevet betalt?", false],
    "unmet",
  ]);
});

Deno.test("no question where the answer changes nothing, and each only once", () => {
  // The date is a Wednesday.
  const fridays = rule([[{ fact: "weekday", days: [5] }, PAID]]);
  assertEquals(found([fridays]), []);
  const wednesdays = rule([[{ fact: "weekday", days: [3] }]], [[PAID]]);
  assertEquals(found([wednesdays, rule([[]], [[PAID]])]).length, 1);
});

Deno.test("asked first and told: only where the rule certainly holds", () => {
  const late: Test = { fact: "clock", from: "17:00", to: "05:00" };
  // 16 to 18 in UTC is 18 to 20 in Denmark.
  assertEquals(found([rule([[late]], [], "ask")]), ["ask"]);
  assertEquals(found([rule([[{ fact: "dark" }, { fact: "weekday", days: [4] }]], [], "tell")]), []);
});

Deno.test("never just me and Jonas: told once he is the only other one coming", () => {
  const two = rule(
    [
      [
        { fact: "coming", people: ["jonas"], all: false },
        { fact: "comingCount", min: 1, max: 2 },
      ],
    ],
    [],
    "tell",
  );
  assertEquals(found([two]), []);
  assertEquals(found([two], {}, { jonas: "accepted" }), ["tell"]);
  assertEquals(found([two], {}, { jonas: "declined" }), []);
});

Deno.test("a rule about the plan is told where nobody could ask it while searching", () => {
  const dinner = rule([[{ fact: "event", is: ["dinner"], words: [] }]]);
  const info = (is: boolean | null): EventInfo => ({
    by: "jonas",
    minutes: 120,
    repeats: false,
    reads: new Map([["is:dinner", is]]),
  });
  assertEquals(found([dinner], {}, {}, info(true)), ["unmet"]);
  assertEquals(found([dinner], {}, {}, info(null)), []);
  assertEquals(found([dinner]), []);
});
