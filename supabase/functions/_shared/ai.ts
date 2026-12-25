/**
 * Casy's AI skills (#111): every call to Anthropic goes through runSkill(),
 * so each skill only brings what is its own (its prompt, its answer's shape,
 * how the answer is read, its words for failure) and shares the rest:
 *
 *  - a daily budget per person and skill, under one ceiling for all calls
 *    together that protects the bill (claim_ai_skill_call, ai_budgets
 *    migration). A call is claimed before Anthropic is asked, so a failed
 *    call counts too: a loop of failures can't run up the bill;
 *  - the call itself: Claude Haiku, effort low, a JSON schema for the answer;
 *  - what it used, recorded on its row (tokens only, never text);
 *  - one set of answers for what goes wrong.
 *
 * A skill's text is built by its own module (planAi.ts, categorizeAi.ts),
 * which says what is sent and treats the answer as untrusted input.
 */
// Only the types here: the library is loaded when a skill is run, so the calls
// that never ask the AI don't wait for it on a cold start (#330).
import type Anthropic from "npm:@anthropic-ai/sdk@0.132.1";

import { aiContentAllowed, aiTesterAllowed, CONTENT_NOT_ALLOWED } from "./aiAccess.ts";
import { requireEnv } from "./env.ts";
import { HttpError } from "./http.ts";
import type { Db } from "./supabaseAdmin.ts";

export const AI_MODEL = "claude-haiku-5-5";

/** Every call together, per day in Danish time: the ceiling over all budgets. */
export const GLOBAL_DAILY_AI_CALLS = 3000;

/**
 * Once the day's calls reach this many, the skills marked `spareOnly` stop for
 * the day (#235), so the rest of the ceiling stays for what makes the suggested
 * dates good: reading people's calendars and what an event will cost them.
 */
export const SPARE_ONLY_DAILY_AI_CALLS = 1200;

/**
 * Admins and AI testers get this many times each skill's daily budget:
 * testing re-runs everything (a reset, a sign-in again, the consent switched
 * off and on each label every title afresh), which an ordinary day never
 * does. The ceiling for everyone together still holds.
 */
export const TESTER_BUDGET_FACTOR = 10;

export type Skill =
  | "plan-ai"
  | "calendar-categorize"
  | "event-label"
  | "event-relabel"
  | "event-profile"
  | "event-asks"
  | "travel-place"
  | "entries-ai"
  | "rules-ai"
  | "reason-ai"
  | "trip-legs";

/**
 * Each skill's budget, and whether someone is waiting on the page (one quick
 * retry) or it runs in the background (more patience).
 */
export const SKILLS: Record<
  Skill,
  { perPersonPerDay: number; waiting: boolean; spareOnly?: boolean }
> = {
  "plan-ai": { perPersonPerDay: 10, waiting: true, spareOnly: true },
  // Runs once per new calendar; more than a few a day means something loops.
  "calendar-categorize": { perPersonPerDay: 5, waiting: false },
  // A first run is a few batches of 50 titles; after that only new titles.
  "event-label": { perPersonPerDay: 20, waiting: false },
  // One event the person said was labelled wrong, with what they wrote.
  "event-relabel": { perPersonPerDay: 20, waiting: true },
  // Once per event set up (cached per name, place, note and timing).
  "event-profile": { perPersonPerDay: 40, waiting: true },
  // What a plan is, for the rules that ask (#295): once per name, place and note, then kept.
  "event-asks": { perPersonPerDay: 40, waiting: true },
  // Where a plan is, for rules about how long it takes to get there (#305): once per name and place, then kept.
  "travel-place": { perPersonPerDay: 40, waiting: true },
  // Tell Casy (#116): a go at saying when you're away or busy, and each correction of it.
  "entries-ai": { perPersonPerDay: 10, waiting: true, spareOnly: true },
  // Say your rules (#66): a go at saying them, and each correction of it.
  "rules-ai": { perPersonPerDay: 10, waiting: true, spareOnly: true },
  // Why you can't (#66): one go per vote, and a correction or two.
  "reason-ai": { perPersonPerDay: 10, waiting: true, spareOnly: true },
  // Trip detection (#115): only travel events, a batch of 50 each; after the first run only new ones.
  "trip-legs": { perPersonPerDay: 10, waiting: false },
};

/** How many of the day's calls, from everyone together, a skill may run under. */
export function dailyCeiling(skill: Skill): number {
  return SKILLS[skill].spareOnly ? SPARE_ONLY_DAILY_AI_CALLS : GLOBAL_DAILY_AI_CALLS;
}

