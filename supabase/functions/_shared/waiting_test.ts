import { assertEquals } from "jsr:@std/assert@1";
import { voteWaits, waitingFor } from "../events/waiting.ts";
import type { Db } from "./supabaseAdmin.ts";

interface Cases {
  now: string;
  cases: {
    name: string;
    status: string;
    mode: string;
    dates: { start: string; mine: string | null }[];
    waits: boolean;
  }[];
}
// The app's needsYourAnswer runs the same ones (src/api/waiting.test.ts).
const { now, cases } = JSON.parse(
  await Deno.readTextFile(new URL("../../testdata/waitingCases.json", import.meta.url)),
) as Cases;

const row = (c: Cases["cases"][number]) => ({
  status: c.status,
  mode: c.mode,
  event_proposal_dates: c.dates.map((d) => ({
    starts_at: d.start,
    event_responses: [
      // Somebody else's answer is never theirs.
      { profile_id: "bo", response: "accepted" },
      ...(d.mine ? [{ profile_id: "me", response: d.mine }] : []),
    ],
  })),
});

for (const c of cases) {
  Deno.test(`a vote waiting: ${c.name}`, () => {
    assertEquals(voteWaits(row(c), "me", Date.parse(now)), c.waits);
  });
}

/** Answers each table with these rows, whatever is asked. */
function fakeDb(tables: Record<string, unknown[]>): Db {
  return {
    from: (table: string) => {
      const query: Record<string, unknown> = {
        then: (done: (a: unknown) => void) => done({ data: tables[table] ?? [], error: null }),
      };
      for (const step of ["select", "eq", "gt", "is"]) query[step] = () => query;
      return query;
    },
  } as unknown as Db;
}

Deno.test("the number is votes, blind dates without them and asks together (#345)", async () => {
  const ask = (start: string) => ({
    asked_by: "bo",
    date_id: "d1",
    event_proposal_dates: {
      event_proposals: {
        id: "e9",
        title: "Middag",
        settings: {},
        mode: "vote",
        friend_groups: { id: "g1", name: "Fredagsholdet" },
        event_invitees: [{ profile_id: "bo" }],
        event_proposal_dates: [
          { id: "d1", starts_at: start, ends_at: start, declined_at: null, chosen_at: now },
        ],
      },
    },
  });
  const db = fakeDb({
    event_proposals: cases.map(row),
    blind_date_people: [{ blind_id: "b1" }],
    event_asks: [ask("2027-01-20T18:00:00Z"), ask("2027-01-02T18:00:00Z")],
  });
  const votes = cases.filter((c) => c.waits).length;
  assertEquals(await waitingFor(db, "me", Date.parse(now)), votes + 1 + 1);
  assertEquals(await waitingFor(fakeDb({}), "me"), 0);
});
