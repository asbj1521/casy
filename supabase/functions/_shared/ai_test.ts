import { assertEquals, assertRejects } from "jsr:@std/assert@1";

import {
  estimateCost,
  dailyCeiling,
  GLOBAL_DAILY_AI_CALLS,
  SPARE_ONLY_DAILY_AI_CALLS,
  runSkill,
  runSkillTimes,
  SKILLS,
  TESTER_BUDGET_FACTOR,
  usageSummary,
  type CreateMessage,
  type SkillCall,
} from "./ai.ts";
import { aiContentAllowed, CONSENT_VERSION, CONTENT_NOT_ALLOWED } from "./aiAccess.ts";
import { HttpError } from "./http.ts";
import type { Db } from "./supabaseAdmin.ts";

/**
 * A database that answers the claim with `claim`, says whether the person has
 * said yes to the AI, and remembers the claim and the usage written.
 */
function fakeDb(claim: unknown, yes = true, tester = false) {
  const calls: { rpc?: Record<string, unknown>; usage?: Record<string, unknown>; id?: unknown } =
    {};
  const db = {
    rpc: (_fn: string, args: Record<string, unknown>) => {
      calls.rpc = args;
      return Promise.resolve({ data: claim, error: null });
    },
    from: () => ({
      select: () => ({
        eq: () => ({
          maybeSingle: () =>
            Promise.resolve({
              data: yes ? { profile_id: "u", tester, version: CONSENT_VERSION } : null,
              error: null,
            }),
        }),
      }),
      update: (values: Record<string, unknown>) => ({
        eq: (_column: string, id: unknown) => {
          calls.usage = values;
          calls.id = id;
          return Promise.resolve({ error: null });
        },
      }),
    }),
  } as unknown as Pick<Db, "rpc" | "from">;
  return { db, calls };
}

const call: SkillCall<string> = {
  skill: "plan-ai",
  system: "system",
  message: "message",
  schema: { type: "object" },
  read: (stop, text) => (stop === "end_turn" && text ? text : null),
  messages: { usedUp: "yours", allUsedUp: "everyone's", unavailable: "down", unreadable: "huh" },
};

const answering =
  (text: string, stop = "end_turn"): CreateMessage =>
  () =>
    Promise.resolve({
      stop_reason: stop,
      content: [{ type: "text", text }],
      usage: { input_tokens: 120, output_tokens: 30, cache_read_input_tokens: 0 },
    } as never);

Deno.test("a call claims the skill's budget for the person, under the ceiling", async () => {
  const { db, calls } = fakeDb({ id: 7, userLeft: 12 });
  const answer = await runSkill(db, "user-1", call, answering("ok"));
  assertEquals(answer, { result: "ok", userLeft: 12 });
  assertEquals(calls.rpc, {
    p_skill: "plan-ai",
    p_profile_id: "user-1",
    p_user_limit: SKILLS["plan-ai"].perPersonPerDay,
    p_global_limit: SPARE_ONLY_DAILY_AI_CALLS,
  });
  assertEquals(calls.id, 7);
  assertEquals(calls.usage, {
    input_tokens: 120,
    output_tokens: 30,
    cache_read_tokens: 0,
    cache_write_tokens: null,
  });
});

Deno.test("an AI tester gets a larger budget per skill, under the same ceiling", async () => {
  const { db, calls } = fakeDb({ id: 8, userLeft: 199 }, true, true);
  await runSkill(db, "tester-1", call, answering("ok"));
  assertEquals(calls.rpc?.p_user_limit, SKILLS["plan-ai"].perPersonPerDay * TESTER_BUDGET_FACTOR);
  assertEquals(calls.rpc?.p_global_limit, SPARE_ONLY_DAILY_AI_CALLS);
});

