// Run with: deno test --node-modules-dir=none supabase/functions/_shared/
import { assertEquals } from "jsr:@std/assert@1";
import { encodeBase64 } from "jsr:@std/encoding@1/base64";

import { type ApnsKey, forgetProviderToken } from "./apns.ts";
import { drainQueue, sameSecret } from "./pushQueue.ts";
import type { Db } from "./supabaseAdmin.ts";

async function newKey(): Promise<ApnsKey> {
  const pair = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, [
    "sign",
    "verify",
  ]);
  const der = new Uint8Array(await crypto.subtle.exportKey("pkcs8", pair.privateKey));
  return {
    teamId: "TEAM123456",
    keyId: "APNSKEY123",
    privateKey: `-----BEGIN PRIVATE KEY-----\n${encodeBase64(der)}\n-----END PRIVATE KEY-----\n`,
  };
}

interface World {
  queue: Record<string, unknown>[];
  events: Record<string, unknown>;
  groups: Record<string, unknown>;
  devices: Record<string, unknown>[];
  /** What was written back: inserts, updates and deletes, as "table op". */
  writes: { table: string; op: string; payload?: unknown; filters: Record<string, unknown> }[];
}

/** Just enough of the database client for the queue: every read answers from `world`. */
function fakeDb(world: World): Db {
  const from = (table: string) => {
    const filters: Record<string, unknown> = {};
    let op = "select";
    let payload: unknown;
    const answer = () => {
      if (op !== "select") {
        world.writes.push({ table, op, payload, filters: { ...filters } });
        return { data: null, error: null };
      }
      if (table === "push_devices") {
        return {
          data: world.devices.filter((d) => d.profile_id === filters.profile_id),
          error: null,
        };
      }
      return { data: null, error: null };
    };
    const builder: Record<string, unknown> = {
      select: () => builder,
      eq: (column: string, value: unknown) => {
        filters[column] = value;
        return builder;
      },
      update: (p: unknown) => {
        op = "update";
        payload = p;
        return builder;
      },
      delete: () => {
        op = "delete";
        return builder;
      },
      insert: (p: unknown) => {
        op = "insert";
        payload = p;
        return builder;
      },
      maybeSingle: () => {
        const source = table === "event_proposals" ? world.events : world.groups;
        return Promise.resolve({ data: source[String(filters.id)] ?? null, error: null });
      },
      then: (resolve: (value: unknown) => unknown) => resolve(answer()),
    };
    return builder;
  };
  let claimed = false;
  return {
    from,
    rpc: () => {
      // The first claim hands over everything, the next finds the queue empty.
      const rows = claimed ? [] : world.queue;
      claimed = true;
      return Promise.resolve({ data: rows, error: null });
    },
  } as unknown as Db;
}

const row = (extra: Record<string, unknown> = {}) => ({
  id: 1,
  profile_id: "p1",
  kind: "vote_invited",
  topic: "invited",
  proposal_id: "e1",
  group_id: null,
  actor_name: "Sara",
  attempts: 0,
  ...extra,
});

const world = (extra: Partial<World> = {}): World => ({
  queue: [row()],
  events: {
    e1: {
      title: "Grillaften",
      event_proposal_dates: [{ starts_at: "2026-11-14T18:00:00Z", chosen_at: null }],
    },
  },
  groups: { g1: { name: "Fredagsholdet" } },
  devices: [{ profile_id: "p1", token: "a".repeat(64), environment: "production", lang: "da" }],
  writes: [],
  ...extra,
});

/** Apple's answers for a run: every push is recorded, and answered by `answer`. */
async function withApple(
  answer: (req: Request) => Response,
  body: () => Promise<void>,
): Promise<Request[]> {
  const seen: Request[] = [];
  const real = globalThis.fetch;
  globalThis.fetch = ((input: string | URL | Request, init?: RequestInit) => {
    const req = new Request(input, init);
    seen.push(req.clone());
    return Promise.resolve(answer(req));
  }) as typeof fetch;
  forgetProviderToken();
  try {
    await body();
  } finally {
    globalThis.fetch = real;
  }
  return seen;
}

const ok = () => new Response(null, { status: 200 });
const refused = (status: number, reason: string) => () =>
  new Response(JSON.stringify({ reason }), { status });

Deno.test("a queued invitation is written in the phone's language and sent", async () => {
  const key = await newKey();
  const w = world();
  const seen = await withApple(ok, async () => {
    assertEquals(await drainQueue(fakeDb(w), key), { claimed: 1, sent: 1, dropped: 0 });
  });
  assertEquals(seen.length, 1);
  const body = await seen[0].json();
  assertEquals(body.aps.alert, { title: "Grillaften", body: "Sara foreslog datoer. Svar nu." });
  assertEquals(body.url, "/events/e1/dates");
  assertEquals(w.writes, []);
});

