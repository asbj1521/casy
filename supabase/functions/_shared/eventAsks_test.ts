import { assertEquals } from "jsr:@std/assert@1";

import { builtBlocks, type BuiltRule, cleanBuilt, type Context } from "./builtRules.ts";
import { type EventInfo, eventAsksOf, needsPlan } from "./eventAsks.ts";
import {
  buildAsksMessage,
  eventInfo,
  type Plan,
  plainAnswers,
  readAsks,
  readPlan,
  readsOf,
} from "./eventReads.ts";
import { sayRule } from "./saidRule.ts";
import type { Db } from "./supabaseAdmin.ts";

const now = Date.parse("2027-03-28T10:00:00Z");
const [from, to] = [new Date("2027-04-07T16:00:00Z"), new Date("2027-04-07T18:00:00Z")]; // a Wednesday

function rule(any: unknown[], except: unknown[] = []): BuiltRule {
  const clean = cleanBuilt({ id: "r", effect: "never", any, except });
  if (!clean) throw new Error("not a rule: " + JSON.stringify({ any, except }));
  return clean;
}
const info = (
  over: Partial<EventInfo> & { is?: Record<string, boolean | null> } = {},
): EventInfo => ({
  by: "me",
  minutes: 120,
  repeats: false,
  reads: new Map(Object.entries(over.is ?? {})),
  ...over,
});
const takes = (r: BuiltRule, event?: EventInfo) => {
  const context: Context = { groupId: "g", memberIds: ["me", "mette"], now, event };
  return builtBlocks([r], context, from, to).length > 0;
};

const dinner = { fact: "event", is: ["dinner"], words: [] };
const weekend = { fact: "weekday", days: [6, 7] };

Deno.test(
  "dinner only at weekends: a dinner is taken, a coffee isn't, and don't know isn't either",
  () => {
    const r = rule([[dinner]], [[weekend]]);
    assertEquals(takes(r, info({ is: { "is:dinner": true } })), true);
    assertEquals(takes(r, info({ is: { "is:dinner": false } })), false);
    assertEquals(takes(r, info({ is: { "is:dinner": null } })), false);
    assertEquals(takes(r, undefined), false, "nobody said what is planned");
  },
);

Deno.test("only if it's free: what can't be told keeps the date", () => {
  const r = rule([[]], [[{ fact: "event", is: [], words: ["Free"] }]]);
  assertEquals(takes(r, info({ is: { "words:free": false } })), true);
  assertEquals(takes(r, info({ is: { "words:free": true } })), false);
  assertEquals(takes(r, info()), false);
});

Deno.test("how long, how often and who suggests it are known without the AI", () => {
  const long = rule([[{ fact: "length", min: 181, max: 43200 }]]);
  assertEquals(takes(long, info({ minutes: 180 })), false);
  assertEquals(takes(long, info({ minutes: 240 })), true);
  assertEquals(takes(long, info({ minutes: null })), false);
  const often = rule([[{ fact: "repeats" }]]);
  assertEquals(takes(often, info({ repeats: true })), true);
  assertEquals(takes(often, info()), false);
  const mette = rule([[{ fact: "weekday", days: [3] }]], [[{ fact: "by", people: ["mette"] }]]);
  assertEquals(takes(mette, info()), true);
  assertEquals(takes(mette, info({ by: "mette" })), false);
  assertEquals(needsPlan(mette), false);
  assertEquals(needsPlan(long), true);
});

Deno.test("no rule against whatever one person suggests: they could work it out", () => {
  const by = { fact: "by", people: ["jonas"] };
  assertEquals(cleanBuilt({ id: "r", effect: "never", any: [[by]], except: [] }), null);
  assertEquals(cleanBuilt({ id: "r", effect: "never", any: [[]], except: [[by]] }) !== null, true);
});

Deno.test("a test that says nothing, or something unknown, is no test", () => {
  const bad = [
    { fact: "event", is: [], words: [] },
    { fact: "event", is: ["brunchy"], words: [] },
    { fact: "event", is: ["dinner"], words: ["?!"] },
    { fact: "place", places: [] },
    { fact: "length", min: 0, max: 43200 },
    { fact: "length", min: 200, max: 100 },
  ];
  for (const t of bad) {
    assertEquals(cleanBuilt({ id: "r", effect: "never", any: [[t]], except: [] }), null);
  }
});

