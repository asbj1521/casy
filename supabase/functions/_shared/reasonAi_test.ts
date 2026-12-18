import { assert, assertEquals, assertStringIncludes } from "jsr:@std/assert@1";

import {
  buildReasonMessage,
  MAX_SUGGESTED,
  readReasonText,
  REASON_SCHEMA,
  REASON_SYSTEM_PROMPT,
  reasonFromAnswer,
} from "./reasonAi.ts";
import { RULE_KINDS, RULES_SYSTEM_PROMPT } from "./rulesAi.ts";

/** 9 October 2026, noon in Copenhagen. */
const NOW = Date.parse("2026-10-09T10:00:00Z");
const read = (answer: unknown, stop = "end_turn") =>
  reasonFromAnswer(stop, JSON.stringify(answer), NOW);

Deno.test("a line for the suggester, and the rules it passes the checks of", () => {
  const answer = read({
    kind: "work",
    line: "Jeg har eksamen de næste to uger",
    rules: [
      { kind: "quiet", strength: "never", from: "2026-10-09", to: "2026-10-22", evenings: false },
      { kind: "quiet", strength: "never", from: "2025-10-09", to: "2025-10-22", evenings: false },
    ],
  });
  assertEquals(answer?.reason, { kind: "work", line: "Jeg har eksamen de næste to uger" });
  assertEquals(
    answer?.rules.map((r) => r.kind),
    ["quiet"],
  );
});

Deno.test("no line is no answer, and the rules are few", () => {
  assertEquals(read({ kind: "work", line: "", rules: [] }), null);
  assertEquals(read({ kind: "lazy", line: "Nej", rules: [] }), null);
  assertEquals(read({ kind: "work", line: "Arbejde", rules: [] }, "max_tokens"), null);
  assertEquals(reasonFromAnswer("end_turn", "not json", NOW), null);
  const rules = [1, 2, 3, 4].map((d) => ({ kind: "dayFree", strength: "never", days: [d] }));
  assertEquals(read({ kind: "rest", line: "Ro", rules })?.rules.length, MAX_SUGGESTED);
});

Deno.test("only the text, the date and the language are sent", () => {
  assertEquals(readReasonText({ text: "  " }), null);
  assertEquals(
    buildReasonMessage("Jeg har eksamen", "da", NOW).split("\n").length,
    4,
    "the date, the language, a heading and the text",
  );
});

Deno.test("both skills explain the rules alike, and the schema is closed", () => {
  assertStringIncludes(REASON_SYSTEM_PROMPT, RULE_KINDS);
  assertStringIncludes(RULES_SYSTEM_PROMPT, RULE_KINDS);
  assert(!REASON_SYSTEM_PROMPT.includes("${"));
  assertEquals(REASON_SCHEMA.additionalProperties, false);
  assertEquals([...REASON_SCHEMA.required].sort(), Object.keys(REASON_SCHEMA.properties).sort());
});
