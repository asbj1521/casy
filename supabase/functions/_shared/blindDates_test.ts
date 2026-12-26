import { assert, assertEquals } from "jsr:@std/assert@1";
import { listBlindDates } from "../blind-dates/list.ts";
import { askGroup, look } from "../blind-dates-run/run.ts";
import { groupBusy } from "../groups/busy.ts";
import {
  blindGroups,
  hasBlindDates,
  blindSettings,
  drawDay,
  goodDays,
  looks,
  saysYes,
  sealAnswer,
  stillFree,
} from "./blindDates.ts";
import type { Db } from "./supabaseAdmin.ts";

const HOUR = 3_600_000;
const KEY = btoa("0123456789abcdef0123456789abcdef");
// Sunday 3 January 2027, five o'clock in Denmark.
const sunday = Date.parse("2027-01-03T16:00:00Z");
const on = (day: string, hour: number, zone = "+01:00") =>
  Date.parse(`${day}T${String(hour).padStart(2, "0")}:00:00${zone}`);
const busy = (day: string, from: number, to: number) => ({
  start: on(day, from),
  end: on(day, to),
});
const people = (...ids: string[]) =>
  ids.map((id) => ({ id, busy: [] as ReturnType<typeof busy>[] }));

Deno.test(
  "a day is from Friday the same week to two weeks ahead, after work or earlier at weekends",
  () => {
    const days = goodDays(people("a", "b", "c"), 3, [], sunday);
    assertEquals(days.length, 10);
    assertEquals(days[0].start, on("2027-01-08", 17));
    assertEquals(days[0].end, on("2027-01-08", 21));
    assertEquals(days.at(-1)!.start, on("2027-01-17", 17));
    // Sooner is better, and a Friday better than a Tuesday.
    const value = (day: string) => days.find((d) => d.start === on(day, 17))!.value;
    assert(value("2027-01-08") > value("2027-01-15"));
    assert(value("2027-01-15") > value("2027-01-12"));
  },
);

Deno.test("about two in three can, and at least three", () => {
  const away = (id: string) => ({
    id,
    busy: [busy("2027-01-01", 0, 0), { start: sunday, end: sunday + 30 * 24 * HOUR }],
  });
  assertEquals(goodDays([...people("a", "b"), away("c")], 3, [], sunday), []);
  const five = goodDays([...people("a", "b", "c", "d"), away("e")], 5, [], sunday);
  assertEquals(five[0].can, ["a", "b", "c", "d"]);
  // Three of five are too few; three of four are enough.
  assertEquals(goodDays([...people("a", "b", "c"), away("d"), away("e")], 5, [], sunday), []);
  assertEquals(goodDays([...people("a", "b", "c"), away("d")], 4, [], sunday)[0].can.length, 3);
});

Deno.test("the hour is the one most can, and the group's own plans stay clear", () => {
  const [a, b, c] = people("a", "b", "c");
  c.busy.push(busy("2027-01-09", 18, 22));
  const saturday = goodDays([a, b, c], 3, [], sunday).find(
    (d) => new Date(d.start).getUTCDate() === 9,
  )!;
  assertEquals(saturday.start, on("2027-01-09", 14));
  const near = goodDays([a, b, c], 3, [busy("2027-01-10", 12, 14)], sunday);
  assertEquals(near[0].start, on("2027-01-14", 17));
  // Never at Christmas.
  const xmas = goodDays(people("a", "b", "c"), 3, [], Date.parse("2026-12-20T16:00:00Z"));
  assertEquals(new Date(xmas[0].start).toISOString().slice(0, 10), "2026-12-27");
});

Deno.test("the better days are drawn more often, and all of them can be", () => {
  const days = [{ value: 1 }, { value: 0.5 }];
  assertEquals(drawDay(days, 0), days[0]);
  assertEquals(drawDay(days, 0.79), days[0]);
  assertEquals(drawDay(days, 0.81), days[1]);
  assertEquals(drawDay(days, 0.9999999), days[1]);
  assertEquals(drawDay([], 0.5), null);
});

