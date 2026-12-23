// Run with: deno test --node-modules-dir=none supabase/functions/_shared/
import { assertEquals } from "jsr:@std/assert@1";
import { encodeBase64 } from "jsr:@std/encoding@1/base64";

import { type ApnsKey, forgetProviderToken } from "./apns.ts";
import { wakePhones } from "./phoneWakes.ts";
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

/** A database that answers claim_phone_wakes with `phones` and keeps what is written. */
function fakeDb(phones: unknown[] | Error) {
  const written: { values: unknown; id: string; token: string }[] = [];
  const asked: unknown[] = [];
  const db = {
    rpc: (name: string, args: unknown) => {
      asked.push([name, args]);
      return Promise.resolve(
        phones instanceof Error ? { data: null, error: phones } : { data: phones, error: null },
      );
    },
    from: () => ({
      update: (values: unknown) => ({
        eq: (_: string, id: string) => ({
          eq: (_: string, token: string) => {
            written.push({ values, id, token });
            return Promise.resolve({ error: null });
          },
        }),
      }),
    }),
  } as unknown as Db;
  return { db, written, asked };
}

/** Apple, answering each phone's token on each of its servers. */
async function withApple(answer: (host: string, token: string) => Response, body: () => unknown) {
  const real = globalThis.fetch;
  let calls = 0;
  globalThis.fetch = ((url: string) => {
    calls++;
    const { host, pathname } = new URL(url);
    return Promise.resolve(answer(host, pathname.split("/").pop()!));
  }) as typeof fetch;
  forgetProviderToken();
  try {
    await body();
  } finally {
    globalThis.fetch = real;
  }
  return calls;
}

const no = (status: number, reason: string) => new Response(JSON.stringify({ reason }), { status });

Deno.test("every phone due is woken; what Apple says of each is kept", async () => {
  const key = await newKey();
  const { db, written, asked } = fakeDb([
    { id: "c1", token: "known", environment: "production" },
    { id: "c2", token: "xcode", environment: null },
    { id: "c3", token: "gone", environment: "production" },
    { id: "c4", token: "busy", environment: "production" },
  ]);
  await withApple(
    (host, token) => {
      if (token === "gone") return no(410, "Unregistered");
      if (token === "busy") return no(429, "TooManyRequests");
      if (token === "xcode" && host === "api.push.apple.com") return no(400, "BadDeviceToken");
      return new Response(null, { status: 200 });
    },
    async () => assertEquals(await wakePhones(db, ["p1", "p2"], () => key), 2),
  );
  assertEquals(asked, [["claim_phone_wakes", { p_profile_ids: ["p1", "p2"] }]]);
  assertEquals(
    written.sort((a, b) => a.id.localeCompare(b.id)),
    [
      { values: { wake_environment: "sandbox" }, id: "c2", token: "xcode" },
      { values: { wake_token: null, wake_environment: null }, id: "c3", token: "gone" },
    ],
  );
});

Deno.test("no phone due: Apple isn't asked, nor its key read", async () => {
  const { db } = fakeDb([]);
  const calls = await withApple(
    () => new Response(null, { status: 200 }),
    async () =>
      assertEquals(
        await wakePhones(db, ["p1"], () => {
          throw new Error("no key here");
        }),
        0,
      ),
  );
  assertEquals(calls, 0);
});

Deno.test(
  "whatever goes wrong, the refresh goes on: no function yet, no key, no Apple",
  async () => {
    const key = await newKey();
    const due = [{ id: "c1", token: "t", environment: null }];
    assertEquals(await wakePhones(fakeDb(new Error("no such function")).db, ["p1"], () => key), 0);
    const noKey = () => {
      throw new Error("missing secret");
    };
    assertEquals(await wakePhones(fakeDb(due).db, ["p1"], noKey), 0);
    await withApple(
      () => {
        throw new Error("offline");
      },
      async () => assertEquals(await wakePhones(fakeDb(due).db, ["p1"], () => key), 0),
    );
  },
);