Deno.test("the AI library is loaded when a skill runs, and asks Anthropic (#330)", async () => {
  const [realFetch, key] = [globalThis.fetch, Deno.env.get("ANTHROPIC_API_KEY")];
  const asked: string[] = [];
  // Stands in for Anthropic: nothing is sent.
  globalThis.fetch = (input) => {
    asked.push(new URL(input instanceof Request ? input.url : input).pathname);
    const message = {
      type: "message",
      role: "assistant",
      stop_reason: "end_turn",
      content: [{ type: "text", text: "ok" }],
      usage: { input_tokens: 1, output_tokens: 1 },
    };
    return Promise.resolve(Response.json(message));
  };
  Deno.env.set("ANTHROPIC_API_KEY", "made-up");
  try {
    const { result } = await runSkill(fakeDb({ id: 7, userLeft: 12 }).db, "user-1", call);
    assertEquals([result, asked], ["ok", ["/v1/messages"]]);
  } finally {
    globalThis.fetch = realFetch;
    if (key === undefined) Deno.env.delete("ANTHROPIC_API_KEY");
    else Deno.env.set("ANTHROPIC_API_KEY", key);
  }
});

Deno.test("a used-up budget says whose, and never asks the model", async () => {
  let asked = false;
  const create: CreateMessage = () => {
    asked = true;
    return answering("ok")({} as never, { maxRetries: 0, timeout: 0 });
  };
  for (const [exhausted, message] of [
    ["user", "yours"],
    ["global", "everyone's"],
  ]) {
    const { db } = fakeDb({ exhausted });
    const err = await assertRejects(() => runSkill(db, "u", call, create), HttpError);
    assertEquals([err.status, err.message], [429, message]);
  }
  assertEquals(asked, false);
});

Deno.test("a failed call or an unreadable answer gets the skill's words", async () => {
  const down: CreateMessage = () => Promise.reject(new Error("network"));
  const failed = await assertRejects(
    () => runSkill(fakeDb({ id: 1, userLeft: 0 }).db, "u", call, down),
    HttpError,
  );
  assertEquals([failed.status, failed.message], [503, "down"]);

  // Still recorded: the call was made and paid for.
  const { db, calls } = fakeDb({ id: 2, userLeft: 0 });
  const unread = await assertRejects(
    () => runSkill(db, "u", call, answering("cut off", "max_tokens")),
    HttpError,
  );
  assertEquals([unread.status, unread.message], [422, "huh"]);
  assertEquals(calls.id, 2);
});

Deno.test("someone waiting gets one quick retry; the background more patience", async () => {
  const seen: { maxRetries: number; timeout: number }[] = [];
  const create: CreateMessage = (params, options) => {
    seen.push(options);
    return answering("ok")(params, options);
  };
  await runSkill(fakeDb({ id: 1, userLeft: 1 }).db, "u", call, create);
  await runSkill(
    fakeDb({ id: 2, userLeft: 1 }).db,
    "u",
    { ...call, skill: "calendar-categorize" },
    create,
  );
  assertEquals(seen, [
    { maxRetries: 1, timeout: 20_000 },
    { maxRetries: 1, timeout: 60_000 },
  ]);
});

Deno.test("the cost estimate follows the list price", () => {
  // A million in and a million out: $0.10 + $0.50.
  assertEquals(estimateCost({ input: 1_000_000, output: 1_000_000 }), 0.6);
  assertEquals(estimateCost({ input: 0, output: 0, cacheRead: 1_000_000 }), 0.01);
});

Deno.test("the usage summary adds up today's calls and prices each skill", () => {
  const usage = usageSummary([
    {
      skill: "calendar-categorize",
      calls_today: 1,
      calls_30d: 4,
      input_tokens_today: 1000,
      output_tokens_today: 200,
      input_tokens_30d: 4000,
      output_tokens_30d: 800,
    },
    {
      skill: "plan-ai",
      calls_today: 3,
      calls_30d: 10,
      input_tokens_today: 0,
      output_tokens_today: 0,
      input_tokens_30d: 1_000_000,
      output_tokens_30d: 0,
    },
  ]);
  assertEquals(usage.today, 4);
  assertEquals(usage.limit, GLOBAL_DAILY_AI_CALLS);
  assertEquals(usage.skills[0].costToday, (1000 * 0.1 + 200 * 0.5) / 1_000_000);
  assertEquals(usage.skills[1].cost30Days, 0.1);
});

