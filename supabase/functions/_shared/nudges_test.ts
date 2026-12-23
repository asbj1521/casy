import { assertEquals } from "jsr:@std/assert@1";
import type { BuiltRule } from "./builtRules.ts";
import { checkNudges } from "../events/nudges.ts";
import type { Db } from "./supabaseAdmin.ts";
import { freeDay, isDue, nudgesOf, type Seen } from "./nudges.ts";

const DAY = 86_400_000;
// A Monday, 17:20 in Denmark.
const now = Date.parse("2027-04-05T15:20:00Z");
const midnight = (iso: string) => Date.parse(`${iso}T00:00:00+02:00`);
const span = (iso: string, from: number, to: number) => ({
  start: midnight(iso) + from * 3_600_000,
  end: midnight(iso) + to * 3_600_000,
});
const any = { days: null, hour: null, minutes: 180 };

const rule = (id: string, groups: string[], set: BuiltRule["set"]): BuiltRule => ({
  id,
  effect: "nudge",
  any: [[{ fact: "group", groups }]],
  except: [],
  set,
});

Deno.test("each group is watched once, by the rule that is due first", () => {
  const rules = [
    rule("a", ["g1", "g2"], [{ fact: "unmet", days: 42 }]),
    rule(
      "b",
      ["g1"],
      [
        { fact: "unmet", days: 30 },
        { fact: "weekday", days: [6] },
        { fact: "lasts", minutes: 60 },
      ],
    ),
    { ...rule("c", ["g3"], [{ fact: "starts", hour: 9 }]), effect: "set" as const },
  ];
  assertEquals(nudgesOf(rules), [
    { groupId: "g1", unmet: 30, days: [6], hour: null, minutes: 60 },
    { groupId: "g2", unmet: 42, days: null, hour: null, minutes: 180 },
  ]);
});

Deno.test("it is due when it has been that long, and nothing is on its way", () => {
  const joined = now - 200 * DAY;
  const met = (ago: number, more: Partial<Seen> = {}): Seen => ({
    agreed: { start: now - ago * DAY - 3_600_000, end: now - ago * DAY },
    voting: [],
    repeats: false,
    ...more,
  });
  assertEquals(isDue(30, joined, [met(31), met(90)], now), true);
  assertEquals(isDue(30, joined, [met(29), met(90)], now), false);
  // Never met: since they joined.
  assertEquals(isDue(30, joined, [], now), true);
  assertEquals(isDue(30, now - 5 * DAY, [], now), false);
  // Agreed ahead, voted about, or every week anyway.
  assertEquals(isDue(30, joined, [met(-3)], now), false);
  const vote = (start: number): Seen => ({
    agreed: null,
    voting: [{ start, end: start + 1 }],
    repeats: false,
  });
  assertEquals(isDue(30, joined, [vote(now + DAY)], now), false);
  assertEquals(isDue(30, joined, [vote(now - DAY)], now), true);
  assertEquals(isDue(30, joined, [met(90, { repeats: true })], now), false);
});

Deno.test("the day is the soonest weekend, else the soonest evening everyone has", () => {
  // Thursday the 8th is the first day looked at: the weekend goes before it.
  assertEquals(freeDay(any, [], now), midnight("2027-04-09"));
  const busy = [span("2027-04-09", 18, 23), span("2027-04-10", 12, 20)];
  assertEquals(freeDay(any, busy, now), midnight("2027-04-11"));
  // Three hours between two things on the Saturday are enough.
  const gap = [span("2027-04-09", 18, 23), span("2027-04-10", 8, 12), span("2027-04-10", 15, 23)];
  assertEquals(freeDay(any, gap, now), midnight("2027-04-10"));
  // No weekend for three weeks: a weekday evening before one further off.
  const weekends = [9, 16, 23].map((d) => ({
    start: midnight(`2027-04-${String(d).padStart(2, "0")}`),
    end: midnight(`2027-04-${String(d).padStart(2, "0")}`) + 3 * DAY,
  }));
  assertEquals(freeDay(any, weekends, now), midnight("2027-04-08"));
  // Work by day leaves the evening.
  assertEquals(freeDay(any, [...weekends, span("2027-04-08", 8, 16)], now), midnight("2027-04-08"));
  assertEquals(freeDay(any, [{ start: now, end: now + 60 * DAY }], now), null);
});

Deno.test("the rule's own day, hour and length are kept", () => {
  const saturday = { days: [6], hour: 19, minutes: 240 };
  assertEquals(freeDay(saturday, [], now), midnight("2027-04-10"));
  // Free at noon is no use at 19.
  assertEquals(freeDay(saturday, [span("2027-04-10", 21, 22)], now), midnight("2027-04-17"));
  assertEquals(freeDay({ days: [3], hour: null, minutes: 480 }, [], now), midnight("2027-04-14"));
});

