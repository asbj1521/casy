import { assertEquals, assertRejects } from "jsr:@std/assert@1";

import {
  answerShare,
  ASK_STANDS_MS,
  askToShare,
  countedFor,
  groupsOffered,
  MAX_ASKS_PER_DAY,
  onAsk,
  pairOf,
  type ShareRow,
  shareFor,
  sharesOf,
  stopSharing,
  visibleTo,
  withdrawAsk,
} from "./calendarShares.ts";
import type { Db } from "./supabaseAdmin.ts";
import { cantNames } from "../events/list.ts";
import { groupBusy } from "../groups/busy.ts";
import { isOneWholeDay } from "./eventPriority.ts";
import {
  addFriendByLink,
  listFriends,
  makeFriendLink,
  previewFriendLink,
  removeFriend,
} from "../groups/friends.ts";
import { resolveInvitees, sendInvites } from "../groups/invitations.ts";
import { groupForFriends } from "../groups/planWith.ts";

const id = (n: number) => `00000000-0000-4000-8000-${String(n).padStart(12, "0")}`;
const [ME, IDA, BO, EVA] = [id(1), id(2), id(3), id(4)];
const now = Date.now();
const ago = (ms: number) => new Date(now - ms).toISOString();
const DAY = 86_400_000;

type Row = Record<string, unknown>;

const row = (asker: string, other: string, more: Partial<ShareRow> = {}): ShareRow & Row => ({
  ...pairOf(asker, other),
  asked_by: asker,
  asked_at: ago(DAY),
  agreed_at: null,
  declined_at: null,
  ...more,
});

/** Tables in memory, with the filters the code uses really applied. `asked` is every id a read asked for. */
function memory(tables: Record<string, Row[]>, answers: Record<string, unknown> = {}) {
  const asked = new Set<string>();
  const at = (r: Row, path: string): unknown =>
    path.split(".").reduce<unknown>((v, k) => (v as Row | undefined)?.[k], r);
  const time = (r: Row, path: string) => Date.parse(String(at(r, path)));
  const from = (table: string) => {
    const rows = (tables[table] ??= []);
    const tests: ((r: Row) => boolean)[] = [];
    let write: ((hits: Row[]) => void) | null = null;
    let one = false;
    let clash = false;
    const keep = (test: (r: Row) => boolean) => (tests.push(test), query);
    const condition = (text: string): ((r: Row) => boolean) => {
      const there = /^(.+)\.not\.is\.null$/.exec(text)?.[1].replace("->", ".");
      if (there) return (r) => (at(r, there) ?? null) !== null;
      const among = /^(\w+)\.in\.\((.*)\)$/.exec(text);
      if (among) return (r) => among[2].split(",").includes(String(at(r, among[1])));
      const [, path, value] = /^(\w+)\.eq\.(.+)$/.exec(text)!;
      return (r) => at(r, path) === value;
    };
    const query: Row = {
      select: () => query,
      order: () => query,
      range: () => query,
      limit: () => query,
      eq: (path: string, value: unknown) => keep((r) => at(r, path) === value),
      in: (path: string, values: unknown[]) => {
        values.forEach((v) => asked.add(String(v)));
        return keep((r) => values.includes(at(r, path)));
      },
      match: (want: Row) => keep((r) => Object.entries(want).every(([k, v]) => r[k] === v)),
      is: (path: string, value: null) => keep((r) => (at(r, path) ?? null) === value),
      not: (path: string) => keep((r) => (at(r, path) ?? null) !== null),
      gt: (path: string, value: string) => keep((r) => time(r, path) > Date.parse(value)),
      lt: (path: string, value: string) => keep((r) => time(r, path) < Date.parse(value)),
      or: (text: string) => {
        // A comma inside a list's own brackets parts nothing.
        const parts = text.match(/and\((?:[^()]|\([^)]*\))*\)|(?:[^,()]|\([^)]*\))+/g)!;
        const any = parts.map((part) => {
          const all = part
            .replace(/^and\((.*)\)$/, "$1")
            .match(/(?:[^,()]|\([^)]*\))+/g)!
            .map(condition);
          return (r: Row) => all.every((test) => test(r));
        });
        return keep((r) => any.some((test) => test(r)));
      },
      maybeSingle: () => ((one = true), query),
      upsert: (fresh: Row[]) => (rows.push(...fresh), query),
      insert: (fresh: Row) => {
        clash = table === "calendar_shares" && rows.some((r) => r.a === fresh.a && r.b === fresh.b);
        if (!clash) rows.push({ agreed_at: null, declined_at: null, asked_at: ago(0), ...fresh });
        return query;
      },
      update: (change: Row) => (
        (write = (hits) => hits.forEach((r) => Object.assign(r, change))),
        query
      ),
      delete: () => (
        (write = (hits) => hits.forEach((r) => rows.splice(rows.indexOf(r), 1))),
        query
      ),
      then: (done: (answer: unknown) => void) => {
        const hits = rows.filter((r) => tests.every((test) => test(r)));
        write?.(hits);
        done({
          data: one ? (hits[0] ?? null) : hits,
          count: hits.length,
          error: clash ? { code: "23505" } : null,
        });
      },
    };
    return query;
  };
  // add_friend_to_group, as the database would answer (`answers` by group); tried for real in no test here.
  const adds: string[] = [];
  const rpc = (
    _: string,
    a: { p_group_id: string; p_by: string; p_friend: string; p_yes: boolean },
  ) => {
    adds.push(`${a.p_by} puts ${a.p_friend} in ${a.p_group_id}${a.p_yes ? ", who said yes" : ""}`);
    return Promise.resolve(answers[a.p_group_id] ?? { data: "added", error: null });
  };
  return { db: { from, rpc } as unknown as Db, tables, asked, adds };
}

