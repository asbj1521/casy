/**
 * What only the person can answer (#296, docs/rules-plan.md step 5): "only if
 * I've been paid", "only if my sister can babysit", "if Ben is driving". The
 * test is a question with a yes and a no, asked about one date at a time once
 * there is one. Until it is answered nobody knows, and that takes nothing away.
 */
import type { BuiltRule } from "./builtRules.ts";
import { cleanText } from "./text.ts";

/** True where the answer is yes. */
export type AnswerTest = { fact: "answer"; question: string };

export const MAX_QUESTION = 100;

/** The test as stored, always ending in a question mark; null when it asks nothing. */
export function cleanAnswerTest(t: Record<string, unknown>): AnswerTest | null {
  const words = cleanText(t.question, MAX_QUESTION)
    ?.normalize("NFC")
    .replace(/[\s?.!]+$/, "");
  if (!words || !/[\p{L}\p{N}]/u.test(words)) return null;
  return { fact: "answer", question: `${words[0].toUpperCase()}${words.slice(1)}?` };
}

/** What an answer is kept under: the same question asked by two rules is answered once. */
export const questionKey = (question: string): string =>
  question
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .trim();

/** The questions these rules ask, each once. */
export function questionsOf(rules: readonly Pick<BuiltRule, "any" | "except">[]): string[] {
  const all = rules
    .flatMap((r) => [...r.any, ...r.except].flat())
    .flatMap((t) => (t.fact === "answer" ? [t.question] : []));
  return [...new Map(all.map((q) => [questionKey(q), q])).values()];
}