Deno.test("never at Christmas, and right across the clocks changing", () => {
  const advent = Date.parse("2027-12-20T15:20:00Z");
  const mondayOn = { days: [5], hour: null, minutes: 180 };
  // Friday the 24th is out, the 31st too.
  assertEquals(freeDay(mondayOn, [], advent), Date.parse("2028-01-07T00:00:00+01:00"));
  const march = Date.parse("2027-03-22T15:20:00Z");
  assertEquals(
    freeDay({ days: [7], hour: 10, minutes: 60 }, [], march),
    Date.parse("2027-03-28T00:00:00+01:00"),
  );
});

/** A database that answers each table with these rows, whatever is asked, and notes what is told. */
function fakeDb(tables: Record<string, unknown[]>) {
  const told: Record<string, unknown>[] = [];
  const chain = (rows: unknown[]) => {
    const answer = { data: rows, error: null, count: rows.length };
    const query: unknown = new Proxy(() => {}, {
      get: (_, key) => {
        if (key === "then") return (done: (a: unknown) => void) => done(answer);
        if (key === "maybeSingle")
          return () => Promise.resolve({ data: rows[0] ?? null, error: null });
        return () => query;
      },
    });
    return query;
  };
  const db = {
    from: (table: string) => chain(tables[table] ?? []),
    rpc: (_name: string, args: Record<string, unknown>) => {
      told.push(args);
      return Promise.resolve({ data: true, error: null });
    },
  } as unknown as Db;
  return { db, told };
}

Deno.test(
  "only the rule's owner is told, once it is due, of a day all are free (#299)",
  async () => {
    const members = ["me", "bo"].map((profile_id) => ({
      group_id: "g1",
      profile_id,
      joined_at: "2026-01-01T00:00:00Z",
    }));
    const event = (from: string, to: string, status = "scheduled") => ({
      profile_id: "me",
      event_proposals: {
        group_id: "g1",
        status,
        mode: "vote",
        settings: null,
        event_proposal_dates: [
          {
            id: "d1",
            starts_at: from,
            ends_at: to,
            declined_at: null,
            created_at: from,
            chosen_at: status === "scheduled" ? from : null,
          },
        ],
      },
    });
    const tables = {
      personal_rules: [
        {
          profile_id: "me",
          built: [
            rule(
              "a",
              ["g1"],
              [
                { fact: "unmet", days: 30 },
                { fact: "weekday", days: [6] },
              ],
            ),
          ],
        },
      ],
      friend_groups: [{ hidden: false }],
      group_members: members,
      push_devices: [{ token: "t" }],
      // Bo is away the first Saturday.
      casy_entries: [
        {
          profile_id: "bo",
          kind: "away",
          start_at: "2027-04-09T22:00:00Z",
          end_at: "2027-04-11T22:00:00Z",
          purpose: null,
          priority: null,
        },
      ],
    };
    const run = async (more: Record<string, unknown[]>) => {
      const { db, told } = fakeDb({ ...tables, ...more });
      const sent = await checkNudges(db, now);
      return { sent, told };
    };
    const longAgo = event("2027-02-06T17:00:00Z", "2027-02-06T20:00:00Z");
    assertEquals(await run({ event_invitees: [longAgo] }), {
      sent: 1,
      told: [
        {
          p_profile_id: "me",
          p_group_id: "g1",
          p_day: "2027-04-16T22:00:00.000Z",
          p_told_before: new Date(now - 30 * DAY + 3_600_000).toISOString(),
        },
      ],
    });
    const quiet = async (more: Record<string, unknown[]>) => (await run(more)).told.length;
    // Met lately, a vote open, told lately, no phone, or no longer in the group.
    const lately = event("2027-03-20T17:00:00Z", "2027-03-20T20:00:00Z");
    assertEquals(await quiet({ event_invitees: [longAgo, lately] }), 0);
    const vote = event("2027-04-20T17:00:00Z", "2027-04-20T20:00:00Z", "pending");
    assertEquals(await quiet({ event_invitees: [longAgo, vote] }), 0);
    assertEquals(
      await quiet({ rule_nudges: [{ group_id: "g1", told_at: "2027-03-20T15:20:00Z" }] }),
      0,
    );
    assertEquals(await quiet({ push_devices: [] }), 0);
    assertEquals(await quiet({ group_members: [] }), 0);
    // A no to the last date is no time they met; told long ago, they are told again.
    assertEquals(
      await quiet({ event_invitees: [lately], event_responses: [{ date_id: "d1" }] }),
      1,
    );
    assertEquals(
      await quiet({ rule_nudges: [{ group_id: "g1", told_at: "2027-03-06T15:20:03Z" }] }),
      1,
    );
  },
);