const friendsWith = (...others: string[]) =>
  others.flatMap((o) => [
    { profile_id: ME, friend_id: o },
    { profile_id: o, friend_id: ME },
  ]);

Deno.test("a pair is the same whoever asks", () => {
  assertEquals(pairOf(ME, IDA), pairOf(IDA, ME));
});

Deno.test("each sees the question from their own side, and a no is never told", () => {
  const open = row(ME, IDA);
  assertEquals(shareFor(open, ME, now), "asked");
  assertEquals(shareFor(open, IDA, now), "asks");
  const no = row(ME, IDA, { declined_at: ago(0) });
  assertEquals(shareFor(no, ME, now), "asked");
  assertEquals(shareFor(no, IDA, now), null);
  const yes = row(ME, IDA, { agreed_at: ago(0), asked_at: ago(400 * DAY) });
  assertEquals([shareFor(yes, ME, now), shareFor(yes, IDA, now)], ["on", "on"]);
  const old = row(ME, IDA, { asked_at: ago(ASK_STANDS_MS + 1000) });
  assertEquals([shareFor(old, ME, now), shareFor(old, IDA, now)], [null, null]);
});

Deno.test(
  "asking back is a yes, asking twice is nothing, and after 30 days it is asked anew",
  () => {
    assertEquals(onAsk(null, ME, now), "ask");
    assertEquals(onAsk(row(ME, IDA), ME, now), "nothing");
    assertEquals(onAsk(row(ME, IDA, { declined_at: ago(0) }), ME, now), "nothing");
    assertEquals(onAsk(row(IDA, ME), ME, now), "agree");
    assertEquals(onAsk(row(IDA, ME, { declined_at: ago(0) }), ME, now), "agree");
    assertEquals(onAsk(row(ME, IDA, { asked_at: ago(ASK_STANDS_MS + 1000) }), ME, now), "ask");
    assertEquals(onAsk(row(IDA, ME, { agreed_at: ago(0) }), ME, now), "nothing");
  },
);

Deno.test("asked, answered yes, then stopped", async () => {
  const { db } = memory({ friends: friendsWith(IDA) });
  await askToShare(db, ME, IDA);
  assertEquals([...(await sharesOf(db, ME))], [[IDA, "asked"]]);
  assertEquals([...(await sharesOf(db, IDA))], [[ME, "asks"]]);
  // Only whoever was asked can answer.
  await assertRejects(() => answerShare(db, ME, IDA, true), Error, "no longer open");
  await answerShare(db, IDA, ME, true);
  assertEquals([...(await sharesOf(db, ME))], [[IDA, "on"]]);
  assertEquals([...(await sharesOf(db, IDA))], [[ME, "on"]]);
  await stopSharing(db, IDA, ME);
  assertEquals((await sharesOf(db, ME)).size, 0);
  await assertRejects(() => answerShare(db, IDA, ME, true), Error, "no longer open");
});

