import { assertEquals } from "jsr:@std/assert@1";

import {
  aiConsented,
  aiContentAllowed,
  aiSharesCorrections,
  CONSENT_STILL_GOOD,
  CONSENT_VERSION,
  GUESS_CONSENT,
  setAiConsent,
  setAiSharing,
} from "./aiAccess.ts";
import type { Db } from "./supabaseAdmin.ts";

const ADMIN = "11111111-1111-4111-8111-111111111111";

interface World {
  /** ai_access: whether the person has AI, and whether they are a tester. */
  access?: { tester: boolean };
  /** ai_consent: the wording they agreed to. */
  consent?: { version: number; share_corrections?: boolean };
}

/** Answers ai_access and ai_consent from `world`, and records what is written to consent. */
function fakeDb(world: World) {
  const written: {
    upsert?: Record<string, unknown>;
    updated?: Record<string, unknown>;
    deletedFor?: unknown;
    deletedFrom: string[];
    /** The calendars whose guesses (#310) are taken off. */
    unguessed?: unknown;
  } = { deletedFrom: [] };
  const db = {
    from: (table: string) => ({
      select: () => ({
        eq: () => ({
          ...(table === "calendar_sources"
            ? { data: [{ id: "c1" }, { id: "c2" }], error: null }
            : {}),
          maybeSingle: () =>
            Promise.resolve({
              data:
                table === "ai_access"
                  ? world.access
                    ? { profile_id: "u", ...world.access }
                    : null
                  : (world.consent ?? null),
              error: null,
            }),
        }),
      }),
      upsert: (values: Record<string, unknown>) => {
        written.upsert = values;
        return Promise.resolve({ error: null });
      },
      update: (values: Record<string, unknown>) => ({
        eq: () => ({
          select: () => {
            written.updated = values;
            return Promise.resolve({
              data: world.consent ? [{ profile_id: "u" }] : [],
              error: null,
            });
          },
        }),
        in: (_column: string, ids: unknown) => ({
          not: () => {
            written.unguessed = [table, values, ids];
            return Promise.resolve({ error: null });
          },
        }),
      }),
      delete: () => ({
        eq: (_column: string, id: unknown) => {
          written.deletedFor = id;
          written.deletedFrom.push(table);
          return Promise.resolve({ error: null });
        },
      }),
    }),
  } as unknown as Pick<Db, "from">;
  return { db, written };
}

async function asAdmin<T>(run: () => Promise<T>): Promise<T> {
  const before = Deno.env.get("ADMIN_USER_IDS");
  Deno.env.set("ADMIN_USER_IDS", ADMIN);
  try {
    return await run();
  } finally {
    if (before === undefined) Deno.env.delete("ADMIN_USER_IDS");
    else Deno.env.set("ADMIN_USER_IDS", before);
  }
}

Deno.test("a yes counts for what it was given for, and for nothing newer", async () => {
  const said = (version: number) => fakeDb({ consent: { version } }).db;
  assertEquals(await aiConsented(fakeDb({}).db, "u"), false);
  assertEquals(await aiConsented(said(CONSENT_VERSION), "u"), true);
  assertEquals(await aiConsented(said(CONSENT_STILL_GOOD), "u"), true);
  assertEquals(await aiConsented(said(CONSENT_STILL_GOOD - 1), "u"), false);
  // The guesses about all-day events (#310) came later.
  assertEquals(await aiConsented(said(CONSENT_STILL_GOOD), "u", GUESS_CONSENT), false);
  assertEquals(await aiConsented(said(GUESS_CONSENT), "u", GUESS_CONSENT), true);
});

