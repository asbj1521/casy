/** Finding people by name (#334): what is made of the database's answer. The rules are in `find_people`. */
import { assertEquals, assertRejects } from "jsr:@std/assert@1";

import { findPeople, MAX_FOUND, MAX_SEARCHES_PER_DAY } from "../groups/findPeople.ts";
import { whoAmI } from "../groups/members.ts";
import type { Caller } from "./auth.ts";
import { HttpError } from "./http.ts";
import type { Db } from "./supabaseAdmin.ts";

const ME = "00000000-0000-4000-8000-000000000001";
const IDA = "00000000-0000-4000-8000-000000000002";
const BO = "00000000-0000-4000-8000-000000000003";

function database(answer: { data?: unknown; error?: unknown }, rows: Record<string, unknown> = {}) {
  const asked: unknown[] = [];
  const db = {
    rpc: (name: string, args: unknown) => {
      asked.push([name, args]);
      return Promise.resolve({ data: null, error: null, ...answer });
    },
    from: (table: string) => {
      const query: Record<string, unknown> = {
        then: (done: (a: unknown) => void) => done({ data: rows[table] ?? null, error: null }),
      };
      for (const step of ["select", "eq", "or", "maybeSingle"]) query[step] = () => query;
      return query;
    },
  } as unknown as Db;
  return { db, asked };
}

const person = (id: string, name: string, mutual: number) => ({
  profile_id: id,
  display_name: name,
  avatar_path: null,
  mutual,
});

Deno.test(
  "each one found says whether you are friends already, or one of you has asked",
  async () => {
    const { db, asked } = database(
      { data: [person(IDA, "Ida Holm", 2), person(BO, "Ida Bo", 0)] },
      {
        calendar_shares: [
          {
            a: ME,
            b: IDA,
            asked_by: ME,
            asked_at: new Date().toISOString(),
            agreed_at: null,
            declined_at: new Date().toISOString(),
          },
        ],
      },
    );
    // Her no isn't told: it looks as though she hasn't answered.
    assertEquals(await findPeople(db, ME, "  ida\n "), [
      { profileId: IDA, name: "Ida Holm", avatarUrl: null, mutual: 2, share: "asked" },
      { profileId: BO, name: "Ida Bo", avatarUrl: null, mutual: 0 },
    ]);
    assertEquals(asked, [
      [
        "find_people",
        { p_me: ME, p_query: "ida", p_limit: MAX_FOUND, p_per_day: MAX_SEARCHES_PER_DAY },
      ],
    ]);
  },
);

Deno.test("nothing written asks nothing, and a day's searches have an end", async () => {
  const none = database({ data: [] });
  assertEquals([await findPeople(none.db, ME, " "), await findPeople(none.db, ME, 7)], [[], []]);
  assertEquals(none.asked, []);
  const refused = database({ error: { code: "PT429" } }, { calendar_shares: [] });
  const err = await assertRejects(() => findPeople(refused.db, ME, "ida"), HttpError, "tomorrow");
  assertEquals(err.status, 429);
});

Deno.test("who you are says whether you can be found, and lack a name to be found by", async () => {
  const about = async (login: Partial<Caller>, profile: Record<string, unknown> | null) => {
    const { db } = database({}, { profiles: profile });
    const who = await whoAmI(db, { id: ME, ...login } as Caller, "da");
    return [who.name, who.findable, who.needsName, who.beforeFriends];
  };
  const byEmail = { email: "ida.h@example.com", user_metadata: {} };
  // The part of an address stands in for a name in a group, never in the search.
  assertEquals(await about(byEmail, null), ["ida.h", false, true, false]);
  const chosen = { display_name: "Ida", name_is_custom: true, findable_since: "2026-12-26" };
  assertEquals(await about(byEmail, chosen), ["Ida", true, false, false]);
  const google = { email: "ida.h@example.com", user_metadata: { full_name: "Ida Holm" } };
  assertEquals(await about(google, null), ["Ida Holm", false, false, false]);
  // From before friends: told what is new, until they have been.
  assertEquals(await about(google, { before_friends: true }), ["Ida Holm", false, false, true]);
  // The switch is its own: off, they have still been told, and aren't told again.
  const { db } = database({}, { profiles: { ...chosen, searchable: false } });
  const off = await whoAmI(db, { id: ME, ...byEmail } as Caller, "da");
  assertEquals([off.findable, off.searchable], [true, false]);
});