Deno.test("a no can't be asked around, but asking back undoes it", async () => {
  const { db, tables } = memory({ friends: friendsWith(IDA) });
  await askToShare(db, ME, IDA);
  await answerShare(db, IDA, ME, false);
  await askToShare(db, ME, IDA);
  await stopSharing(db, ME, IDA);
  await askToShare(db, ME, IDA);
  assertEquals((await sharesOf(db, IDA)).size, 0);
  await askToShare(db, IDA, ME);
  assertEquals([...(await sharesOf(db, ME))], [[IDA, "on"]]);
  assertEquals(tables.calendar_shares.length, 1);
});

Deno.test(
  "a stranger is asked once they can be found, by a name; a block is never given away",
  async () => {
    const { db, tables } = memory({
      friends: friendsWith(IDA, BO),
      blocked_people: [],
      profiles: [{ id: EVA, can_be_found: false }],
    });
    await assertRejects(() => askToShare(db, ME, EVA), Error, "can't be asked");
    tables.profiles[0].can_be_found = true;
    await assertRejects(() => askToShare(db, ME, EVA, { named: false }), Error, "yourself a name");
    await askToShare(db, ME, EVA);
    assertEquals((await sharesOf(db, EVA)).get(ME), "asks");
    tables.blocked_people.push({ blocker_id: IDA, blocked_id: ME });
    await askToShare(db, ME, IDA);
    // To me it looks like any question; she never sees it.
    assertEquals((await sharesOf(db, ME)).get(IDA), "asked");
    assertEquals((await sharesOf(db, IDA)).size, 0);
    tables.blocked_people.push({ blocker_id: ME, blocked_id: BO });
    await assertRejects(() => askToShare(db, ME, BO), Error, "can't be asked");
  },
);

Deno.test("a question about a group: one yes is friends and in it (#334)", async () => {
  const { db, adds } = memory({ friends: friendsWith(IDA, BO, EVA) });
  await askToShare(db, ME, IDA, { groupId: "g" });
  assertEquals(await groupsOffered(db, IDA), new Map([[ME, "g"]]));
  assertEquals(await groupsOffered(db, ME), new Map());
  assertEquals(await answerShare(db, IDA, ME, true, "g"), { joinedId: "g" });
  assertEquals(adds, [`${ME} puts ${IDA} in g, who said yes`]);
  // An app that didn't show the group says yes to being friends only.
  await askToShare(db, ME, BO, { groupId: "g" });
  await answerShare(db, BO, ME, true);
  assertEquals(adds.pop(), `${ME} puts ${BO} in g`);
  // A no puts nobody in anything.
  await askToShare(db, ME, EVA, { groupId: "g" });
  assertEquals(await answerShare(db, EVA, ME, false, "g"), {});
  assertEquals([adds.length, (await groupsOffered(db, EVA)).size], [1, 0]);
});

Deno.test("a yes that couldn't put you in the group makes you friends, and says why", async () => {
  const { db } = memory(
    { friends: friendsWith(IDA, BO) },
    {
      full: { data: null, error: { code: "23514", message: "This group is full (20 members)." } },
      many: { data: "invited", error: null },
    },
  );
  await askToShare(db, ME, IDA, { groupId: "full" });
  assertEquals(await answerShare(db, IDA, ME, true, "full"), { missed: "full" });
  await askToShare(db, ME, BO, { groupId: "many" });
  assertEquals(await answerShare(db, BO, ME, true, "many"), { missed: "invited" });
  assertEquals([...(await sharesOf(db, ME)).values()], ["on", "on"]);
});

