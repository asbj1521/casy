// The pure parts of planning with friends (#285); the function itself is
// groups/planWith.ts, tested here with the rest of the shared code CI runs.
import { assertEquals } from "jsr:@std/assert@1";

import { MAX_PICKED_FRIENDS, namesTogether, readPicked, samePeople } from "../groups/planWith.ts";

const ME = "00000000-0000-4000-8000-000000000000";
const id = (n: number) => `00000000-0000-4000-8000-${String(n).padStart(12, "0")}`;

Deno.test("a pick is friends' ids, once each, never your own, and not too many", () => {
  assertEquals(readPicked([id(1), id(2), id(1)], ME), [id(1), id(2)]);
  assertEquals(readPicked([], ME), null);
  assertEquals(readPicked([ME], ME), null);
  assertEquals(readPicked(["not-an-id"], ME), null);
  assertEquals(readPicked("x", ME), null);
  const many = Array.from({ length: MAX_PICKED_FRIENDS + 1 }, (_, i) => id(i + 1));
  assertEquals(readPicked(many, ME), null);
});

Deno.test("the names read as a sentence, in the planner's language, cut to fit", () => {
  assertEquals(namesTogether(["Mia"], "da"), "Mia");
  assertEquals(namesTogether(["Mia", "Tilde"], "da"), "Mia og Tilde");
  assertEquals(namesTogether(["Mia", "Tilde", "Jonas"], "en"), "Mia, Tilde and Jonas");
  const long = namesTogether(Array(12).fill("Bartholomæus"), "da");
  assertEquals(long.length <= 60, true);
  assertEquals(long.endsWith("…"), true);
});

Deno.test("the same people in any order are the same group, and one more is not", () => {
  assertEquals(samePeople([ME, id(1), id(2)], [id(2), ME, id(1)]), true);
  assertEquals(samePeople([ME, id(1)], [ME, id(1), id(2)]), false);
  assertEquals(samePeople([ME, id(1)], [ME, id(2)]), false);
});
