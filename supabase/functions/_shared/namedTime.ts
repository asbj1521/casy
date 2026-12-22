/**
 * A named thing in your own calendar (#301, docs/rules-plan.md step 3b): "not
 * the day after a night shift", "nothing three days before an exam", "when it
 * says Choir in my calendar".
 *
 * What an event is, or is called, only your phone knows, and that stays so.
 * The app asks which things your rules are about (`asksOf`), finds them among
 * its own events, by its labels or by a word in the title, and sends the
 * matching times alone (the account function's `rule-times`). They are kept
 * beside the rules (`personal_rules.named`), under a key made from the test,
 * replaced on every send and gone with the rule. Until the phone has answered,
 * a test is "don't know yet" and takes nothing away.
 */
import type { BuiltRule } from "./builtRules.ts";
import { KINDS, type Kind } from "./labelAi.ts";
import { firstDay, daysOf, type RuleDay, type Span } from "./ownTime.ts";
import { addDays, type Day, localAt } from "./personalRules.ts";
import { cleanText } from "./text.ts";

/** The labels a rule can be about: every one that says what a thing is. */
export const NAMED_KINDS = KINDS.filter(
  (k) => k !== "other" && k !== "unclear" && k !== "reminder",
);

export const NAMED_WHEN = ["during", "sameDay", "before", "after"] as const;
export type NamedWhen = (typeof NAMED_WHEN)[number];

/** Which things: of one of these kinds, or with one of these words in the title. */
export interface NamedAsk {
  kinds: Kind[];
  /** In small letters; a title has one when it stands in it as a whole word. */
  words: string[];
  /** Only those that last through the night. */
  night: boolean;
  /**
   * Only the time that is this thing's alone, with whatever else is on at the
   * same time cut away (#299): what a rule that frees it may free. Told by the
   * rule's effect (`cleanBuilt`), never by whoever sent it.
   */
  alone?: true;
}

export type NamedTest = NamedAsk & {
  fact: "named";
  /** While it is on, that day, or one of the `days` days before or after it. */
  when: NamedWhen;
  days: number;
};

const MAX_WORDS = 5;
const MAX_WORD = 40;
export const MAX_NAMED_DAYS = 14;

/** The test as stored, or null when anything about it is wrong. */
export function cleanNamed(t: Record<string, unknown>): NamedTest | null {
  if (!Array.isArray(t.kinds) || !Array.isArray(t.words)) return null;
  if (t.words.length > MAX_WORDS || typeof t.night !== "boolean") return null;
  const asked = t.kinds;
  if (!asked.every((k) => (NAMED_KINDS as readonly unknown[]).includes(k))) return null;
  const kinds = NAMED_KINDS.filter((k) => asked.includes(k));
  const words: string[] = [];
  for (const w of t.words) {
    const word = cleanText(w, MAX_WORD)?.normalize("NFC").toLowerCase();
    // A word with no letter or number in it stands in no title.
    if (!word || !/[\p{L}\p{N}]/u.test(word)) return null;
    words.push(word);
  }
  if (kinds.length + words.length === 0) return null;
  if (!NAMED_WHEN.includes(t.when as NamedWhen)) return null;
  const when = t.when as NamedWhen;
  const near = when === "before" || when === "after";
  const days = near ? t.days : 0;
  if (!Number.isInteger(days) || (days as number) < (near ? 1 : 0)) return null;
  if ((days as number) > MAX_NAMED_DAYS) return null;
  return {
    fact: "named",
    kinds,
    words: [...new Set(words)].sort(),
    night: t.night,
    when,
    days: days as number,
  };
}

/** What its times are kept under: the same for every test about the same things. */
export const namedKey = ({ kinds, words, night, alone }: NamedAsk): string =>
  JSON.stringify([kinds, words, night, ...(alone ? ["alone"] : [])]);

const testsIn = (rules: readonly Pick<BuiltRule, "any" | "except">[]): NamedTest[] =>
  rules.flatMap((r) =>
    [...r.any, ...r.except].flat().flatMap((t) => (t.fact === "named" ? [t] : [])),
  );

/** What the phone is asked to find for these rules, each thing once. */
export function asksOf(
  rules: readonly Pick<BuiltRule, "any" | "except">[],
): (NamedAsk & { key: string })[] {
  const asks = testsIn(rules).map(({ kinds, words, night, alone }) => ({
    kinds,
    words,
    night,
    ...(alone ? { alone } : {}),
  }));
  return [...new Map(asks.map((a) => [namedKey(a), { key: namedKey(a), ...a }])).values()];
}