Deno.test("every phone of the person gets it, each in its own language", async () => {
  const key = await newKey();
  const w = world({
    devices: [
      { profile_id: "p1", token: "a".repeat(64), environment: "production", lang: "da" },
      { profile_id: "p1", token: "b".repeat(64), environment: "production", lang: "en" },
    ],
  });
  const seen = await withApple(ok, async () => {
    assertEquals((await drainQueue(fakeDb(w), key)).sent, 1);
  });
  const bodies = await Promise.all(seen.map((r) => r.json()));
  assertEquals(
    bodies.map((b) => b.aps.alert.body),
    ["Sara foreslog datoer. Svar nu.", "Sara suggested dates. Tap to answer."],
  );
});

Deno.test("a decided date reads from the vote's chosen date", async () => {
  const key = await newKey();
  const w = world({
    queue: [row({ kind: "vote_decided", topic: "decided", actor_name: null })],
    events: {
      e1: {
        title: "Grillaften",
        event_proposal_dates: [
          { starts_at: "2026-11-13T18:00:00Z", chosen_at: null },
          { starts_at: "2026-11-14T18:00:00Z", chosen_at: "2026-10-28T10:00:00Z" },
        ],
      },
    },
  });
  const seen = await withApple(ok, async () => {
    await drainQueue(fakeDb(w), key);
  });
  assertEquals((await seen[0].json()).aps.alert.body, "Datoen er fundet: lør. 14. nov. kl. 19:00");
});

Deno.test("a date said to be set, which has been reopened since, is not sent", async () => {
  const key = await newKey();
  const w = world({ queue: [row({ kind: "vote_decided", topic: "decided" })] });
  const seen = await withApple(ok, async () => {
    assertEquals(await drainQueue(fakeDb(w), key), { claimed: 1, sent: 0, dropped: 1 });
  });
  assertEquals(seen.length, 0);
});

Deno.test("an event deleted since, or a person without a phone, sends nothing", async () => {
  const key = await newKey();
  const gone = world({ events: {} });
  const noPhone = world({ devices: [] });
  await withApple(ok, async () => {
    assertEquals((await drainQueue(fakeDb(gone), key)).dropped, 1);
    assertEquals((await drainQueue(fakeDb(noPhone), key)).dropped, 1);
  });
});

Deno.test("a phone Apple says the app is gone from is forgotten", async () => {
  const key = await newKey();
  const w = world();
  await withApple(refused(410, "Unregistered"), async () => {
    assertEquals((await drainQueue(fakeDb(w), key)).dropped, 1);
  });
  assertEquals(
    w.writes.map((x) => [x.table, x.op, x.filters.token]),
    [["push_devices", "delete", "a".repeat(64)]],
  );
});

Deno.test("when Apple can't be reached the notification is put back, twice at most", async () => {
  const key = await newKey();
  const first = world();
  await withApple(refused(503, "ServiceUnavailable"), async () => {
    assertEquals((await drainQueue(fakeDb(first), key)).dropped, 0);
  });
  const back = first.writes.find((x) => x.table === "push_queue" && x.op === "insert");
  assertEquals((back?.payload as { attempts: number }).attempts, 1);

  const last = world({ queue: [row({ attempts: 2 })] });
  await withApple(refused(503, "ServiceUnavailable"), async () => {
    assertEquals((await drainQueue(fakeDb(last), key)).dropped, 1);
  });
  assertEquals(
    last.writes.filter((x) => x.table === "push_queue"),
    [],
  );
});

Deno.test("a secret is the same only when every byte is", () => {
  assertEquals(sameSecret("abc", "abc"), true);
  assertEquals(sameSecret("abc", "abd"), false);
  assertEquals(sameSecret("abc", "abcd"), false);
  assertEquals(sameSecret("", "a"), false);
});

Deno.test("an event deleted with its group is told of by the name in the row (#320)", async () => {
  const key = await newKey();
  const deleted = { topic: "cancelled", proposal_id: null, event_title: "Middag" };
  const w = world({ queue: [row(deleted)] });
  const seen = await withApple(ok, async () => {
    assertEquals((await drainQueue(fakeDb(w), key)).sent, 1);
  });
  const body = await seen[0].json();
  assertEquals(body.aps.alert, { title: "Middag", body: "Sara aflyste aftalen." });
  assertEquals(body.url, "/events");

  // Put back when Apple can't be reached, the name with it.
  const again = world({ queue: [row(deleted)] });
  await withApple(refused(503, "ServiceUnavailable"), async () => {
    await drainQueue(fakeDb(again), key);
  });
  const back = again.writes.find((x) => x.table === "push_queue")!;
  assertEquals((back.payload as { event_title: string }).event_title, "Middag");
});