Deno.test(
  "told on Wednesday, one week in three not, and at last the evening before or on Sunday",
  () => {
    const friday = on("2027-01-08", 17);
    assertEquals(looks(sunday, friday, 0.5), {
      first: on("2027-01-06", 17),
      last: on("2027-01-07", 17),
    });
    assertEquals(looks(sunday, friday, 0.2).first, null);
    assertEquals(looks(sunday, on("2027-01-16", 17), 0.5).last, on("2027-01-10", 17));
    // Five o'clock stays five o'clock when the clocks change on 28 March.
    const before = Date.parse("2027-03-21T16:00:00Z");
    assertEquals(
      looks(before, on("2027-04-02", 17, "+02:00"), 0.5).last,
      on("2027-03-28", 17, "+02:00"),
    );
  },
);

Deno.test("a yes drops when the day has filled up", () => {
  const span = busy("2027-01-08", 17, 21);
  assert(stillFree([], span));
  assert(stillFree([busy("2027-01-08", 16, 18)], span));
  assert(!stillFree([busy("2027-01-08", 18, 20)], span));
});

Deno.test("a yes and a no are kept the same length, and only in their own place", async () => {
  const [blind, me, other] = [1, 2, 3].map((n) => `00000000-0000-4000-8000-00000000000${n}`);
  const yes = await sealAnswer(blind, me, true, KEY);
  const no = await sealAnswer(blind, me, false, KEY);
  assertEquals(yes.length, no.length);
  assert(yes !== (await sealAnswer(blind, me, true, KEY)));
  assertEquals(await saysYes(yes, blind, me, KEY), true);
  assertEquals(await saysYes(no, blind, me, KEY), false);
  assertEquals(await saysYes(null, blind, me, KEY), false);
  assertEquals(await saysYes(yes, blind, other, KEY), false);
});

Deno.test("nobody is asked until the secret says which groups", () => {
  const id = "00000000-0000-4000-8000-000000000001";
  assertEquals(blindGroups(""), []);
  assertEquals(blindGroups("nonsense"), []);
  assertEquals(blindGroups(` ${id}, `), [id]);
  assertEquals(blindGroups("all"), null);
  // Its switch is shown by the same rule.
  assertEquals(hasBlindDates(id, blindGroups("")), false);
  assertEquals(hasBlindDates(id, blindGroups(id)), true);
  assertEquals(hasBlindDates(id, blindGroups("00000000-0000-4000-8000-000000000002")), false);
  assertEquals(hasBlindDates(id, blindGroups("all")), true);
});

/** Answers every question with the table's rows as they are; keeps what is called and changed. */
function fakeDb(tables: Record<string, unknown[]>, answers: Record<string, unknown> = {}) {
  const calls: [string, Record<string, unknown>][] = [];
  const from = (table: string) => {
    const query: Record<string, unknown> = new Proxy(
      {},
      {
        get(_, name) {
          if (name === "then") {
            const data = tables[table] ?? [];
            return (resolve: (v: unknown) => void) =>
              resolve({ data, error: null, count: data.length });
          }
          if (name === "maybeSingle") {
            return () => Promise.resolve({ data: tables[table]?.[0] ?? null, error: null });
          }
          return (value: Record<string, unknown>) => {
            if (name === "update" || name === "insert") calls.push([`${table} ${name}`, value]);
            return query;
          };
        },
      },
    );
    return query;
  };
  const rpc = (name: string, args: Record<string, unknown>) => {
    calls.push([name, args]);
    return Promise.resolve({ data: answers[name] ?? null, error: null });
  };
  const storage = {
    from: () => ({ createSignedUrls: () => Promise.resolve({ data: [], error: null }) }),
  };
  return { db: { from, rpc, storage } as unknown as Db, calls };
}

const G = "00000000-0000-4000-8000-0000000000aa";
const B = "00000000-0000-4000-8000-0000000000bb";
const [ana, bo, cy] = ["a1", "b2", "c3"].map((n) => `00000000-0000-4000-8000-0000000000${n}`);