Deno.test("a friend is put in the group, and asking back settles both groups", async () => {
  const { db, adds, tables } = memory({
    friends: friendsWith(IDA, BO),
    calendar_shares: [
      row(ME, IDA, { agreed_at: ago(0) }),
      row(BO, ME, { group_id: "theirs" }),
      row(ME, EVA),
    ],
    profiles: [{ id: EVA, can_be_found: true }],
  });
  await askToShare(db, ME, IDA, { groupId: "g" });
  await askToShare(db, ME, BO, { groupId: "g" });
  assertEquals(adds, [
    `${ME} puts ${IDA} in g`,
    `${BO} puts ${ME} in theirs`,
    `${ME} puts ${BO} in g`,
  ]);
  // Asked before without one: the same question, about the group now.
  await askToShare(db, ME, EVA, { groupId: "g" });
  assertEquals([tables.calendar_shares[2].group_id, tables.calendar_shares.length], ["g", 3]);
});

Deno.test("removing someone ends it for both, and is a quiet no to what they ask", async () => {
  const { db, tables } = memory({
    friends: friendsWith(IDA, BO),
    calendar_shares: [row(ME, IDA, { agreed_at: ago(0) }), row(BO, ME)],
  });
  await removeFriend(db, ME, IDA);
  await removeFriend(db, ME, BO);
  assertEquals(tables.friends, []);
  assertEquals([...(await sharesOf(db, ME))], []);
  assertEquals([...(await sharesOf(db, BO))], [[ME, "asked"]]);
});

Deno.test("Venner: who asks, a stranger too, and the group a yes puts you in", async () => {
  const members = (...ids: string[]) => ids.map((profile_id) => ({ profile_id }));
  const { db } = memory({
    friends: friendsWith(IDA),
    calendar_shares: [
      row(ME, IDA, { agreed_at: ago(0) }),
      row(EVA, ME, { group_id: "g" }),
      row(BO, ME, { group_id: "left" }),
    ],
    profiles: [
      { id: IDA, display_name: "Ida", avatar_path: null },
      { id: BO, display_name: "Bo", avatar_path: null },
      { id: EVA, display_name: "Eva", avatar_path: null },
    ],
    friend_groups: [
      {
        id: "g",
        name: "Fredagsbar",
        picture_path: null,
        hidden: false,
        group_members: members(EVA, IDA),
      },
      {
        id: "left",
        name: "Bowling",
        picture_path: null,
        hidden: false,
        group_members: members(IDA),
      },
    ],
  });
  const person = { avatarUrl: null };
  assertEquals(await listFriends(db, ME, "da"), [
    { ...person, profileId: BO, name: "Bo", share: "asks" },
    {
      ...person,
      profileId: EVA,
      name: "Eva",
      share: "asks",
      group: { id: "g", name: "Fredagsbar", pictureUrl: null, memberCount: 2, friends: 1 },
    },
    { ...person, profileId: IDA, name: "Ida", share: "on" },
  ]);
});

Deno.test(
  "inviting: a friend is added, others asked to be friends, a stranger's id nothing",
  async () => {
    const { db, adds, tables } = memory({
      friends: friendsWith(IDA, BO),
      calendar_shares: [row(ME, IDA, { agreed_at: ago(0) })],
      profiles: [{ id: EVA, can_be_found: false }],
    });
    const pick = { profileIds: [IDA, BO, EVA], emails: [] };
    await sendInvites(db, "g", ME, await resolveInvitees(db, ME, pick, true, "g"));
    assertEquals(adds, [`${ME} puts ${IDA} in g`]);
    assertEquals(
      [...(await sharesOf(db, ME))],
      [
        [IDA, "on"],
        [BO, "asked"],
      ],
    );
    assertEquals(tables.calendar_shares.at(-1)?.group_id, "g");
  },
);