Deno.test(
  "someone who has not said yes is refused before anything is claimed or asked",
  async () => {
    let asked = false;
    const create: CreateMessage = (params, options) => {
      asked = true;
      return answering("ok")(params, options);
    };
    const { db, calls } = fakeDb({ id: 1, userLeft: 1 }, false);
    const err = await assertRejects(() => runSkill(db, "someone", call, create), HttpError);
    assertEquals([err.status, err.message], [403, CONTENT_NOT_ALLOWED]);
    assertEquals([asked, calls.rpc], [false, undefined]);
  },
);

Deno.test("admins may always use AI, with no yes or row of their own", async () => {
  const admin = "11111111-1111-4111-8111-111111111111";
  const before = Deno.env.get("ADMIN_USER_IDS");
  Deno.env.set("ADMIN_USER_IDS", admin);
  try {
    assertEquals(await aiContentAllowed(fakeDb(null, false).db, admin), true);
    assertEquals(await aiContentAllowed(fakeDb(null, false).db, "someone-else"), false);
    assertEquals(await aiContentAllowed(fakeDb(null, true).db, "someone-else"), true);
  } finally {
    if (before === undefined) Deno.env.delete("ADMIN_USER_IDS");
    else Deno.env.set("ADMIN_USER_IDS", before);
  }
});

Deno.test(
  "an answer cut off is asked once more when the skill says so, and both are counted",
  async () => {
    const replies = [answering("loop", "max_tokens"), answering("ok")];
    let asked = 0;
    const create: CreateMessage = (params, options) => replies[asked++](params, options);
    const { db, calls } = fakeDb({ id: 7, userLeft: 12 });
    const answer = await runSkill(db, "user-1", { ...call, retryIfCutOff: true }, create);
    assertEquals(answer, { result: "ok", userLeft: 12 });
    assertEquals(asked, 2);
    assertEquals(calls.usage?.output_tokens, 60);

    // Without it, or when the second is cut off too, the skill's words.
    asked = 0;
    await assertRejects(
      () => runSkill(fakeDb({ id: 8, userLeft: 3 }).db, "user-1", call, create),
      HttpError,
      "huh",
    );
    assertEquals(asked, 1);
    asked = 0;
    const twice: CreateMessage = (params, options) => {
      asked++;
      return answering("loop", "max_tokens")(params, options);
    };
    await assertRejects(
      () =>
        runSkill(
          fakeDb({ id: 9, userLeft: 3 }).db,
          "user-1",
          { ...call, retryIfCutOff: true },
          twice,
        ),
      HttpError,
      "huh",
    );
    assertEquals(asked, 2);
  },
);

Deno.test("what makes the suggested dates good keeps the whole ceiling (#235)", () => {
  for (const skill of [
    "event-label",
    "event-relabel",
    "event-profile",
    "calendar-categorize",
    "trip-legs",
  ] as const) {
    assertEquals(dailyCeiling(skill), GLOBAL_DAILY_AI_CALLS);
  }
});

Deno.test("creating from words stops first, leaving room for the rest (#235)", () => {
  for (const skill of ["plan-ai", "entries-ai", "rules-ai", "reason-ai"] as const) {
    assertEquals(dailyCeiling(skill), SPARE_ONLY_DAILY_AI_CALLS);
  }
  assertEquals(SPARE_ONLY_DAILY_AI_CALLS < GLOBAL_DAILY_AI_CALLS, true);
});

Deno.test(
  "asked several times at once, it is one call, and one failure is only missed",
  async () => {
    const texts = ["a", "b"];
    let n = 0;
    const create: CreateMessage = (params, options) => {
      const text = texts[n++];
      return text ? answering(text)(params, options) : Promise.reject(new Error("network"));
    };
    const { db, calls } = fakeDb({ id: 9, userLeft: 3 });
    const read = { ...call, read: (_: string | null, text: string | undefined) => text ?? null };
    const { results, userLeft } = await runSkillTimes(db, "u", read, 3, create);
    assertEquals([results, userLeft], [["a", "b"], 3]);
    // Both that answered were paid for.
    assertEquals(calls.usage?.input_tokens, 240);

    const down: CreateMessage = () => Promise.reject(new Error("network"));
    const failed = await assertRejects(
      () => runSkillTimes(fakeDb({ id: 1, userLeft: 0 }).db, "u", call, 3, down),
      HttpError,
    );
    assertEquals(failed.status, 503);
  },
);