/**
 * Haiku 5.5's list price in dollars per million tokens, for the admin
 * overview's estimate: input and output, cache reads at a tenth of input and
 * cache writes at 1.25 times it.
 */
export const PRICE_PER_MILLION = { input: 0.1, output: 0.5 };

export interface Usage {
  input: number;
  output: number;
  cacheRead?: number;
  cacheWrite?: number;
}

/** What a number of tokens costs, in dollars (an estimate from list prices). */
export function estimateCost(usage: Usage): number {
  const { input, output } = PRICE_PER_MILLION;
  return (
    (usage.input * input +
      usage.output * output +
      (usage.cacheRead ?? 0) * input * 0.1 +
      (usage.cacheWrite ?? 0) * input * 1.25) /
    1_000_000
  );
}

/** What a skill says when it fails, in English (translated in i18n.ts). */
export interface SkillMessages {
  /** This person used their calls for the skill today. */
  usedUp: string;
  /** Every call for today is taken, by everyone together. */
  allUsedUp: string;
  /** Anthropic couldn't be reached, or answered with an error. */
  unavailable: string;
  /** The answer couldn't be read as the skill's answer. */
  unreadable: string;
}

export interface SkillCall<T> {
  skill: Skill;
  system: string;
  message: string;
  schema: Record<string, unknown>;
  /** The skill's answer from the model's, or null if it can't be read. */
  read: (stopReason: string | null, text: string | undefined) => T | null;
  messages: SkillMessages;
  maxTokens?: number;
  /**
   * Ask once more when the answer is cut off at maxTokens. For skills whose
   * answers are short, where running out of room means the model went in a
   * loop (it repeats itself inside the JSON now and then), not that the
   * answer was long.
   */
  retryIfCutOff?: boolean;
  /** "medium" for a skill that has to reason; "low" when not said. */
  effort?: "low" | "medium";
}

/** What the model is asked, so a test can stand in for Anthropic. */
export type CreateMessage = (
  params: Anthropic.MessageCreateParamsNonStreaming,
  options: { maxRetries: number; timeout: number },
) => Promise<Anthropic.Message>;

const anthropic: CreateMessage = async (params, options) => {
  const { default: Anthropic } = await import("npm:@anthropic-ai/sdk@0.132.1");
  const client = new Anthropic({ apiKey: requireEnv("ANTHROPIC_API_KEY"), ...options });
  return client.messages.create(params);
};

/**
 * What a skill asks the model, exactly: shared by runSkill and the eval sets
 * (supabase/evals), so what is measured is what runs.
 */
export function skillRequest(
  call: Pick<SkillCall<unknown>, "system" | "message" | "schema" | "maxTokens" | "effort">,
): Anthropic.MessageCreateParamsNonStreaming {
  return {
    model: AI_MODEL,
    max_tokens: call.maxTokens ?? 4000,
    // Thinking is billed as output: a short think is plenty for most.
    output_config: {
      effort: call.effort ?? "low",
      format: { type: "json_schema", schema: call.schema },
    },
    system: call.system,
    messages: [{ role: "user", content: call.message }],
  };
}

type Claim = { id: number; userLeft: number } | { exhausted: "user" | "global" };

/**
 * Run one skill for `profileId`: check they may use AI, claim a call, ask
 * the model, record what it used, and read the answer. Throws an HttpError with the skill's words
 * for every way it can fail; `userLeft` is how many of the skill's calls the
 * person has left today.
 */
export async function runSkill<T>(
  db: Pick<Db, "rpc" | "from">,
  profileId: string,
  call: SkillCall<T>,
  create: CreateMessage = anthropic,
): Promise<{ result: T; userLeft: number }> {
  const { results, userLeft } = await runSkillTimes(db, profileId, call, 1, create);
  return { result: results[0], userLeft };
}

/**
 * The same, asked `times` times at once: every answer that could be read, at
 * least one, for a skill that compares them (builtRulesAi.ts). One go of the
 * person's budget and one of the day's calls, whatever it asks; the tokens of
 * all of them are recorded. One that fails is only missed when all do.
 */
