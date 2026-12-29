import { assertEquals } from "jsr:@std/assert@1";
import { readyIn, readyYes } from "../events/readyYes.ts";
import { aboutBusy, aboutTime, type BuiltRule, cleanBuilt, storedBuilt } from "./builtRules.ts";
import { sayRule } from "./saidRule.ts";
import type { Db } from "./supabaseAdmin.ts";

const rule = (effect: string, any: unknown[][], except: unknown[][] = []) =>
  cleanBuilt({ id: `r-${effect}-${JSON.stringify(any).length}`, effect, any, except });
const football = { fact: "group" as const, groups: ["g1"] };
const byIda = { fact: "by", people: ["ida"] };
const friday = { fact: "weekday", days: [5] };

Deno.test("a yes is only ready for a group or for who suggests it, never for everything", () => {
  assertEquals(rule("yes", [[football]])?.any, [[football]]);
  assertEquals(rule("yes", [[byIda, friday]])?.effect, "yes");
  assertEquals(rule("yes", [[]]), null);
  assertEquals(rule("yes", [[friday]]), null);
  assertEquals(rule("yes", [[]], [[football]]), null);
  assertEquals(rule("yes", [[{ ...football, not: true }]]), null);
  // Each way it may hold must say who.
  assertEquals(rule("yes", [[football], [friday]]), null);
  // What only they can answer is answered with the yes itself.
  assertEquals(rule("yes", [[football, { fact: "answer", question: "Har du råd?" }]]), null);
});

Deno.test("it says something of time, and nothing of when they can be met", () => {
  const yes = rule("yes", [[football]])!;
  assertEquals(aboutTime([yes]), [yes]);
  assertEquals(aboutBusy([yes]), []);
});

Deno.test("it is said as a yes that is ready", () => {
  const names = {
    groups: new Map([["g1", "Fodbold"]]),
    people: new Map([["ida", "Ida"]]),
    states: new Map(),
  };
  const say = (r: BuiltRule | null, lang: "da" | "en") => sayRule(r!, names, lang);
  assertEquals(
    say(rule("yes", [[football]], [[friday]]), "da"),
    "Dit ja er klar til datoer med Fodbold, undtagen på fredage",
  );
  assertEquals(say(rule("yes", [[byIda]]), "da"), "Dit ja er klar, når Ida foreslår det");
  assertEquals(say(rule("yes", [[football]]), "en"), "Your yes is ready for dates with Fodbold");
});

// ---------------------------------------------------------------------------
// Against a database.

const now = Date.parse("2027-04-01T10:00:00Z");

/** Answers each table with these rows, whatever is asked. */
function fakeDb(tables: Record<string, unknown[]>): Db {
  const chain = (rows: unknown[]) => {
    const query = (one: boolean): unknown =>
      new Proxy(() => {}, {
        get: (_, key) => {
          if (key === "then") {
            const data = one ? (rows[0] ?? null) : rows;
            return (done: (a: unknown) => void) => done({ data, error: null, count: rows.length });
          }
          return () => query(one || key === "maybeSingle");
        },
      });
    return query(false);
  };
  return { from: (table: string) => chain(tables[table] ?? []) } as unknown as Db;
}

const date = (id: string, day: string, from = "17:00", to = "19:00") => ({
  id,
  starts_at: `${day}T${from}:00Z`,
  ends_at: `${day}T${to}:00Z`,
  chosen_at: null,
});
// A Tuesday, a Friday and a Sunday.
const dates = [date("tue", "2027-04-06"), date("fri", "2027-04-09"), date("sun", "2027-04-11")];
const event = {
  id: "e1",
  group_id: "g1",
  status: "pending",
  mode: "vote",
  created_by: "ida",
  title: "Kamp",
  place: null,
  note: null,
  settings: null,
  event_proposal_dates: dates,
  event_invitees: [{ profile_id: "me" }, { profile_id: "ida" }],
};
const calendar = (synced = new Date().toISOString(), priority = "normal") => ({
  id: "s1",
  purpose: null,
  priority,
  event_priorities: [],
  calendar_connections: {
    profile_id: "me",
    provider: "google",
    status: "connected",
    last_synced_at: synced,
  },
});