Deno.test("inviting is refused before anyone is added, never halfway", async () => {
  const inGroup = (n: number) =>
    Array.from({ length: n }, (_, i) => ({ group_id: "g", profile_id: id(200 + i) }));
  const world = () =>
    memory({
      friends: friendsWith(IDA, BO, EVA),
      calendar_shares: [row(ME, IDA, { agreed_at: ago(0) }), row(ME, BO, { agreed_at: ago(0) })],
      group_members: inGroup(19),
    });
  const { db, tables } = world();
  const pick = (...profileIds: string[]) =>
    resolveInvitees(db, ME, { profileIds, emails: [] }, true, "g");
  assertEquals((await pick(IDA)).friends, [IDA]);
  await assertRejects(() => pick(IDA, BO), Error, "Pick fewer");
  // Asked, not added: there is no telling who is in it by the time they answer.
  assertEquals((await pick(EVA)).others, [EVA]);
  tables.group_members.push({ group_id: "g", profile_id: id(300) });
  await assertRejects(() => pick(IDA), Error, "full");
  tables.group_members.length = 0;
  tables.blocked_people.push({ blocker_id: ME, blocked_id: EVA });
  await assertRejects(() => pick(IDA, EVA), Error, "blocked");
  // Friends added at once count towards the day too.
  tables.blocked_people.length = 0;
  tables.group_members.push(
    ...Array.from({ length: 50 }, (_, i) => ({
      group_id: `g${i}`,
      profile_id: IDA,
      added_by: ME,
      joined_at: ago(DAY / 2),
    })),
  );
  await assertRejects(() => pick(BO), Error, "too many invitations");
});

Deno.test(
  "a question taken back is gone for both, and asking again gets around no no",
  async () => {
    const { db, tables } = memory({ friends: friendsWith(IDA) });
    const seen = async () => [
      (await sharesOf(db, ME)).get(IDA) ?? null,
      (await sharesOf(db, IDA)).get(ME) ?? null,
    ];
    await askToShare(db, ME, IDA, { groupId: "g" });
    // Only whoever asked can.
    assertEquals(await withdrawAsk(db, IDA, ME), false);
    assertEquals(await withdrawAsk(db, ME, IDA), true);
    assertEquals(await seen(), [null, null]);
    assertEquals((await groupsOffered(db, IDA)).size, 0);
    assertEquals(await withdrawAsk(db, ME, IDA), false);
    await assertRejects(() => answerShare(db, IDA, ME, true), Error, "no longer open");
    // Asked again: the same row, which notifies only as it is made.
    await askToShare(db, ME, IDA);
    assertEquals([await seen(), tables.calendar_shares.length], [["asked", "asks"], 1]);
    // Her no holds through it, and nothing tells it.
    await answerShare(db, IDA, ME, false);
    await withdrawAsk(db, ME, IDA);
    await askToShare(db, ME, IDA);
    assertEquals(await seen(), ["asked", null]);
    // Taken back, it is no yes to be had by asking: hers is a question of its own.
    await withdrawAsk(db, ME, IDA);
    await askToShare(db, IDA, ME);
    assertEquals([await seen(), tables.calendar_shares.length], [["asks", "asked"], 1]);
    await answerShare(db, ME, IDA, true);
    assertEquals(await withdrawAsk(db, IDA, ME), false, "a yes isn't taken back");
  },
);

Deno.test("a day's questions have an end", async () => {
  const others = Array.from({ length: MAX_ASKS_PER_DAY + 1 }, (_, i) => id(100 + i));
  const { db } = memory({ friends: friendsWith(...others) });
  for (const other of others.slice(0, -1)) await askToShare(db, ME, other);
  await assertRejects(() => askToShare(db, ME, others.at(-1)!), Error, "Try again tomorrow");
});

Deno.test("a question that ran out is asked again, once", async () => {
  const { db, tables } = memory({
    friends: friendsWith(IDA),
    calendar_shares: [row(ME, IDA, { asked_at: ago(ASK_STANDS_MS + DAY), declined_at: ago(DAY) })],
  });
  await askToShare(db, ME, IDA);
  assertEquals(tables.calendar_shares.length, 1);
  assertEquals((await sharesOf(db, IDA)).get(ME), "asks");
});

/** A plan with Ida, Bo and Eva: Ida is in a group with me, Bo shares, Eva was only ever a friend. */
const plan = (hidden = true) => {
  const real = { hidden: false, group_members: [{ profile_id: ME }, { profile_id: IDA }] };
  const calendar = (owner: string) => ({
    id: `calendar-${owner}`,
    purpose: null,
    priority: "normal",
    included: true,
    event_priorities: [],
    calendar_connections: {
      profile_id: owner,
      provider: "google",
      status: "connected",
      last_synced_at: ago(0),
    },
  });
  const everyone = [ME, IDA, BO, EVA];
  return memory({
    friend_groups: [{ id: "g", hidden }],
    group_members: [{ profile_id: ME, friend_groups: real }],
    calendar_shares: [row(BO, ME, { agreed_at: ago(0) }), row(EVA, ME)],
    calendar_sources: everyone.map(calendar),
    calendar_busy_cache: everyone.map((p) => ({
      source_id: `calendar-${p}`,
      start_at: new Date(now + DAY).toISOString(),
      end_at: new Date(now + DAY + 3600_000).toISOString(),
    })),
  });
};

