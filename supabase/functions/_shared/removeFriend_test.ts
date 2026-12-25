import { assertEquals, assertRejects } from "jsr:@std/assert@1";

// groups/friends.ts, tested here with the rest of the shared code CI runs.
import { removeFriend } from "../groups/friends.ts";
import { HttpError } from "./http.ts";
import type { Db } from "./supabaseAdmin.ts";

const id = (n: number) => `00000000-0000-4000-8000-${String(n).padStart(12, "0")}`;
const [ME, FRIEND] = [id(1), id(2)];

/** A database that only notes which rows it is asked to delete. */
function noting() {
  const deleted: string[] = [];
  const or = (filter: string) => {
    deleted.push(filter);
    return Promise.resolve({ error: null });
  };
  return { deleted, db: { from: () => ({ delete: () => ({ or }) }) } as unknown as Db };
}

Deno.test("removing a friend deletes the two of you, both ways, and nothing else", async () => {
  const { deleted, db } = noting();
  await removeFriend(db, ME, FRIEND);
  assertEquals(deleted, [
    `and(profile_id.eq.${ME},friend_id.eq.${FRIEND}),and(profile_id.eq.${FRIEND},friend_id.eq.${ME})`,
  ]);
});

Deno.test("anything but another person's id is refused before the database is asked", async () => {
  for (const wrong of ["", "not-an-id", ME, `${FRIEND} `, `${FRIEND},${ME}`, `${FRIEND})`]) {
    const { deleted, db } = noting();
    await assertRejects(() => removeFriend(db, ME, wrong), HttpError);
    assertEquals(deleted, []);
  }
});