/** Someone who told us nothing but their rules. */
const none = { states: [], named: null, town: null, winter_week: null, travel_by: null };

async function ready(
  built: (BuiltRule | null)[],
  {
    tables = {},
    answers = {},
    change = {},
  }: {
    tables?: Record<string, unknown[]>;
    answers?: Record<string, string>;
    change?: Partial<typeof event>;
  } = {},
): Promise<string[]> {
  const kept = built.map((r, i) => ({ ...r!, id: `r-${i}` }));
  assertEquals(storedBuilt(kept).length, kept.length);
  const db = fakeDb({
    personal_rules: [{ profile_id: "me", built: kept, states: [], named: null, rules: [] }],
    group_members: ["me", "ida"].map((profile_id) => ({ group_id: "g1", profile_id })),
    calendar_sources: [calendar()],
    ...tables,
  });
  const found = await readyYes(
    db,
    "me",
    { ...none, profile_id: "me", built: kept },
    [{ ...event, ...change }],
    new Map([["e1", ["me", "ida"]]]),
    new Map(Object.entries(answers)),
    now,
  );
  offs = found.get("e1")?.off;
  return found.get("e1")?.dates ?? [];
}
/** Why the last one had none ready, when it said. */
let offs: string | undefined;

const always = rule("yes", [[football]]);

Deno.test("the dates it is about are ready, those answered or past aren't", async () => {
  assertEquals(await ready([always]), ["tue", "fri", "sun"]);
  assertEquals(await ready([rule("yes", [[byIda]])]), ["tue", "fri", "sun"]);
  assertEquals(await ready([rule("yes", [[{ fact: "by", people: ["bo"] }]])]), []);
  assertEquals(await ready([rule("yes", [[{ fact: "group", groups: ["g2"] }]])]), []);
  assertEquals(await ready([rule("yes", [[football, friday]])]), ["fri"]);
  // Never over an answer of their own, whichever.
  assertEquals(
    await ready([always], { answers: { "tue:me": "declined", "fri:ida": "accepted" } }),
    ["fri", "sun"],
  );
  assertEquals(await ready([always], { change: { status: "scheduled" } }), []);
  assertEquals(
    await ready([always], { change: { event_proposal_dates: [date("old", "2027-03-30")] } }),
    [],
  );
  assertEquals(await ready([rule("never", [[friday]])]), []);
});

Deno.test("only when all of the date is one it is about", async () => {
  const evening = rule("yes", [[football, { fact: "clock", from: "20:00", to: "05:00" }]]);
  // 19 to 21 Danish time.
  assertEquals(await ready([evening]), []);
});

Deno.test("anything of theirs that is or may be against it leaves the date to them", async () => {
  for (const effect of ["never", "rather", "ask", "tell"]) {
    assertEquals(await ready([always, rule(effect, [[friday]])]), ["tue", "sun"], effect);
  }
  // Who comes isn't known yet, so nor is whether the rule is against it.
  const onlyIda = rule("never", [[]], [[{ fact: "coming", people: ["ida"], all: false }]]);
  assertEquals(await ready([always, onlyIda]), []);
  assertEquals(await ready([always, onlyIda], { answers: { "fri:ida": "accepted" } }), ["fri"]);
  // One about another group says nothing here.
  const other = rule("never", [[{ fact: "group", groups: ["g2"] }]]);
  assertEquals(await ready([always, other]), ["tue", "fri", "sun"]);
});