Deno.test("a plan is said the way people talk", () => {
  const names = { groups: new Map(), people: new Map([["m", "Mette"]]), states: new Map() };
  const both = (r: BuiltRule) => [sayRule(r, names, "da"), sayRule(r, names, "en")];
  assertEquals(both(rule([[dinner]], [[weekend]])), [
    "Aldrig når det er en middag, undtagen i weekenden",
    "Never when it is a dinner, except at weekends",
  ]);
  assertEquals(both(rule([[]], [[{ fact: "event", is: ["coffee"], words: ["gratis"] }]])), [
    'Kun når det er en kaffe eller "gratis" passer',
    'Only when it is a coffee or "gratis" fits',
  ]);
  assertEquals(both(rule([[{ fact: "length", min: 181, max: 43200 }]])), [
    "Aldrig når det varer over 3 timer",
    "Never when it lasts over 3 hours",
  ]);
  assertEquals(both(rule([[{ fact: "length", min: 0, max: 90 }]])), [
    "Aldrig når det varer højst 1 time og 30 minutter",
    "Never when it lasts at most 1 hour and 30 minutes",
  ]);
  assertEquals(both(rule([[]], [[{ fact: "by", people: ["m"] }]])), [
    "Kun når Mette foreslår det",
    "Only when Mette suggests it",
  ]);
  assertEquals(both(rule([[]], [[{ fact: "place", places: ["københavn"] }]])), [
    "Kun når stedet er København",
    "Only when the place is København",
  ]);
});

// ---------------------------------------------------------------------------
// Reading a plan.

const settings = { kind: "single", durationMinutes: 120, startHour: 18 };
const plan = (over: Partial<Plan> = {}): Plan => ({
  title: "Sushi",
  place: "",
  note: "",
  kind: "meeting",
  minutes: 120,
  repeats: false,
  ...over,
});

Deno.test("a plan as Planlæg sends it", () => {
  assertEquals(readPlan({ title: " Sushi ", place: null, settings }), plan());
  assertEquals(
    readPlan({
      title: "Skitur",
      settings: { kind: "trip", shape: { anchorDow: 5, spanDays: 3, startHour: 16, endHour: 18 } },
    }),
    plan({ title: "Skitur", kind: "trip", minutes: 2 * 1440 + 120 }),
  );
  assertEquals(
    readPlan({ title: "Kor", settings: { ...settings, repeat: { every: "week", clash: "meet" } } })
      ?.repeats,
    true,
  );
  assertEquals(readPlan(undefined), null);
  assertEquals(readPlan({ title: "Sushi", settings: {} }), null);
});

Deno.test("the AI gets the plan and the questions, never whose rule or when", () => {
  const message = buildAsksMessage(plan({ note: "Vi deler regningen" }), [
    { is: "dinner" },
    { words: "gratis" },
    { place: "københavn" },
  ]);
  assertEquals(
    message,
    'The plan:\n{"name":"Sushi","kind":"meeting","note":"Vi deler regningen"}\n\nIs it so that:\n' +
      "1. it is a dinner, an evening meal together\n" +
      '2. in their words: "gratis"\n' +
      '3. the place is, or is in: "københavn"',
  );
});

Deno.test("an answer left out, or in other words, is can't tell", () => {
  const read = readAsks([{ is: "dinner" }, { is: "party" }, { words: "gratis" }]);
  const answer = JSON.stringify({
    answers: [
      { number: 1, answer: "yes" },
      { number: 3, answer: "maybe" },
    ],
  });
  assertEquals(
    [...read("end_turn", answer)!],
    [
      ["is:dinner", true],
      ["is:party", null],
      ["words:gratis", null],
    ],
  );
  assertEquals(read("max_tokens", answer), null);
  assertEquals(read("end_turn", "{}"), null);
});

Deno.test("a name of our own, or none, is not worth asking about", () => {
  assertEquals(
    [...plainAnswers(plan({ title: "Evening" }), [{ is: "dinner" }, { words: "gratis" }])],
    [
      ["is:dinner", null],
      ["words:gratis", null],
    ],
  );
  assertEquals(plainAnswers(plan({ title: "Lunch" }), [{ is: "lunch" }]).get("is:lunch"), true);
  assertEquals(plainAnswers(plan({ title: "Hangout", note: "Sushi" }), [{ is: "dinner" }]).size, 0);
});