Deno.test("only friends see each other's time, whatever groups they are in (#334)", async () => {
  const everyone = [ME, IDA, BO, EVA];
  // Ida is in a group with me, Eva has only asked.
  assertEquals(await visibleTo(plan().db, ME, everyone), [ME, BO]);
  assertEquals(await visibleTo(plan().db, BO, everyone), [ME, BO]);
  assertEquals(await visibleTo(plan().db, EVA, everyone), [EVA]);
});

Deno.test("everyone in a group counts; in a plan with friends only friends do", async () => {
  const everyone = [ME, IDA, BO, EVA];
  assertEquals(await countedFor(plan(false).db, EVA, "g", everyone), everyone);
  assertEquals(await countedFor(plan().db, ME, "g", everyone), [ME, BO]);
  // A group that is gone, and people picked in the shared calendar with no group at all.
  assertEquals(await countedFor(plan().db, ME, "gone", everyone), [ME, BO]);
  assertEquals(await countedFor(plan(false).db, ME, null, everyone), [ME, BO]);
});

Deno.test("in a group the others' time is sent without saying whose (#334)", async () => {
  const everyone = [ME, IDA, BO, EVA];
  const range = [new Date(now), new Date(now + 7 * DAY)] as const;
  const { db, tables } = plan(false);
  // Eva's is the earlier, and her calendar is days old.
  const at = new Date(now + DAY / 2).toISOString();
  tables.calendar_busy_cache[3].start_at = at;
  const evas = tables.calendar_sources[3].calendar_connections as Row;
  evas.last_synced_at = ago(5 * DAY);
  const answer = await groupBusy(db, "g", everyone, ...range, { by: ME, seenBy: ME });
  assertEquals([answer.busy[IDA], answer.busy[EVA]], [[], []]);
  assertEquals(answer.connected, { [ME]: true, [IDA]: false, [BO]: true, [EVA]: false });
  assertEquals(answer.notShared, [IDA, EVA]);
  assertEquals(
    answer.others!.map((blocks) => blocks.length),
    [1, 1],
  );
  assertEquals(answer.others![0][0].start, at);
  assertEquals(answer.outdated, {});
  // Not one of their ids goes with the times, and turned round it is the same answer.
  const said = JSON.stringify(answer.others);
  assertEquals(
    [IDA, EVA].some((p) => said.includes(p)),
    false,
  );
  const turned = await groupBusy(db, "g", [...everyone].reverse(), ...range, { seenBy: ME });
  assertEquals(turned.others, answer.others);
  // Someone with no calendar is not among them, or it would look as if they were free.
  tables.calendar_sources.pop();
  const fewer = await groupBusy(db, "g", everyone, ...range, { seenBy: ME });
  assertEquals(fewer.others!.length, 1);
  // What we work out ourselves has everyone by id.
  const own = await groupBusy(db, "g", everyone, ...range, { seenBy: ME, inside: true });
  assertEquals([own.busy[IDA].length, own.notShared, own.others], [1, undefined, undefined]);
});

Deno.test(
  "looking for a clash, the event's own copy and a silent all-day event don't count (#343)",
  async () => {
    const { db, tables } = plan(false);
    const range = [new Date(now), new Date(now + 7 * DAY)] as const;
    const copy = tables.calendar_busy_cache[0] as { start_at: string; end_at: string };
    const at = (start_at: string, end_at: string, guess: string | null = null) => ({
      source_id: `calendar-${ME}`,
      start_at,
      end_at,
      guess,
    });
    // The first Danish midnight in the range, whatever the time of year.
    const midnight = [...Array(48).keys()]
      .map((h) => Math.ceil(now / 3600_000) * 3600_000 + (24 + h) * 3600_000)
      .find((ms) => isOneWholeDay(new Date(ms).toISOString(), new Date(ms + DAY).toISOString()))!;
    const day = [midnight, midnight + DAY].map((ms) => new Date(ms).toISOString());
    tables.calendar_busy_cache.push(at(day[0], day[1]));
    const event = { event: "e", start: Date.parse(copy.start_at), end: Date.parse(copy.end_at) };
    const looked = await groupBusy(db, "g", [ME], ...range, { maybe: true, without: event });
    assertEquals(
      looked.busy[ME].map((b) => b.priority),
      ["maybe"],
    );
    // Otherwise both are simply taken.
    const usual = await groupBusy(db, "g", [ME], ...range, { maybe: true });
    assertEquals(
      usual.busy[ME].map((b) => b.priority),
      [undefined, undefined],
    );
  },
);

