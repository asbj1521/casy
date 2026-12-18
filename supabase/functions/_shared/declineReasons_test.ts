import { assertEquals } from "jsr:@std/assert@1";

import { cleanReason, MAX_REASON_LENGTH, readReasons } from "./declineReasons.ts";
import type { Db } from "./supabaseAdmin.ts";

Deno.test("a reason is a known kind, its line short and plain, and other needs one", () => {
  assertEquals(cleanReason({ kind: "work" }), { kind: "work", line: null });
  assertEquals(cleanReason({ kind: "work", line: "  " }), { kind: "work", line: null });
  assertEquals(cleanReason({ kind: "rest", line: "Jeg skal\nhjem – tidligt" }), {
    kind: "rest",
    line: "Jeg skalhjem, tidligt",
  });
  assertEquals(
    cleanReason({ kind: "late", line: "a".repeat(200) })?.line?.length,
    MAX_REASON_LENGTH,
  );
  assertEquals(cleanReason({ kind: "other" }), null);
  assertEquals(cleanReason({ kind: "other", line: "Det er min fødselsdag" })?.kind, "other");
  for (const junk of [null, "work", { kind: "lazy" }, {}]) assertEquals(cleanReason(junk), null);
});

Deno.test(
  "a reason is read by the suggester and the person who gave it, never the group",
  async () => {
    const rows = [
      { proposal_id: "mine", profile_id: "anna", kind: "work", line: "Jeg arbejder" },
      { proposal_id: "theirs", profile_id: "anna", kind: "rest", line: null },
      { proposal_id: "theirs", profile_id: "me", kind: "late", line: null },
    ];
    const db = {
      from: () => ({ select: () => ({ in: () => Promise.resolve({ data: rows, error: null }) }) }),
    } as unknown as Pick<Db, "from">;
    const read = await readReasons(db, "me", [
      { id: "mine", mine: true },
      { id: "theirs", mine: false },
    ]);
    assertEquals(read.get("mine"), [{ profileId: "anna", kind: "work", line: "Jeg arbejder" }]);
    assertEquals(read.get("theirs"), [{ profileId: "me", kind: "late", line: null }]);
  },
);