Deno.test("a blind date only goes to a phone whose app has its page", async () => {
  const key = await newKey();
  const phone = { profile_id: "p1", environment: "production", lang: "da" };
  const w = world({
    queue: [
      row({
        kind: "blind_date",
        topic: "blind_ask",
        proposal_id: null,
        group_id: "g1",
        actor_name: null,
        blind_id: "b1",
        week_at: new Date(Date.now() + 5 * 86_400_000).toISOString(),
      }),
    ],
    devices: [
      { ...phone, token: "a".repeat(64), knows_blind: false },
      { ...phone, token: "b".repeat(64), knows_blind: true },
    ],
  });
  const seen = await withApple(ok, async () => {
    assertEquals((await drainQueue(fakeDb(w), key)).sent, 1);
  });
  assertEquals(
    seen.map((r) => r.url.split("/").pop()),
    ["b".repeat(64)],
  );
  assertEquals((await seen[0].json()).url, "/blind/b1");
});

Deno.test("an ask to an event only goes to a phone whose app has it (#342)", async () => {
  const key = await newKey();
  const phone = { profile_id: "p1", environment: "production", lang: "da" };
  const w = world({
    queue: [row({ kind: "vote_invited", topic: "ask_in" })],
    events: {
      e1: {
        title: "Grillaften",
        event_proposal_dates: [
          {
            starts_at: "2026-11-14T18:00:00Z",
            ends_at: "2026-11-14T21:00:00Z",
            chosen_at: "2026-11-01T10:00:00Z",
          },
        ],
      },
    },
    devices: [
      { ...phone, token: "a".repeat(64), knows_blind: true },
      { ...phone, token: "b".repeat(64), knows_asks: true },
    ],
  });
  const seen = await withApple(ok, async () => {
    assertEquals((await drainQueue(fakeDb(w), key)).sent, 1);
  });
  assertEquals(
    seen.map((r) => r.url.split("/").pop()),
    ["b".repeat(64)],
  );
});

Deno.test(
  "the buttons go along as a category the app knows, with what they answer (#344)",
  async () => {
    const key = await newKey();
    const w = world();
    const seen = await withApple(ok, async () => {
      await drainQueue(fakeDb(w), key, undefined, () =>
        Promise.resolve({ buttons: { kind: "vote", dates: ["d1"] } }),
      );
    });
    const body = await seen[0].json();
    assertEquals(body.aps.category, "vote");
    assertEquals(body.answer, { kind: "vote", dates: ["d1"], who: "p1", event: "e1" });
  },
);

Deno.test("a notification still goes out when its buttons can't be found (#344)", async () => {
  const key = await newKey();
  const w = world();
  const seen = await withApple(ok, async () => {
    const failing = () => Promise.reject(new Error("no answer"));
    assertEquals((await drainQueue(fakeDb(w), key, undefined, failing)).sent, 1);
  });
  const body = await seen[0].json();
  assertEquals(body.aps.category, undefined);
  assertEquals(body.answer, undefined);
});

Deno.test("the icon's number only goes to an app that can take it away again (#345)", async () => {
  const key = await newKey();
  const phone = { profile_id: "p1", environment: "production", lang: "da" };
  const devices = [
    { ...phone, token: "a".repeat(64) },
    { ...phone, token: "b".repeat(64), knows_asks: true },
  ];
  const badges = async (count: () => Promise<number>) => {
    const seen = await withApple(ok, async () => {
      const w = world({ devices });
      assertEquals((await drainQueue(fakeDb(w), key, undefined, undefined, count)).sent, 1);
    });
    return await Promise.all(
      seen.map(async (r) => {
        const { aps } = await r.json();
        // Its app is woken as well, for the widget.
        assertEquals(aps["content-available"], aps.badge === undefined ? undefined : 1);
        return aps.badge;
      }),
    );
  };
  assertEquals(await badges(() => Promise.resolve(3)), [undefined, 3]);
  assertEquals(await badges(() => Promise.resolve(0)), [undefined, 0]);
  // Not counted: sent all the same, and the number stays as it is.
  assertEquals(await badges(() => Promise.reject(new Error("no database"))), [
    undefined,
    undefined,
  ]);
});