Deno.test("only where they are free, by a calendar that is there and up to date", async () => {
  const busy = {
    source_id: "s1",
    start_at: "2027-04-09T18:30:00Z",
    end_at: "2027-04-09T20:00:00Z",
  };
  assertEquals(await ready([always], { tables: { calendar_busy_cache: [busy] } }), ["tue", "sun"]);
  assertEquals(offs, undefined);
  assertEquals(await ready([always], { tables: { calendar_sources: [] } }), []);
  assertEquals(offs, "noCalendar");
  const old = calendar(new Date(Date.now() - 5 * 86_400_000).toISOString());
  assertEquals(await ready([always], { tables: { calendar_sources: [old] } }), []);
  assertEquals(offs, "outdated");
  // Not said when no date would have been ready anyway.
  const all = { ...busy, start_at: "2027-04-05T00:00:00Z", end_at: "2027-04-12T00:00:00Z" };
  const both = { calendar_sources: [old], calendar_busy_cache: [all] };
  assertEquals(await ready([always], { tables: both }), []);
  assertEquals(offs, undefined);
  assertEquals(await ready([rule("never", [[friday]])], { tables: both }), []);
  assertEquals(offs, undefined);
});

Deno.test("what they would skip gives way, their own rather-nots don't", async () => {
  const busy = {
    source_id: "s1",
    start_at: "2027-04-09T16:30:00Z",
    end_at: "2027-04-09T20:00:00Z",
  };
  const tables = {
    calendar_sources: [calendar(undefined, "skip")],
    calendar_busy_cache: [busy],
  };
  assertEquals(await ready([always], { tables }), ["tue", "fri", "sun"]);
  assertEquals(await ready([always, rule("rather", [[friday]])], { tables }), ["tue", "sun"]);
  const never = { ...tables, calendar_sources: [calendar(undefined, "never")] };
  assertEquals(await ready([always], { tables: never }), ["tue", "sun"]);
  // One of the fixed kinds makes blocks that look the same.
  const kept = (strength: string) => ({
    ...tables,
    personal_rules: [
      {
        profile_id: "me",
        built: [{ ...always!, id: "r-0" }],
        states: [],
        named: null,
        rules: [{ id: "x", kind: "dayFree", days: [5], strength }],
      },
    ],
  });
  assertEquals(await ready([always], { tables: kept("rather") }), ["tue", "sun"]);
  assertEquals(await ready([always], { tables: kept("never") }), ["tue", "sun"]);
});

Deno.test("near something important of theirs they look for themselves", async () => {
  const exam = {
    profile_id: "me",
    // The morning after the Friday.
    starts_at: "2027-04-10T07:00:00Z",
    level: "critical",
    avoid: ["lateNight", "alcohol"],
    prep_days: 1,
  };
  const tables = { ai_day_facts: [exam] };
  const party = { effects: ["alcohol"], strain: "moderate", recoveryDays: 0, runsLate: true };
  assertEquals(await ready([always], { tables, change: { impact: party } as object }), [
    "tue",
    "sun",
  ]);
  assertEquals(await ready([always], { change: { impact: party } as object }), [
    "tue",
    "fri",
    "sun",
  ]);
});

Deno.test(
  "the notification counts them, and reads nothing for someone without such a rule",
  async () => {
    const tables = (built: unknown[]) => ({
      personal_rules: [{ profile_id: "me", built, states: [], named: null, rules: [] }],
      // Not agreed on, so of no date when busy times are read.
      event_proposals: [{ ...event, dates: [] }],
      group_members: ["me", "ida"].map((profile_id) => ({ group_id: "g1", profile_id })),
      calendar_sources: [calendar()],
      event_responses: [{ date_id: "tue", profile_id: "me", response: "maybe" }],
      profiles: [],
    });
    assertEquals(await readyIn(fakeDb(tables([always])), "me", "e1", now), {
      ready: ["fri", "sun"],
      of: 3,
    });
    assertEquals(await readyIn(fakeDb(tables([])), "me", "e1", now), { ready: [], of: 0 });
  },
);
