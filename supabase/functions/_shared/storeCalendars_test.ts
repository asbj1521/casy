// Run with: deno test --node-modules-dir=none supabase/functions/_shared/
//
// Named `_test.ts` (Deno's convention) rather than `.test.ts` so the frontend's
// Vitest run, which globs `*.test.ts`, doesn't try to load Deno-only code.
import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1";
import { StoreError, storeCalendars } from "./storeCalendars.ts";

interface Call {
  table: string;
  op: "insert" | "upsert" | "update" | "delete" | "rpc";
  payload?: unknown;
  /** The ids or the id it was for. */
  on?: unknown;
}

interface Known {
  id: string;
  account_label: string | null;
  calendar_secrets: { ics_url_hash: string | null } | null;
}

/**
 * Just enough of the Supabase query builder for storeCalendars: records every
 * write, hands back plausible ids, and can be told to fail one table/op.
 * `known` are the connections already there, each with the calendar "cal-a"
 * (its row "old-a") and "cal-gone".
 */
function fakeDb(failOn?: string, known: Known[] = []) {
  const calls: Call[] = [];
  const boom = { data: null, error: { message: "boom" } };
  const db = {
    from(table: string) {
      let call: Call | null = null;
      let connection: unknown;
      const outcome = () => {
        if (call && failOn === `${table}:${call.op}`) return boom;
        if (table === "calendar_connections" && !call) return { data: known, error: null };
        if (table === "calendar_sources" && !call) {
          const there = known.some((k) => k.id === connection);
          return {
            data: there
              ? [
                  { id: "old-a", external_calendar_id: "cal-a" },
                  { id: "old-gone", external_calendar_id: "cal-gone" },
                ]
              : [],
            error: null,
          };
        }
        if (table === "calendar_sources" && call?.op === "upsert") {
          const rows = call.payload as { external_calendar_id: string }[];
          return {
            data: rows.map((r, i) => ({
              id: `source-${i}`,
              external_calendar_id: r.external_calendar_id,
            })),
            error: null,
          };
        }
        return { data: null, error: null };
      };
      const write = (op: Call["op"]) => (payload?: unknown) => {
        call = { table, op, payload };
        calls.push(call);
        return chain;
      };
      const chain = {
        insert: write("insert"),
        upsert: write("upsert"),
        update: write("update"),
        delete: write("delete"),
        eq(column: string, value: unknown) {
          if (column === "connection_id") connection = value;
          if (call) call.on = value;
          return chain;
        },
        in(_: string, values: unknown) {
          if (call) call.on = values;
          return chain;
        },
        order: () => chain,
        select: () => chain,
        single: () => {
          const done = outcome();
          const row = { id: "conn-1", created_at: "2026-12-01T10:00:00Z" };
          return Promise.resolve(done.error ? done : { data: row, error: null });
        },
        then: (resolve: (v: unknown) => unknown) => Promise.resolve(outcome()).then(resolve),
      };
      return chain;
    },
    rpc(name: string, payload: Record<string, unknown>) {
      calls.push({ table: name, op: "rpc", payload });
      const blocks = payload.p_blocks as unknown[];
      return Promise.resolve(
        failOn === `${name}:rpc` ? boom : { data: blocks.length, error: null },
      );
    },
  };
  return { db: db as unknown as Parameters<typeof storeCalendars>[0], calls };
}

const blocksOf = (calls: Call[]) =>
  (
    calls.find((c) => c.table === "replace_busy_blocks")!.payload as {
      p_blocks: { source_id: string }[];
    }
  ).p_blocks;

const iv = (n: number) => ({
  start: `2026-10-${String(n).padStart(2, "0")}T10:00:00.000Z`,
  end: `2026-10-${String(n).padStart(2, "0")}T11:00:00.000Z`,
});

Deno.test(
  "stores several calendars and attaches each one's busy blocks to its own source",
  async () => {
    const { db, calls } = fakeDb();
    const res = await storeCalendars(db, {
      profileId: "asbjorn",
      provider: "apple",
      accountLabel: "me@icloud.com",
      secrets: { caldav_username: "me@icloud.com", caldav_password: "enc" },
      calendars: [
        { externalId: "cal-a", displayName: "Work", intervals: [iv(1), iv(2)] },
        { externalId: "cal-b", displayName: "Family", intervals: [iv(3)] },
      ],
    });
    assertEquals(res, { connectionId: "conn-1" });

    assertEquals(
      blocksOf(calls).map((b) => b.source_id),
      ["source-0", "source-0", "source-1"],
    );

    const last = calls[calls.length - 1];
    assertEquals(last.table, "calendar_connections");
    assertEquals(last.op, "update");
    const { status, account_label, needs_reconnect } = last.payload as Record<string, unknown>;
    assertEquals([status, account_label, needs_reconnect], ["connected", "me@icloud.com", false]);
  },
);