Deno.test("in a plan with friends the time of anyone else is never read", async () => {
  const { db, asked } = plan();
  const everyone = [ME, IDA, BO, EVA];
  const range = [new Date(now), new Date(now + 7 * DAY)] as const;
  for (const inside of [false, true]) {
    const answer = await groupBusy(db, "g", everyone, ...range, { by: ME, seenBy: ME, inside });
    assertEquals(
      everyone.map((p) => answer.busy[p].length),
      [1, 0, 1, 0],
    );
    assertEquals([answer.notShared, answer.others], [[IDA, EVA], undefined]);
  }
  assertEquals([asked.has(BO), asked.has(IDA), asked.has(EVA)], [true, false, false]);
});

Deno.test("who can't make a week is named to their friends only (#334)", () => {
  const names = (cant: string[]) =>
    cantNames(
      cant,
      (id) => id === BO,
      (id) => (id === BO ? "Bo" : "Ida"),
      "da",
    );
  assertEquals(names([BO]), ["Bo"]);
  assertEquals(names([IDA, BO, EVA]), ["Bo", "Nogen"]);
  assertEquals(names([IDA]), ["Nogen"]);
  assertEquals(names([]), []);
});

Deno.test(
  "friends picked one by one are read without a group, and only those you see",
  async () => {
    const { db, asked } = plan(false);
    const range = [new Date(now), new Date(now + 7 * DAY)] as const;
    const answer = await groupBusy(db, null, [ME, BO, EVA], ...range, { by: ME, seenBy: ME });
    assertEquals([answer.busy[BO].length, answer.busy[EVA].length], [1, 0]);
    assertEquals([answer.notShared, asked.has(EVA)], [[EVA], false]);
    assertEquals(answer.others, undefined);
  },
);

/** A friend link of mine, as it is made, and what each who opens it does. */
async function linkOf(db: Db, tables: Record<string, Row[]>, shares: boolean) {
  Deno.env.set("CALDAV_ENCRYPTION_KEY", btoa("k".repeat(32)));
  const { url } = await makeFriendLink(db, ME, "https://example.com", shares);
  // What the database fills in by itself.
  Object.assign(tables.friend_links.at(-1)!, { id: "link", share_used: false });
  return url.split("/").at(-1)!;
}

Deno.test("a friend link shares with the first to say so; anyone after them asks", async () => {
  const { db, tables } = memory({ profiles: [], blocked_people: [], calendar_shares: [] });
  const token = await linkOf(db, tables, true);
  assertEquals((await previewFriendLink(db, token)).shares, true);

  // Only friends: nothing is shared, and the link isn't used up.
  await addFriendByLink(db, EVA, token, false);
  assertEquals((await sharesOf(db, ME)).size, 0);
  // Twice by the same person is once.
  await addFriendByLink(db, IDA, token, true);
  await addFriendByLink(db, IDA, token, true);
  await addFriendByLink(db, BO, token, true);
  assertEquals(
    [...(await sharesOf(db, ME))],
    [
      [IDA, "on"],
      [BO, "asks"],
    ],
  );
  // Whoever made the link is the one who is told of the yes.
  assertEquals(tables.calendar_shares[0].asked_by, ME);
});

Deno.test("a link used by someone who shares already is still the next one's", async () => {
  const { db, tables } = memory({
    blocked_people: [],
    calendar_shares: [row(IDA, ME, { agreed_at: ago(0) })],
  });
  const token = await linkOf(db, tables, true);
  await addFriendByLink(db, IDA, token, true);
  await addFriendByLink(db, BO, token, true);
  assertEquals((await sharesOf(db, ME)).get(BO), "on");
});

