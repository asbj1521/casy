import { assert, assertEquals, assertStringIncludes } from "jsr:@std/assert@1";

import {
  buildRulesMessage,
  cleanProposal,
  MAX_PER_ANSWER,
  readRulesRequest,
  RULES_SCHEMA,
  RULES_SYSTEM_PROMPT,
  rulesFromAnswer,
} from "./rulesAi.ts";

/** 9 October 2026, noon in Copenhagen. */
const NOW = Date.parse("2026-10-09T10:00:00Z");

/** A rule as the model writes it: every field there, the unused ones empty. */
const wire = (fields: Record<string, unknown>) => ({
  strength: "never",
  time: "",
  days: [],
  from: "",
  to: "",
  evenings: false,
  minutes: 0,
  evening: "",
  morning: "",
  max: 0,
  ...fields,
});
const window = (fields: Record<string, unknown> = {}) => ({
  from: "2026-11-01",
  to: "2026-11-30",
  days: [5],
  start: "17:00",
  end: "23:00",
  includeNever: false,
  ...fields,
});
const bare = <T extends { id: string }>({ id, ...rest }: T) => {
  assert(/^[0-9a-f-]{36}$/.test(id));
  return rest;
};
const rules = (...list: Record<string, unknown>[]) =>
  cleanProposal({ rules: list.map(wire), windows: [], message: "" }, NOW).rules.map(
    bare as (r: { id: string }) => Record<string, unknown>,
  );
const windows = (...list: unknown[]) =>
  cleanProposal({ rules: [], windows: list, message: "" }, NOW).windows.map(bare);

Deno.test("the schema has no unions and every object is closed", () => {
  assert(!JSON.stringify(RULES_SCHEMA).includes("anyOf"));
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
  walk(RULES_SCHEMA);
});

Deno.test("every kind comes out as the app saves it, its unused fields gone", () => {
  assertEquals(
    rules(
      { kind: "notBefore", time: "10:00", days: [7, 6] },
      { kind: "notAfter", strength: "rather", time: "22", days: [1, 2, 3, 4, 5] },
      { kind: "dayFree", days: [7] },
      { kind: "quiet", from: "2027-01-01", to: "2027-01-14", evenings: true },
      { kind: "buffer", minutes: 30 },
      { kind: "perWeek", max: 2 },
      { kind: "earlyStart" },
      { kind: "restAfterLate", evening: "22:00", morning: "12:00" },
    ),
    [
      { kind: "notBefore", strength: "never", time: "10:00", days: [6, 7] },
      { kind: "notAfter", strength: "rather", time: "22:00", days: [1, 2, 3, 4, 5] },
      { kind: "dayFree", strength: "never", days: [7] },
      { kind: "quiet", strength: "never", from: "2027-01-01", to: "2027-01-14", evenings: true },
      { kind: "buffer", strength: "never", minutes: 30 },
      { kind: "perWeek", strength: "never", max: 2 },
      { kind: "earlyStart", strength: "never", evening: "22:00", morning: "09:00" },
      { kind: "restAfterLate", strength: "never", evening: "22:00", morning: "12:00" },
    ],
  );
});

Deno.test("times land on a quarter, buffers on one offered, midnight is 00:00", () => {
  assertEquals(
    rules(
      { kind: "notBefore", time: "9:07", days: [1] },
      { kind: "notBefore", time: "23:59", days: [1] },
      { kind: "notAfter", time: "24:00", days: [5] },
      { kind: "buffer", minutes: 50 },
    ).map((r) => r.time ?? r.minutes),
    ["09:00", "23:45", "00:00", 45],
  );
});