Deno.test("a calendar with no busy time is still saved", async () => {
  const { db, calls } = fakeDb();
  await storeCalendars(db, {
    profileId: "p",
    provider: "apple",
    accountLabel: "x",
    secrets: {},
    calendars: [{ externalId: "empty", displayName: "Empty", intervals: [] }],
  });
  assert(calls.some((c) => c.table === "calendar_sources"));
  assertEquals(blocksOf(calls), []);
});

Deno.test("a failure while saving deletes the half-made connection", async () => {
  const { db, calls } = fakeDb("replace_busy_blocks:rpc");
  await assertRejects(
    () =>
      storeCalendars(db, {
        profileId: "p",
        provider: "apple",
        accountLabel: "x",
        secrets: {},
        calendars: [{ externalId: "a", displayName: "A", intervals: [iv(1)] }],
      }),
    StoreError,
  );
  const last = calls[calls.length - 1];
  assertEquals([last.table, last.op], ["calendar_connections", "delete"]);
  assert(!calls.some((c) => c.op === "update"), "must not be marked connected");
});

Deno.test("if the connection row can't be created, nothing else is attempted", async () => {
  const { db, calls } = fakeDb("calendar_connections:insert");
  await assertRejects(
    () =>
      storeCalendars(db, {
        profileId: "p",
        provider: "ics",
        accountLabel: "x",
        secrets: {},
        calendars: [],
      }),
    StoreError,
  );
  assertEquals(calls.length, 1);
});

const APPLE = {
  profileId: "p",
  provider: "apple" as const,
  accountLabel: "Nora@example.com",
  secrets: { caldav_username: "nora@example.com", caldav_password: "new" },
  calendars: [
    { externalId: "cal-a", displayName: "Home", intervals: [iv(1)] },
    { externalId: "cal-new", displayName: "Choir", intervals: [] },
  ],
};
const there = (extra: Partial<Known> = {}): Known => ({
  id: "conn-old",
  account_label: "nora@example.com",
  calendar_secrets: { ics_url_hash: null },
  ...extra,
});

Deno.test("an account connected again keeps its connection and its calendars (#321)", async () => {
  const { db, calls } = fakeDb(undefined, [
    there({ id: "conn-other", account_label: "emil@example.com" }),
    there(),
  ]);
  assertEquals(await storeCalendars(db, APPLE), { connectionId: "conn-old" });
  assert(!calls.some((c) => c.op === "insert"), "no new connection");
  const secret = calls.find((c) => c.table === "calendar_secrets")!;
  assertEquals(
    [secret.op, secret.payload],
    ["upsert", { connection_id: "conn-old", ...APPLE.secrets }],
  );
  // Only the calendar that is gone is deleted; the rest are matched by their id.
  const deleted = calls.filter((c) => c.op === "delete");
  assertEquals(
    deleted.map((c) => [c.table, c.on]),
    [["calendar_sources", ["old-gone"]]],
  );
});

Deno.test("the same link again is the same connection, another link is not (#321)", async () => {
  const link = (hash: string) => ({
    profileId: "p",
    provider: "ics" as const,
    accountLabel: "Timetable",
    secrets: { ics_url: "enc", ics_url_hash: hash },
    calendars: [{ externalId: "ics", displayName: "Timetable", intervals: [] }],
  });
  const known = [there({ account_label: "Timetable", calendar_secrets: { ics_url_hash: "h1" } })];
  assertEquals(await storeCalendars(fakeDb(undefined, known).db, link("h1")), {
    connectionId: "conn-old",
  });
  assertEquals(await storeCalendars(fakeDb(undefined, known).db, link("h2")), {
    connectionId: "conn-1",
  });
});

Deno.test("an attempt becomes a new account's connection, and goes for an old one", async () => {
  const attempt = { id: "try-1", created_at: "2026-12-24T10:00:00Z" };
  const google = { ...APPLE, provider: "google" as const, attempt };

  const fresh = fakeDb();
  assertEquals(await storeCalendars(fresh.db, google), { connectionId: "try-1" });
  assert(!fresh.calls.some((c) => c.op === "delete"));

  const again = fakeDb(undefined, [there()]);
  assertEquals(await storeCalendars(again.db, google), { connectionId: "conn-old" });
  const update = again.calls.find((c) => c.op === "update")!;
  // So a repeated callback still finds an attempt from the same moment (connections.ts).
  assertEquals((update.payload as { created_at: string }).created_at, attempt.created_at);
  const last = again.calls[again.calls.length - 1];
  assertEquals([last.table, last.op, last.on], ["calendar_connections", "delete", "try-1"]);
});

Deno.test("a failure never deletes a connection that was there before", async () => {
  const { db, calls } = fakeDb("replace_busy_blocks:rpc", [there()]);
  await assertRejects(() => storeCalendars(db, APPLE), StoreError, "boom");
  assert(!calls.some((c) => c.table === "calendar_connections" && c.op === "delete"));
});