Deno.test("a link answers a question between you, also one with a no", async () => {
  const { db, tables } = memory({
    blocked_people: [],
    calendar_shares: [row(IDA, ME, { declined_at: ago(DAY) })],
  });
  await addFriendByLink(db, IDA, await linkOf(db, tables, true), true);
  assertEquals((await sharesOf(db, ME)).get(IDA), "on");
  assertEquals([tables.calendar_shares.length, tables.calendar_shares[0].asked_by], [1, ME]);
});

Deno.test("a link that didn't say what a yes means asks whoever made it", async () => {
  const { db, tables } = memory({ profiles: [], blocked_people: [], calendar_shares: [] });
  const token = await linkOf(db, tables, false);
  // An older app, whose page didn't say so either: you only know each other.
  await addFriendByLink(db, BO, token, false);
  assertEquals((await sharesOf(db, ME)).size, 0);
  assertEquals(tables.friends.length, 2);
  await addFriendByLink(db, IDA, token, true);
  assertEquals([...(await sharesOf(db, ME))], [[IDA, "asks"]]);
});

Deno.test("only friends are put in a plan, not someone you just know (#334)", async () => {
  const everyone = [ME, IDA].map((profile_id) => ({ profile_id }));
  const { db } = memory({
    blocked_people: [],
    friends: [{ profile_id: ME, friend_id: BO }],
    calendar_shares: [row(IDA, ME, { agreed_at: ago(0) }), row(ME, EVA)],
    group_members: [
      { profile_id: ME, friend_groups: { id: "plan", hidden: true, group_members: everyone } },
    ],
  });
  assertEquals(await groupForFriends(db, ME, "Mia", [IDA], "da"), "plan");
  for (const picked of [[BO], [EVA], [IDA, BO]]) {
    await assertRejects(
      () => groupForFriends(db, ME, "Mia", picked, "da"),
      Error,
      "You can only plan with your friends.",
    );
  }
});

Deno.test(
  "a guess opens what an all-day event leaves, and never for a yes on their behalf (#310)",
  async () => {
    const start = "2026-12-06T23:00:00.000Z"; // Monday the 7th, five days
    const end = "2026-12-11T23:00:00.000Z";
    const busy = async (guess: string | null, more: Row = {}, ask: Row = {}) => {
      const { db } = memory({
        calendar_sources: [
          {
            id: "c",
            purpose: null,
            priority: "normal",
            event_priorities: [],
            included: true,
            calendar_connections: {
              profile_id: IDA,
              provider: "device",
              status: "connected",
              last_synced_at: ago(0),
            },
            ...more,
          },
        ],
        calendar_busy_cache: [{ source_id: "c", start_at: start, end_at: end, guess }],
      });
      const range = [new Date("2026-12-01T00:00Z"), new Date("2026-12-31T00:00Z")] as const;
      return await groupBusy(db, null, [IDA], ...range, ask);
    };
    const all = [{ start, end }];
    assertEquals((await busy(null)).busy[IDA], all);
    assertEquals((await busy("normal")).busy[IDA], all);
    assertEquals((await busy("free")).busy[IDA], []);
    const days = (await busy("day")).busy[IDA];
    assertEquals(days.length, 5);
    assertEquals(days[0], {
      start: "2026-12-07T07:00:00.000Z",
      end: "2026-12-07T16:00:00.000Z",
      category: "work",
    });
    // Unsure is taken, unless whoever asked knows what that is.
    assertEquals((await busy("maybe")).busy[IDA], all);
    assertEquals((await busy("maybe", {}, { maybe: true })).busy[IDA], [
      { priority: "maybe", ...all[0] },
    ]);
    // What they have said themselves wins.
    const said = { event_priorities: [{ start_at: start, end_at: end, priority: "normal" }] };
    assertEquals((await busy("free", said)).busy[IDA], all);
    assertEquals((await busy("free", { priority: "never" })).busy[IDA], [
      { priority: "never", ...all[0] },
    ]);
    for (const guess of ["free", "day", "maybe"]) {
      assertEquals((await busy(guess, {}, { ownOf: IDA })).ownTaken, all);
    }
  },
);