Deno.test("what the others get is the same before and after an answer", async () => {
  const seenByBo = async (answers: Record<string, string | null>) => {
    const { db } = fakeDb({
      blind_date_people: [
        {
          blind_id: B,
          answer: null,
          blind_dates: {
            group_id: G,
            starts_at: "2027-01-08T16:00:00Z",
            ends_at: "2027-01-08T20:00:00Z",
            status: "asking",
            last_look: "2027-01-07T16:00:00Z",
            friend_groups: { name: "Fredagsklubben", picture_path: null, group_members: [1, 2, 3] },
            // More than is asked for: none of it may come through.
            blind_date_people: [ana, bo, cy].map((profile_id) => ({
              profile_id,
              answer: answers[profile_id] ?? null,
            })),
          },
        },
      ],
      profiles: [ana, bo, cy].map((id, i) => ({ id, display_name: "ABC"[i], avatar_path: null })),
    });
    return JSON.stringify(await listBlindDates(db, bo, "da", sunday));
  };
  const before = await seenByBo({});
  assertEquals(await seenByBo({ [ana]: "v1:yes:x", [cy]: "v1:no:x" }), before);
  const [question] = JSON.parse(before);
  assertEquals(question.answered, false);
  assertEquals(question.everyone, true);
  // You last.
  assertEquals(
    question.people.map((p: { profileId: string }) => p.profileId),
    [ana, cy, bo],
  );
});

Deno.test("someone who isn't in it can't see that those who are on are busy then", async () => {
  const evening = { starts_at: "2027-01-08T16:00:00+00:00", ends_at: "2027-01-08T20:00:00+00:00" };
  const event = {
    id: "e1",
    group_id: G,
    settings: { kind: "single" },
    event_invitees: [{ profile_id: ana }],
    near: [{ id: "d1" }],
    dates: [
      {
        ...evening,
        declined_at: null,
        created_at: evening.starts_at,
        chosen_at: evening.starts_at,
        event_responses: [],
      },
    ],
    event_proposal_dates: [evening],
  };
  const yes = { asked_at: evening.starts_at, agreed_at: evening.starts_at, declined_at: null };
  const tables = (friends: boolean) => ({
    friend_groups: [{ hidden: false }],
    calendar_shares: friends ? [{ a: ana, b: bo, asked_by: ana, ...yes }] : [],
    group_members: [ana, bo].map((profile_id) => ({ profile_id, group_id: G })),
    blind_dates: [{ id: B }],
    event_proposals: [event],
    calendar_sources: [
      {
        id: "s1",
        purpose: null,
        priority: "normal",
        event_priorities: [],
        calendar_connections: {
          profile_id: ana,
          provider: "apple",
          last_synced_at: evening.starts_at,
        },
      },
    ],
    // The same evening, read back from the calendar we put it in, and a dentist.
    calendar_busy_cache: [
      {
        source_id: "s1",
        start_at: "2027-01-08T16:00:00Z",
        end_at: "2027-01-08T20:00:00Z",
        guess: null,
      },
      {
        source_id: "s1",
        start_at: "2027-01-07T08:00:00Z",
        end_at: "2027-01-07T09:00:00Z",
        guess: null,
      },
    ],
  });
  const range = [new Date(sunday), new Date(sunday + 14 * 24 * HOUR)] as const;
  const starts = (blocks: { start: string }[]) => blocks.map((b) => Date.parse(b.start));
  const answer = (friends: boolean, seenBy?: string) =>
    groupBusy(fakeDb(tables(friends)).db, G, [ana, bo], ...range, { seenBy });
  const [dentist, date] = [Date.parse("2027-01-07T08:00:00Z"), Date.parse("2027-01-08T16:00:00Z")];
  // As a friend, and among those whose time counts without a name (#334).
  assertEquals(starts((await answer(true, bo)).busy[ana]), [dentist]);
  const stranger = await answer(false, bo);
  assertEquals([stranger.busy[ana], stranger.others!.map(starts)], [[], [[dentist]]]);
  // Ana herself, and our own search for the group, know.
  assert(starts((await answer(false, ana)).busy[ana]).includes(date));
  assert(starts((await answer(false)).busy[ana]).includes(date));
});

