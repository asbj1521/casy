import { assertEquals } from "jsr:@std/assert@1";

import { factsOfMembers, NOT_PREFERRED, scoreDates } from "./rankDates.ts";
import type { Db } from "./supabaseAdmin.ts";

const row = (profile_id: string, starts_at: string, level: string, avoid: string[] = []) => ({
  profile_id,
  starts_at,
  level,
  avoid,
  prep_days: 0,
});

/**
 * A database whose ai_day_facts holds `rows` and personal_rules `rules`,
 * answering the queries the ranking makes; the group is a, b and c.
 */
function fakeDb(rows: unknown[], rules: unknown[] = []) {
  const asked: { table?: string; ids?: string[] } = {};
  const db = {
    from: (table: string) => ({
      select: () => ({
        eq: () =>
          Promise.resolve({ data: ["a", "b", "c"].map((id) => ({ profile_id: id })), error: null }),
        in: (_column: string, ids: string[]) => {
          if (table !== "personal_rules") Object.assign(asked, { table, ids });
          const data = (table === "personal_rules" ? rules : rows).filter((r) =>
            ids.includes((r as { profile_id: string }).profile_id),
          );
          // Read page by page (pages.ts), as the API never hands back more than 1,000.
          const sorted = {
            order: () => sorted,
            range: (from: number, to: number) =>
              Promise.resolve({
                data: data.slice(from, Math.min(to + 1, from + 1000)),
                error: null,
                count: data.length,
              }),
          };
          return Object.assign(Promise.resolve({ data, error: null }), sorted);
        },
      }),
    }),
  } as unknown as Db;
  return { db, asked };
}

Deno.test("each member's facts come back in the order the members were given", async () => {
  const { db, asked } = fakeDb([
    row("b", "2026-10-10T07:00:00Z", "critical", ["alcohol", "nonsense"]),
    row("a", "2026-10-12T07:00:00Z", "high"),
  ]);
  const facts = await factsOfMembers(db, ["a", "b", "c"]);
  assertEquals(asked, { table: "ai_day_facts", ids: ["a", "b", "c"] });
  assertEquals(
    facts.map((f) => f.length),
    [1, 1, 0],
  );
  assertEquals(facts[1][0], {
    start: Date.parse("2026-10-10T07:00:00Z"),
    level: "critical",
    avoid: ["alcohol"],
    prepDays: 0,
  });
});

Deno.test("everyone's facts are read when there are more than 1,000 of them (#324)", async () => {
  const many = ["a", "b", "c"].flatMap((id) =>
    Array.from({ length: 400 }, () => row(id, "2026-10-10T07:00:00Z", "high")),
  );
  const facts = await factsOfMembers(fakeDb(many).db, ["a", "b", "c"]);
  assertEquals(
    facts.map((f) => f.length),
    [400, 400, 400],
  );
});

Deno.test("nobody sharing anything scores every date 100", async () => {
  const { db } = fakeDb([]);
  const answer = await scoreDates(db, {
    groupId: "g",
    members: ["a", "b"],
    profile: null,
    single: true,
    dates: [{ start: "2026-10-09T16:00:00Z", end: "2026-10-09T18:00:00Z" }],
  });
  // Nothing was counted, so the 100 says nothing and no score is shown.
  assertEquals(answer, { scores: [100], counted: 0 });
});

Deno.test(
  "a date the night before someone's critical event scores below one that is not",
  async () => {
    // b has a critical exam on Saturday 10 Oct at 09:00 Copenhagen time, keeping clear of late nights.
    const { db } = fakeDb([row("b", "2026-10-10T07:00:00Z", "critical", ["lateNight"])]);
    const { scores, counted } = await scoreDates(db, {
      groupId: "g",
      members: ["a", "b"],
      profile: { effects: [], runsLate: false, strain: "light", recoveryDays: 0 },
      single: true,
      dates: [
        // Friday 18:00 to 00:30: a late night before the exam.
        { start: "2026-10-09T16:00:00Z", end: "2026-10-09T22:30:00Z" },
        // The Wednesday before: nothing near it.
        { start: "2026-10-07T16:00:00Z", end: "2026-10-07T18:00:00Z" },
      ],
    });
    assertEquals(scores, [50, 100]);
    assertEquals(counted, 1);
  },
);

Deno.test(
  "a date someone prefers scores above one they don't, less than a clash costs",
  async () => {
    const built = (id: string, any: unknown, effect = "prefer") => ({
      profile_id: id,
      built: [{ id: "r", effect, any, except: [] }],
    });
    const saturdays = [[{ fact: "weekday", days: [6] }]];
    const dates = [
      { start: "2026-10-09T16:00:00Z", end: "2026-10-09T18:00:00Z" }, // a Friday
      { start: "2026-10-10T16:00:00Z", end: "2026-10-10T18:00:00Z" },
    ];
    const score = (rules: unknown[]) =>
      scoreDates(fakeDb([], rules).db, {
        groupId: "g",
        members: ["a", "b"],
        profile: null,
        single: true,
        dates,
      });
    assertEquals(await score([built("b", saturdays)]), {
      scores: [100 - (100 * NOT_PREFERRED) / 2, 100].map(Math.round),
      counted: 1,
    });
    // A wish none of the dates meets, or all of them, tells them apart no better than none.
    const nothing = { scores: [100, 100], counted: 0 };
    assertEquals(await score([built("b", [[{ fact: "weekday", days: [1] }]])]), nothing);
    assertEquals(await score([built("b", [[{ fact: "weekday", days: [5, 6] }]])]), nothing);
    assertEquals(await score([built("b", saturdays, "never")]), nothing);
    // The group's size is everyone in it (three), not the two invited.
    const small = [
      [
        { fact: "groupSize", min: 3, max: 3 },
        { fact: "weekday", days: [6] },
      ],
    ];
    assertEquals((await score([built("b", small)])).counted, 1);
  },
);
