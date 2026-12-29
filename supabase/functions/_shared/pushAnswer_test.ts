/** Which buttons a notification gets (#344, events/pushAnswer.ts), against made-up rows. */
import { assertEquals } from "jsr:@std/assert@1";
import { answerIn } from "../events/pushAnswer.ts";
import type { QueueRow } from "./pushQueue.ts";
import type { Db } from "./supabaseAdmin.ts";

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

const date = (id: string, day: string, chosen: string | null = null) => ({
  id,
  starts_at: `${day}T17:00:00Z`,
  ends_at: `${day}T19:00:00Z`,
  chosen_at: chosen,
});
const TUE = date("tue", "2027-04-06");
const FRI = date("fri", "2027-04-09");
const span = (d: { starts_at: string; ends_at: string }) => ({
  start: Date.parse(d.starts_at),
  end: Date.parse(d.ends_at),
});

const row = (extra: Partial<QueueRow> = {}): QueueRow => ({
  id: 1,
  profile_id: "me",
  kind: "vote_invited",
  topic: "invited",
  proposal_id: "e1",
  group_id: null,
  actor_name: "Ida",
  attempts: 0,
  ...extra,
});

interface Setup {
  dates?: unknown[];
  status?: string;
  settings?: unknown;
  answered?: string[];
  /** Busy at these times, in my own calendar. */
  busy?: [string, string][];
  /** When my calendar was last read. */
  synced?: string;
  priority?: string;
  blind?: unknown[];
  important?: unknown[];
}

const tables = (s: Setup) => ({
  event_proposals: [
    {
      id: "e1",
      group_id: "g1",
      status: s.status ?? "pending",
      mode: "vote",
      created_by: "ida",
      title: "Middag",
      place: null,
      note: null,
      settings: s.settings ?? { kind: "single" },
      impact: null,
      event_proposal_dates: s.dates ?? [TUE],
      event_invitees: [{ profile_id: "me" }, { profile_id: "ida" }],
      // Not agreed on, so of no date when busy times are read.
      dates: [],
    },
  ],
  event_responses: (s.answered ?? []).map((date_id) => ({ date_id })),
  group_members: ["me", "ida"].map((profile_id) => ({ group_id: "g1", profile_id })),
  calendar_sources: [
    {
      id: "s1",
      purpose: null,
      priority: s.priority ?? "normal",
      event_priorities: [],
      calendar_connections: {
        profile_id: "me",
        provider: "google",
        last_synced_at: s.synced ?? new Date().toISOString(),
      },
    },
  ],
  calendar_busy_cache: (s.busy ?? []).map(([start_at, end_at]) => ({
    source_id: "s1",
    start_at,
    end_at,
    guess: null,
  })),
  blind_dates: s.blind ?? [],
  event_day_facts: s.important ?? [],
});

const ask = (s: Setup, extra: Partial<QueueRow> = {}, ready: string[] = []) =>
  answerIn(fakeDb(tables(s)), row(extra), ready, now);

Deno.test("a vote with one date gets the three answers, and the text its date", async () => {
  const one = { only: span(TUE), buttons: { kind: "vote" as const, dates: ["tue"] } };
  for (const topic of ["invited", "new_dates", "reminder", "deadline"] as const) {
    assertEquals(await ask({}, { topic }), one);
  }
});

Deno.test("one date left of several is as good as one", async () => {
  assertEquals(await ask({ dates: [TUE, FRI] }), {});
  assertEquals(await ask({ dates: [TUE, FRI], answered: ["fri"] }), {
    only: span(TUE),
    buttons: { kind: "vote", dates: ["tue"] },
  });
  assertEquals(await ask({ answered: ["tue"] }), {});
});

Deno.test("busy then, or not known to be free: the date is said, with no buttons", async () => {
  const during: [string, string][] = [["2027-04-06T18:30:00Z", "2027-04-06T20:00:00Z"]];
  assertEquals(await ask({ busy: during }), { only: span(TUE) });
  assertEquals(await ask({ synced: "2026-01-01T00:00:00Z" }), { only: span(TUE) });
  // What ends as it begins is not in the way, nor what they would skip.
  const before: [string, string][] = [["2027-04-06T15:00:00Z", "2027-04-06T17:00:00Z"]];
  assertEquals((await ask({ busy: before })).buttons?.kind, "vote");
  assertEquals((await ask({ busy: during, priority: "skip" })).buttons?.kind, "vote");
});

Deno.test(
  "a yes that is ready for every date is sent in one press, for some it isn't",
  async () => {
    const dates = [TUE, FRI];
    assertEquals(await ask({ dates }, {}, ["tue", "fri"]), {
      only: undefined,
      buttons: { kind: "ready", dates: ["tue", "fri"] },
    });
    assertEquals(await ask({ dates }, {}, ["tue"]), {});
  },
);

Deno.test("nothing for what repeats, is over or is no longer open", async () => {
  assertEquals(await ask({ settings: { kind: "single", repeat: { every: 1 } } }), {});
  assertEquals(await ask({ dates: [date("old", "2027-03-01")] }), {});
  assertEquals(await ask({ status: "cancelled" }), {});
});

Deno.test("asked to an agreed event, when free (#342)", async () => {
  const agreed = {
    status: "scheduled",
    dates: [date("tue", "2027-04-06", "2027-03-30T10:00:00Z")],
  };
  assertEquals(await ask(agreed, { topic: "ask_in" }), { buttons: { kind: "ask" } });
  const busy: [string, string][] = [["2027-04-06T18:00:00Z", "2027-04-06T20:00:00Z"]];
  assertEquals(await ask({ ...agreed, busy }, { topic: "ask_in" }), {});
});

Deno.test("a blind date while it is asked about, when free (#311)", async () => {
  const about = { topic: "blind_ask" as const, proposal_id: null, blind_id: "b1" };
  const blind = (status: string) => [
    { group_id: "g1", starts_at: TUE.starts_at, ends_at: TUE.ends_at, status },
  ];
  assertEquals(await ask({ blind: blind("asking") }, about), { buttons: { kind: "blind" } });
  assertEquals(await ask({ blind: blind("over") }, about), {});
  const busy: [string, string][] = [["2027-04-06T18:00:00Z", "2027-04-06T20:00:00Z"]];
  assertEquals(await ask({ blind: blind("asking"), busy }, about), {});
});

Deno.test("a clash is one question, and the rest have none", async () => {
  assertEquals(await ask({}, { topic: "clash" }), { buttons: { kind: "clash" } });
  assertEquals(await ask({}, { topic: "decided" }), {});
});
