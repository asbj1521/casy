import { assertEquals } from "jsr:@std/assert@1";
import { overrides, duplicates, priorityFor } from "./eventPriority.ts";
Deno.test("priority applies to a single exact span, never a neighbour or duplicate", () => {
  const a = { source_id: "x", start_at: "2026-12-14T08:00:00Z", end_at: "2026-12-14T09:00:00Z" };
  const b = { ...a, end_at: "2026-12-14T10:00:00Z" };
  const choices = overrides([{ ...a, priority: "free" }]);
  const unique = duplicates([a, b]);
  assertEquals(priorityFor("x", "2026-12-14T09:00:00+01:00", a.end_at, choices, unique), "free");
  assertEquals(priorityFor("x", b.start_at, b.end_at, choices, unique), undefined);
  assertEquals(priorityFor("x", a.start_at, a.end_at, choices, duplicates([a, a])), undefined);
});