Deno.test("what isn't a rule is left out, never guessed at", () => {
  assertEquals(
    rules(
      { kind: "notBefore", time: "early", days: [6] },
      { kind: "notBefore", time: "00:00", days: [6] },
      { kind: "notBefore", time: "10:00", days: [] },
      { kind: "notBefore", time: "10:00", days: [8] },
      { kind: "dayFree", days: [1, 2, 3, 4, 5, 6, 7] },
      { kind: "quiet", from: "2026-09-01", to: "2026-09-14" },
      { kind: "quiet", from: "2026-12-14", to: "2026-12-01" },
      { kind: "quiet", from: "2026-12-01", to: "2028-12-01" },
      { kind: "buffer", minutes: 0 },
      { kind: "perWeek", max: 0 },
      { kind: "perWeek", max: 2, strength: "sometimes" },
      { kind: "someday" },
    ),
    [],
  );
  for (const junk of [null, "x", [], { rules: "x", windows: 3 }]) {
    assertEquals(cleanProposal(junk, NOW), { rules: [], windows: [], message: null });
  }
});

Deno.test("windows: hours or whole days, never half of them or one in the past", () => {
  assertEquals(windows(window(), window({ start: "", end: "" }), window({ end: "24:00" })), [
    {
      from: "2026-11-01",
      to: "2026-11-30",
      days: [5],
      includeNever: false,
      start: "17:00",
      end: "23:00",
    },
    { from: "2026-11-01", to: "2026-11-30", days: [5], includeNever: false },
    {
      from: "2026-11-01",
      to: "2026-11-30",
      days: [5],
      includeNever: false,
      start: "17:00",
      end: "23:45",
    },
  ]);
  assertEquals(
    windows(
      window({ end: "" }),
      window({ start: "22:00", end: "02:00" }),
      window({ from: "2026-09-01", to: "2026-09-30" }),
    ),
    [],
  );
});

Deno.test("the same rule twice is one, and an answer holds only so many", () => {
  const same = { kind: "dayFree", days: [7] };
  assertEquals(rules(same, same).length, 1);
  const many = Array.from({ length: 14 }, (_, i) => ({ kind: "perWeek", max: i + 1 }));
  assertEquals(rules(...many).length, MAX_PER_ANSWER);
});

Deno.test("the message is plain text without dashes; an answer with nothing is none", () => {
  const read = (answer: unknown, stop = "end_turn") =>
    rulesFromAnswer(stop, typeof answer === "string" ? answer : JSON.stringify(answer), NOW);
  assertEquals(
    read({ rules: [], windows: [], message: "Hvornår er din eksamen – ved du det?" })?.message,
    "Hvornår er din eksamen, ved du det?",
  );
  assertEquals(read({ rules: [], windows: [], message: "" }), null);
  assertEquals(read("not json"), null);
  assertEquals(read({ rules: [wire({ kind: "perWeek", max: 2 })] }, "max_tokens"), null);
});

Deno.test("a request is text, at most four earlier ones, and a proposal's valid parts", () => {
  assertEquals(readRulesRequest({ text: "  " }), null);
  assertEquals(readRulesRequest({ text: 4 }), null);
  assertEquals(readRulesRequest({ text: "a", earlier: ["1", "2", "3", "4", "5"] }), null);
  assertEquals(readRulesRequest({ text: "a", current: { rules: [], windows: [] } }), {
    text: "a",
    earlier: [],
    current: null,
  });
  const rule = { id: "a", kind: "dayFree" as const, strength: "never" as const, days: [7] };
  assertEquals(
    readRulesRequest({ text: "a", current: { rules: [rule, { id: "b" }], windows: [] } })?.current,
    { rules: [rule], windows: [] },
  );
});

Deno.test("only the text, the date, the language and the proposal are sent, without ids", () => {
  const message = buildRulesMessage(
    {
      text: "Højst to om ugen",
      earlier: ["Hold søndag fri"],
      current: {
        rules: [{ id: "secret-id", kind: "dayFree", strength: "never", days: [7] }],
        windows: [],
      },
    },
    "da",
    NOW,
  );
  assertStringIncludes(message, "Friday, 9 October 2026, Danish time (2026-10-09)");
  assertStringIncludes(message, "Danish.");
  assertStringIncludes(message, '"kind":"dayFree"');
  assertStringIncludes(message, "<description>Højst to om ugen</description>");
  assert(!message.includes("secret-id"));
});

Deno.test("the instructions name every kind", () => {
  for (const kind of RULES_SCHEMA.properties.rules.items.properties.kind.enum) {
    assertStringIncludes(RULES_SYSTEM_PROMPT, `"${kind}"`);
  }
});