Deno.test("two who are on make it an event; one alone never does", async () => {
  const due = async (yes: Record<string, boolean>, entries: unknown[] = [], now = sunday) => {
    const { db, calls } = fakeDb(
      {
        group_members: [ana, bo, cy].map((profile_id) => ({ profile_id })),
        casy_entries: entries,
      },
      { blind_on: "e1" },
    );
    const blind_date_people = await Promise.all(
      [ana, bo, cy].map(async (profile_id) => ({
        profile_id,
        answer: profile_id in yes ? await sealAnswer(B, profile_id, yes[profile_id], KEY) : null,
      })),
    );
    const event = await look(
      db,
      {
        id: B,
        group_id: G,
        starts_at: "2027-01-08T16:00:00Z",
        ends_at: "2027-01-08T20:00:00Z",
        last_look: "2027-01-07T16:00:00Z",
        blind_date_people,
      },
      KEY,
      now,
    );
    return { event, calls };
  };
  const two = await due({ [ana]: true, [bo]: true, [cy]: false });
  assertEquals(two.event, "e1");
  assertEquals(
    (two.calls[0][1].p_going as { id: string }[]).map((p) => p.id),
    [ana, bo],
  );
  assertEquals(two.calls[0][1].p_settings, { kind: "single", durationMinutes: 240, startHour: 17 });
  // One: looked at again later, or over for good when it was the last time.
  assertEquals((await due({ [ana]: true, [bo]: false })).calls, [
    ["blind_dates update", { first_look: null }],
  ]);
  const last = Date.parse("2027-01-07T16:00:00Z");
  assertEquals((await due({ [ana]: true }, [], last)).calls, [["blind_over", { p_id: B }]]);
  // Bo's evening has filled up since.
  const dinner = {
    profile_id: bo,
    kind: "busy",
    start_at: "2027-01-08T17:00:00Z",
    end_at: "2027-01-08T20:00:00Z",
    purpose: null,
    priority: null,
  };
  assertEquals((await due({ [ana]: true, [bo]: true }, [dinner])).event, null);
});

Deno.test(
  "only those who can and want to are asked, and nobody while the group is voting",
  async () => {
    const four = [
      ana,
      bo,
      cy,
      "00000000-0000-4000-8000-0000000000d4",
      "00000000-0000-4000-8000-0000000000e5",
    ];
    const tables = {
      // The last one has switched it off.
      group_members: four.map((profile_id, i) => ({ profile_id, prime_dates: i < 4 })),
      // The one before is away all along; everyone has told us something.
      casy_entries: four.map((profile_id, i) => ({
        profile_id,
        kind: "away",
        start_at: i === 3 ? "2027-01-04T00:00:00Z" : "2027-01-04T08:00:00Z",
        end_at: i === 3 ? "2027-02-01T00:00:00Z" : "2027-01-04T09:00:00Z",
        purpose: null,
        priority: null,
      })),
    };
    const { db, calls } = fakeDb(tables, { blind_ask: B });
    assertEquals(await askGroup(db, G, sunday, () => 0), true);
    assertEquals(calls, [
      [
        "blind_ask",
        {
          p_group_id: G,
          p_starts_at: "2027-01-08T16:00:00.000Z",
          p_ends_at: "2027-01-08T20:00:00.000Z",
          p_people: [ana, bo, cy],
          p_first_look: null,
          p_last_look: "2027-01-07T16:00:00.000Z",
        },
      ],
    ]);
    const vote = {
      status: "pending",
      settings: null,
      event_invitees: [],
      dates: [{ starts_at: "2027-01-20T16:00:00Z" }],
    };
    assertEquals(
      await askGroup(fakeDb({ ...tables, event_proposals: [vote] }).db, G, sunday),
      false,
    );
    // The day has been asked about before: another one.
    const again = fakeDb({ ...tables, blind_dates: [{ starts_at: "2027-01-08T16:00:00Z" }] });
    await askGroup(again.db, G, sunday, () => 0);
    assertEquals(again.calls[0][1].p_starts_at, "2027-01-09T16:00:00.000Z");
  },
);

Deno.test("the event is set to its own hour", () => {
  assertEquals(blindSettings(on("2027-07-10", 14, "+02:00")).startHour, 14);
});
