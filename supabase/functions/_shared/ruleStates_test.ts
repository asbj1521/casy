import { assertEquals } from "jsr:@std/assert@1";

import { cleanBuilt } from "./builtRules.ts";
import { cleanState, cleanStates, firstEnd, type RuleState, withoutPast } from "./ruleStates.ts";

const dates = (from: string, to: string) => ({ fact: "dates" as const, from, to });
const state = (id: string, when: unknown[][]): RuleState => {
  const clean = cleanState({ id, name: id, when });
  if (!clean) throw new Error("not a state");
  return clean;
};

Deno.test("a state has a name and calendar days, or none yet", () => {
  assertEquals(cleanState({ id: "a", name: "  Eksamen ", when: [] }), {
    id: "a",
    name: "Eksamen",
    when: [],
  });
  const bad = [
    { id: "a", name: " ", when: [] },
    { id: "a", name: "x", when: [[]] },
    { id: "a", name: "x", when: [[{ fact: "group", groups: ["g"] }]] },
    { id: "a", name: "x", when: [[{ fact: "state", state: "b" }]] },
    { id: "a", name: "x", when: [[{ fact: "coming", people: ["p"], all: false }]] },
    { id: "a b", name: "x", when: [] },
  ];
  for (const s of bad) assertEquals(cleanState(s), null, JSON.stringify(s));
  assertEquals(cleanStates([state("a", []), state("a", [])]), null);
});

Deno.test("days that have passed go, and a state nobody asks about with them", () => {
  const now = Date.parse("2028-01-22T10:00:00Z");
  const rule = cleanBuilt({
    id: "r",
    effect: "never",
    any: [[{ fact: "state", state: "asked" }]],
  })!;
  const past = dates("2028-01-10", "2028-01-20");
  const states = [
    state("asked", [[past]]),
    state("unasked", [[past]]),
    state("both", [[past], [dates("2028-02-01", "2028-02-02")]]),
    state("weekly", [[{ fact: "parity", odd: true }]]),
    state("dayless", []),
    // Its last night ends this morning.
    state("yesterday", [[dates("2028-01-20", "2028-01-21")]]),
  ];
  assertEquals(
    withoutPast(states, [rule], now).map((s) => [s.id, s.when.length]),
    [
      ["asked", 0],
      ["both", 1],
      ["weekly", 1],
      ["dayless", 0],
      ["yesterday", 1],
    ],
  );
  assertEquals(firstEnd(states), "2028-01-20");
  assertEquals(firstEnd([state("weekly", [[{ fact: "parity", odd: true }]])]), null);
});