const KEY = btoa("k".repeat(32));

/** event_reads as a map, and who has said yes to the AI. */
function fakeDb(yes: string[], rows = new Map<string, string>()) {
  const db = {
    from: (table: string) => ({
      select: () => ({
        eq: (_: string, id: string) => ({
          maybeSingle: () =>
            Promise.resolve({
              data: table === "ai_consent" && yes.includes(id) ? { version: 99 } : null,
              error: null,
            }),
        }),
        in: (_: string, ids: string[]) => ({
          gt: () =>
            Promise.resolve({
              data: ids.filter((i) => rows.has(i)).map((id) => ({ id, answer: rows.get(id) })),
              error: null,
            }),
        }),
      }),
      upsert: (list: { id: string; answer: string }[]) => {
        for (const r of list) rows.set(r.id, r.answer);
        return Promise.resolve({ error: null });
      },
    }),
  } as unknown as Db;
  return { db, rows };
}

Deno.test("the same plan is read once, and nothing readable is kept", async () => {
  const { db, rows } = fakeDb(["me"]);
  let calls = 0;
  const run: Parameters<typeof readsOf>[5] = (_db, _by, call) => {
    calls++;
    const answers = [
      { number: 1, answer: "yes" },
      { number: 2, answer: "unknown" },
    ];
    return Promise.resolve({ result: call.read("end_turn", JSON.stringify({ answers }))! });
  };
  const asks = [{ is: "dinner" as const }, { words: "gratis" }];
  const first = await readsOf(db, "me", plan(), asks, KEY, run);
  const again = await readsOf(db, "me", plan({ minutes: 60 }), asks, KEY, run);
  assertEquals(calls, 1);
  assertEquals([...first], [...again]);
  assertEquals([...rows.values()], ["yes", "unknown"]);
  assertEquals(/sushi|gratis|dinner/i.test([...rows.keys()].join()), false);
  // Another plan is another question.
  await readsOf(db, "me", plan({ title: "Kaffe" }), asks, KEY, run);
  assertEquals(calls, 2);
});

Deno.test(
  "no yes to the AI, or an AI that is down, is can't tell and never a failed search",
  async () => {
    const run = () => Promise.reject(new Error("down"));
    const owners = [{ id: "mette", rules: [rule([[dinner]], [[weekend]])] }];
    const none = await eventInfo(fakeDb([]).db, "me", plan(), owners, () => KEY, run);
    assertEquals([none.minutes, none.reads.size], [120, 0]);
    const quiet = console.error;
    console.error = () => {};
    try {
      const down = await eventInfo(fakeDb(["me"]).db, "me", plan(), owners, () => KEY, run);
      assertEquals([down.minutes, down.reads.size], [120, 0]);
    } finally {
      console.error = quiet;
    }
  },
);

Deno.test("words from a rule go only with the yes of the one who said them", async () => {
  const owners = [
    { id: "mette", rules: [rule([[{ fact: "event", is: ["party"], words: ["gratis"] }]])] },
  ];
  const seen: string[] = [];
  const run: Parameters<typeof readsOf>[5] = (_db, _by, call) => {
    seen.push(call.message);
    return Promise.resolve({ result: call.read("end_turn", JSON.stringify({ answers: [] }))! });
  };
  await eventInfo(fakeDb(["me"]).db, "me", plan(), owners, () => KEY, run);
  await eventInfo(fakeDb(["me", "mette"]).db, "me", plan(), owners, () => KEY, run);
  assertEquals(
    seen.map((m) => m.includes("gratis")),
    [false, true],
  );
  assertEquals(seen[0].includes("it is a party"), true);
});

Deno.test("nobody told us what is planned: only who suggests it is known", async () => {
  const owners = [{ id: "mette", rules: [rule([[dinner]])] }];
  const none = await eventInfo(fakeDb(["me"]).db, "me", null, owners, () => KEY, null);
  assertEquals([none.by, none.minutes, none.repeats, none.reads.size], ["me", null, null, 0]);
  assertEquals(eventAsksOf(owners[0].rules), [{ is: "dinner" }]);
});