Deno.test("the AI needs a yes, from anyone (#147)", async () => {
  // No yes, with or without an ai_access row: refused.
  assertEquals(await aiContentAllowed(fakeDb({}).db, "u"), false);
  assertEquals(await aiContentAllowed(fakeDb({ access: { tester: false } }).db, "u"), false);
  // A yes, and no ai_access row: allowed.
  assertEquals(
    await aiContentAllowed(fakeDb({ consent: { version: CONSENT_VERSION } }).db, "u"),
    true,
  );
  // A yes to wording that no longer counts: asked again, refused meanwhile.
  assertEquals(
    await aiContentAllowed(fakeDb({ consent: { version: CONSENT_STILL_GOOD - 1 } }).db, "u"),
    false,
  );
  // One from before the guesses (#310): everything but them.
  const before = fakeDb({ consent: { version: GUESS_CONSENT - 1 } }).db;
  assertEquals(await aiContentAllowed(before, "u"), true);
  assertEquals(await aiContentAllowed(before, "u", GUESS_CONSENT), false);
});

Deno.test("testers and admins may while it is tested, with or without a yes", async () => {
  assertEquals(await aiContentAllowed(fakeDb({ access: { tester: true } }).db, "u"), true);
  assertEquals(await asAdmin(() => aiContentAllowed(fakeDb({}).db, ADMIN)), true);
});

Deno.test("saying yes records the wording; taking it back deletes the row", async () => {
  const yes = fakeDb({});
  await setAiConsent(yes.db, "u", true, CONSENT_VERSION);
  assertEquals(yes.written.upsert?.profile_id, "u");
  assertEquals(yes.written.upsert?.version, CONSENT_VERSION);
  // An app from before it said which wording it shows never showed the newest.
  const older = fakeDb({});
  await setAiConsent(older.db, "u", true);
  assertEquals(older.written.upsert?.version, CONSENT_STILL_GOOD);
  // Nor can one be said yes to before there is one.
  const ahead = fakeDb({});
  await setAiConsent(ahead.db, "u", true, CONSENT_VERSION + 5);
  assertEquals(ahead.written.upsert?.version, CONSENT_VERSION);

  const no = fakeDb({});
  await setAiConsent(no.db, "u", false);
  assertEquals(no.written.deletedFor, "u");
  // The facts shared for ranking dates (#119) go with the yes.
  assertEquals(no.written.deletedFrom, ["ai_consent", "ai_day_facts", "ai_corrections"]);
  // So does what it guessed their all-day events take (#310).
  assertEquals(no.written.unguessed, ["calendar_busy_cache", { guess: null }, ["c1", "c2"]]);
  assertEquals(no.written.upsert, undefined);
  assertEquals(yes.written.deletedFrom, []);
});

Deno.test(
  "saying yes again never switches sharing back on: the row is not rewritten with it",
  async () => {
    const again = fakeDb({ consent: { version: CONSENT_VERSION - 1, share_corrections: false } });
    await setAiConsent(again.db, "u", true);
    assertEquals("share_corrections" in (again.written.upsert ?? {}), false);
  },
);

Deno.test("corrections are stored only under a wording that counts, with sharing on", async () => {
  const current = { version: CONSENT_VERSION };
  assertEquals(await aiSharesCorrections(fakeDb({}).db, "u"), false);
  assertEquals(
    await aiSharesCorrections(fakeDb({ consent: { ...current, share_corrections: true } }).db, "u"),
    true,
  );
  // Switched off in Your data.
  assertEquals(
    await aiSharesCorrections(
      fakeDb({ consent: { ...current, share_corrections: false } }).db,
      "u",
    ),
    false,
  );
  // A yes to older wording didn't name it.
  assertEquals(
    await aiSharesCorrections(
      fakeDb({ consent: { version: CONSENT_STILL_GOOD - 1, share_corrections: true } }).db,
      "u",
    ),
    false,
  );
  // Admins and testers need the yes too.
  assertEquals(await asAdmin(() => aiSharesCorrections(fakeDb({}).db, ADMIN)), false);
});

Deno.test("the sharing switch needs a yes to sit on", async () => {
  const none = fakeDb({});
  assertEquals(await setAiSharing(none.db, "u", false), false);
  const yes = fakeDb({ consent: { version: CONSENT_VERSION } });
  assertEquals(await setAiSharing(yes.db, "u", false), true);
  assertEquals(yes.written.updated, { share_corrections: false });
});