/** The times found, by key; one that isn't there, the phone hasn't answered yet. */
export type NamedTimes = ReadonlyMap<string, readonly Span[]>;

/** Whether a rule asks about a named thing the phone hasn't told the times of. */
export const waitsForPhone = (
  rule: Pick<BuiltRule, "any" | "except">,
  named: NamedTimes | undefined,
): boolean => testsIn([rule]).some((t) => !named?.has(namedKey(t)));

const MAX_TIMES = 400;
const MINUTE_MS = 60_000;

/** As kept: minutes since 1970, to keep a year of shifts small. */
export type StoredNamed = Record<string, [number, number][]>;

/**
 * What the phone sent, for the things its owner's rules ask about, or null
 * when any of it is wrong. A key no rule asks about any more is left out.
 */
export function cleanTimes(value: unknown, asked: ReadonlySet<string>): StoredNamed | null {
  if (!Array.isArray(value) || value.length > 200) return null;
  const out: StoredNamed = {};
  for (const item of value) {
    if (typeof item !== "object" || item === null) return null;
    const { key, spans } = item as { key: unknown; spans: unknown };
    if (typeof key !== "string" || !Array.isArray(spans) || spans.length > MAX_TIMES) return null;
    const times: [number, number][] = [];
    for (const s of spans as { start: unknown; end: unknown }[]) {
      const [a, b] = [s?.start, s?.end];
      if (!Number.isSafeInteger(a) || !Number.isSafeInteger(b)) return null;
      if ((a as number) < 0 || (b as number) <= (a as number)) return null;
      times.push([Math.floor((a as number) / MINUTE_MS), Math.ceil((b as number) / MINUTE_MS)]);
    }
    if (asked.has(key)) out[key] = times;
  }
  return out;
}

/** The kept times of the things these rules still ask about. */
export function stillAsked(value: unknown, rules: readonly BuiltRule[]): StoredNamed {
  const kept = storedTimes(value);
  return Object.fromEntries(
    asksOf(rules).flatMap(({ key }) => {
      const spans = kept.get(key);
      return spans
        ? [[key, spans.map((s): [number, number] => [s.start / MINUTE_MS, s.end / MINUTE_MS])]]
        : [];
    }),
  );
}

/** Read back from storage: what is right of it, never a failure. */
export function storedTimes(value: unknown): Map<string, Span[]> {
  const out = new Map<string, Span[]>();
  if (typeof value !== "object" || value === null || Array.isArray(value)) return out;
  for (const [key, spans] of Object.entries(value)) {
    if (!Array.isArray(spans)) continue;
    out.set(
      key,
      spans.flatMap((s) =>
        Array.isArray(s) && Number.isFinite(s[0]) && Number.isFinite(s[1]) && s[1] > s[0]
          ? [{ start: s[0] * MINUTE_MS, end: s[1] * MINUTE_MS }]
          : [],
      ),
    );
  }
  return out;
}

/** Shorter than this it is one day's, however late it ends: a night shift is the evening it began. */
const ONE_DAY_MS = 20 * 60 * MINUTE_MS;

/** When a test about these times is true. */
export function namedMoments(
  test: NamedTest,
  spans: readonly Span[],
  days: readonly RuleDay[],
  zone: string,
): [number, number][] {
  if (test.when === "during") return spans.map((s) => [s.start, s.end]);
  const marked = new Set<string>();
  for (const s of spans) {
    const first = firstDay(s, zone);
    const all = s.end - s.start < ONE_DAY_MS ? [first.iso] : daysOf(s, zone);
    if (test.when === "sameDay") all.forEach((iso) => marked.add(iso));
    // A flight at two at night is that date's: the evening before it is the one just gone.
    const from = test.when === "before" ? localAt(s.start, zone).day : dayFrom(all[all.length - 1]);
    for (let n = 1; n <= test.days; n++) {
      marked.add(addDays(from, test.when === "before" ? -n : n).iso);
    }
  }
  return days.filter((d) => marked.has(d.iso)).map((d) => [d.start, d.end]);
}

function dayFrom(iso: string): Day {
  const [y, m, d] = iso.split("-").map(Number);
  // addDays reads only the date.
  return { y, m, d, iso, weekday: 1 };
}