export async function runSkillTimes<T>(
  db: Pick<Db, "rpc" | "from">,
  profileId: string,
  call: SkillCall<T>,
  times: number,
  create: CreateMessage = anthropic,
): Promise<{ results: T[]; userLeft: number }> {
  if (!(await aiContentAllowed(db, profileId))) throw new HttpError(403, CONTENT_NOT_ALLOWED);
  const budget = SKILLS[call.skill];
  const factor = (await aiTesterAllowed(db, profileId)) ? TESTER_BUDGET_FACTOR : 1;
  const { data, error } = await db.rpc("claim_ai_skill_call", {
    p_skill: call.skill,
    p_profile_id: profileId,
    p_user_limit: budget.perPersonPerDay * factor,
    p_global_limit: dailyCeiling(call.skill),
  });
  if (error) throw error;
  const claim = data as Claim;
  if ("exhausted" in claim) {
    throw new HttpError(
      429,
      claim.exhausted === "user" ? call.messages.usedUp : call.messages.allUsedUp,
    );
  }

  const ask = async () => {
    try {
      return await create(
        skillRequest(call),
        // In the background a long answer may take its time: a minute, one
        // retry, two minutes in all, inside the function's own time limit
        // (30 s, three tries, timed out labelling a batch of 46, #132).
        budget.waiting ? { maxRetries: 1, timeout: 20_000 } : { maxRetries: 1, timeout: 60_000 },
      );
    } catch (err) {
      console.error(`${call.skill}: Anthropic call failed`, err);
      throw new HttpError(503, call.messages.unavailable);
    }
  };
  const answers: Anthropic.Message[] = [];
  const finish = async () => {
    const first = await ask();
    answers.push(first);
    if (!call.retryIfCutOff || first.stop_reason !== "max_tokens") return first;
    console.warn(`${call.skill}: answer cut off, asking once more`);
    const second = await ask();
    answers.push(second);
    return second;
  };
  const asked = await Promise.allSettled(Array.from({ length: times }, finish));
  const finished = asked.flatMap((a) => (a.status === "fulfilled" ? [a.value] : []));
  if (finished.length === 0) throw (asked[0] as PromiseRejectedResult).reason;

  // What the call used (every ask, when it took more), for the cost. Not
  // worth failing the answer over.
  const total = (pick: (u: Anthropic.Usage) => number | null | undefined) =>
    answers.reduce<number | null>((sum, a) => {
      const n = pick(a.usage);
      return n === null || n === undefined ? sum : (sum ?? 0) + n;
    }, null);
  const { error: usageError } = await db
    .from("ai_calls")
    .update({
      input_tokens: total((u) => u.input_tokens),
      output_tokens: total((u) => u.output_tokens),
      cache_read_tokens: total((u) => u.cache_read_input_tokens),
      cache_write_tokens: total((u) => u.cache_creation_input_tokens),
    })
    .eq("id", claim.id);
  if (usageError) console.error(`${call.skill}: couldn't record usage`, usageError);

  const results = finished.flatMap((answer) => {
    const text = answer.content.find((block) => block.type === "text")?.text;
    const result = call.read(answer.stop_reason, text);
    if (result !== null) return [result];
    console.warn(`${call.skill}: answer couldn't be read (stop_reason ${answer.stop_reason})`);
    return [];
  });
  if (results.length === 0) throw new HttpError(422, call.messages.unreadable);
  return { results, userLeft: claim.userLeft };
}

/** One row of ai_usage(): a skill's calls and tokens today and over 30 days. */
export interface UsageRow {
  skill: string;
  calls_today: number;
  calls_30d: number;
  input_tokens_today: number;
  output_tokens_today: number;
  input_tokens_30d: number;
  output_tokens_30d: number;
}

/** Admin mode's view of the AI's use: per skill, with what it cost, and today's total. */
export interface AiUsage {
  today: number;
  limit: number;
  skills: {
    skill: string;
    today: number;
    last30Days: number;
    costToday: number;
    cost30Days: number;
  }[];
}

export function usageSummary(rows: UsageRow[]): AiUsage {
  const skills = rows.map((r) => ({
    skill: r.skill,
    today: Number(r.calls_today),
    last30Days: Number(r.calls_30d),
    costToday: estimateCost({
      input: Number(r.input_tokens_today),
      output: Number(r.output_tokens_today),
    }),
    cost30Days: estimateCost({
      input: Number(r.input_tokens_30d),
      output: Number(r.output_tokens_30d),
    }),
  }));
  return {
    today: skills.reduce((sum, s) => sum + s.today, 0),
    limit: GLOBAL_DAILY_AI_CALLS,
    skills,
  };
}
