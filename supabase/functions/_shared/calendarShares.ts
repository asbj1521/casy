/**
 * Friends (#306, #334): one yes, both ways, one by asking and one by answering.
 * Friends see when each other are busy, never with what. Being in a group
 * together shows nobody's time: it only counts, without a name, when a date is
 * looked for (`countedFor`).
 *
 * A question can carry a group: the yes makes them friends and puts whoever was asked
 * in it. A friend is added to a group without a question (`addToGroup`; the rules are
 * the database's `add_friend_to_group`, the friend_requests migration).
 *
 * Whoever asked can take the question back (`withdrawAsk`): it is gone for both. The row
 * stays, unseen, so asking again doesn't notify again and never gets around a no.
 *
 * A no is never told: whoever asked keeps seeing that they have, and can ask
 * again after 30 days. Nor is a stop: they are simply not sharing any more.
 * Blocking wins over all of it, quietly.
 */
import { HttpError } from "./http.ts";
import { shareAGroup } from "./safety.ts";
import type { Db } from "./supabaseAdmin.ts";

/** How long a question stands, answered no or not at all; the cleanup job deletes it then. */
export const ASK_STANDS_MS = 30 * 24 * 3600_000;
/** Enough for asking everyone you know in an evening, not for flooding. */
export const MAX_ASKS_PER_DAY = 20;

/** A pair's row in calendar_shares: `a` is the smaller id. */
export interface ShareRow {
  a: string;
  b: string;
  asked_by: string;
  asked_at: string;
  agreed_at: string | null;
  declined_at: string | null;
  /** Taken back by whoever asked: neither sees it. */
  withdrawn_at?: string | null;
  /** The group whoever asked wants the other in. */
  group_id?: string | null;
}

/** As one of the two sees it: sharing, you have asked, they are asking you, or nothing. */
export type Share = "on" | "asked" | "asks";

const COLUMNS = "a, b, asked_by, asked_at, agreed_at, declined_at, withdrawn_at, group_id";

export const pairOf = (one: string, other: string) =>
  one < other ? { a: one, b: other } : { a: other, b: one };

const stands = (row: ShareRow, now: number) => Date.parse(row.asked_at) > now - ASK_STANDS_MS;

export function shareFor(row: ShareRow | null, me: string, now: number): Share | null {
  if (!row) return null;
  if (row.agreed_at) return "on";
  if (!stands(row, now) || row.withdrawn_at) return null;
  // Their no isn't told: it looks as though they haven't answered.
  if (row.asked_by === me) return "asked";
  return row.declined_at ? null : "asks";
}

/**
 * What asking does. Someone whose own question still stands has said yes
 * already, so asking them back settles it, also after a no to it. One they took back is
 * no yes any more; one of your own, taken back, is put to them again.
 */
export function onAsk(
  row: ShareRow | null,
  me: string,
  now: number,
): "nothing" | "agree" | "ask" | "again" {
  if (row?.agreed_at) return "nothing";
  if (!row || !stands(row, now)) return "ask";
  if (row.withdrawn_at) return row.asked_by === me ? "again" : "ask";
  return row.asked_by === me ? "nothing" : "agree";
}

async function shareRow(db: Db, me: string, other: string): Promise<ShareRow | null> {
  const { data, error } = await db
    .from("calendar_shares")
    .select(COLUMNS)
    .match(pairOf(me, other))
    .maybeSingle();
  if (error) throw error;
  return data as ShareRow | null;
}

/** Every pair `me` is in, also those they aren't shown: only for `sharesOf` and their own copy (myData). */
export async function shareRowsOf(db: Db, me: string): Promise<ShareRow[]> {
  const { data, error } = await db
    .from("calendar_shares")
    .select(COLUMNS)
    .or(`a.eq.${me},b.eq.${me}`);
  if (error) throw error;
  return data as ShareRow[];
}

/** Everyone you share with, have asked or are asked by, by their id. */
export async function sharesOf(db: Db, me: string, now = Date.now()): Promise<Map<string, Share>> {
  const out = new Map<string, Share>();
  for (const row of await shareRowsOf(db, me)) {
    const share = shareFor(row, me, now);
    if (share) out.set(row.a === me ? row.b : row.a, share);
  }
  return out;
}

const agree = async (db: Db, me: string, other: string) => {
  const { data, error } = await db
    .from("calendar_shares")
    .update({ agreed_at: new Date().toISOString(), declined_at: null })
    .match(pairOf(me, other))
    // Only the other's question can be said yes to.
    .eq("asked_by", other)
    .is("withdrawn_at", null)
    .is("agreed_at", null)
    .select("a");
  if (error) throw error;
  return data.length > 0;
};

/** What became of adding someone: in the group already, put in it, asked, or nothing. */
export type Added = "member" | "added" | "invited" | "no";

/**
 * Puts a friend in a group, or asks them, if they have left it, said no to it or don't
 * know yet that friends can. `yes`: they have just said yes to that group themself.
 */
export async function addToGroup(
  db: Db,
  groupId: string,
  by: string,
  friend: string,
  yes = false,
): Promise<Added> {
  const { data, error } = await db.rpc("add_friend_to_group", {
    p_group_id: groupId,
    p_by: by,
    p_friend: friend,
    p_yes: yes,
  });
  // The group is full, said as it is.
  if (error?.code === "23514") throw new HttpError(400, error.message);
  if (error) throw error;
  return data as Added;
}

/**
 * What a yes did about the group the question was about: you are in it (`joinedId`), or why
 * you aren't: it is full, or it waits as an invitation (you are in as many as one can be).
 */
export interface Joined {
  joinedId?: string;
  missed?: "full" | "invited";
}

/** The group a question was about, once there is a yes to it. A full one stops no friendship. */
async function joinAsked(db: Db, me: string, row: ShareRow | null, yes: boolean): Promise<Joined> {
  if (!row?.group_id || row.asked_by === me) return {};
  try {
    const added = await addToGroup(db, row.group_id, row.asked_by, me, yes);
    if (added === "invited") return { missed: "invited" };
    return added === "no" ? {} : { joinedId: row.group_id };
  } catch (err) {
    if (!(err instanceof HttpError)) throw err;
    return { missed: "full" };
  }
}

/** How many more `me` may ask today. */
export async function asksLeft(db: Db, me: string): Promise<number> {
  const { count, error } = await db
    .from("calendar_shares")
    .select("a", { count: "exact", head: true })
    .eq("asked_by", me)
    .gt("asked_at", new Date(Date.now() - 24 * 3600_000).toISOString());
  if (error) throw error;
  return Math.max(0, MAX_ASKS_PER_DAY - (count ?? 0));
}

export const tooManyAsks = () =>
  new HttpError(429, "You have asked a lot of friends today. Try again tomorrow.");

/**
 * Whether `me` can ask them: they know each other, or anyone can find them by name.
 * A stranger is asked by a name, never by the part of an email address that stands in
 * for one (`named`, false for someone who has none).
 */
async function mayAsk(db: Db, me: string, other: string, named: boolean): Promise<void> {
  const [friend, profile] = await Promise.all([
    db.from("friends").select("friend_id").eq("profile_id", me).eq("friend_id", other),
    db.from("profiles").select("findable_since").eq("id", other).maybeSingle(),
  ]);
  if (friend.error) throw friend.error;
  if (profile.error) throw profile.error;
  if (friend.data.length > 0 || (await shareAGroup(db, me, other))) return;
  if (!profile.data?.findable_since) throw new HttpError(400, "That person can't be asked.");
  if (!named) throw new HttpError(400, "Give yourself a name.");
}

/**
 * Asks someone to be friends, or says yes when they have asked already. With `groupId`
 * (one `me` is in, which the caller checks) a yes puts them in it too; to a friend it is
 * only that.
 */
export async function askToShare(
  db: Db,
  me: string,
  other: string,
  { groupId = null, named = true }: { groupId?: string | null; named?: boolean } = {},
): Promise<void> {
  const [, blocks] = await Promise.all([
    mayAsk(db, me, other, named),
    db
      .from("blocked_people")
      .select("blocker_id")
      .or(
        `and(blocker_id.eq.${me},blocked_id.eq.${other}),and(blocked_id.eq.${me},blocker_id.eq.${other})`,
      ),
  ]);
  if (blocks.error) throw blocks.error;
  if (blocks.data.some((b) => b.blocker_id === me)) {
    throw new HttpError(400, "That person can't be asked.");
  }
  // Blocked by them: kept as a question they never see, so nothing gives it away.
  const unseen = blocks.data.length > 0;

  // Twice: when both ask at the same moment, the second finds the first's question.
  for (let tries = 0; tries < 2; tries++) {
    const row = await shareRow(db, me, other);
    const what = onAsk(row, me, Date.now());
    if (what === "nothing") {
      if (!groupId) return;
      if (row?.agreed_at) {
        await addToGroup(db, groupId, me, other);
        return;
      }
      // Asked already: the question is about the group now, and they aren't told again.
      const { error } = await db
        .from("calendar_shares")
        .update({ group_id: groupId })
        .match(pairOf(me, other))
        .is("agreed_at", null);
      if (error) throw error;
      return;
    }
    if (what === "agree") {
      if (!(await agree(db, me, other))) continue;
      // Friends now, who add each other: to their group, if they had one, and to this one.
      await joinAsked(db, me, row, false);
      if (groupId) await addToGroup(db, groupId, me, other);
      return;
    }
    if ((await asksLeft(db, me)) === 0) throw tooManyAsks();
    if (what === "again") {
      // The same row, so a no they gave to it still holds, and they aren't notified twice.
      const { data, error } = await db
        .from("calendar_shares")
        .update({
          withdrawn_at: null,
          asked_at: new Date().toISOString(),
          group_id: groupId,
          ...(unseen ? { declined_at: new Date().toISOString() } : {}),
        })
        .match(pairOf(me, other))
        .eq("asked_by", me)
        .is("agreed_at", null)
        .select("a");
      if (error) throw error;
      if (data.length > 0) return;
      continue;
    }
    if (row) {
      // One that has run out, which the nightly cleanup hasn't taken yet.
      const { error } = await db
        .from("calendar_shares")
        .delete()
        .match(pairOf(me, other))
        .eq("asked_at", row.asked_at)
        .is("agreed_at", null);
      if (error) throw error;
    }
    const { error } = await db.from("calendar_shares").insert({
      ...pairOf(me, other),
      asked_by: me,
      group_id: groupId,
      ...(unseen ? { declined_at: new Date().toISOString() } : {}),
    });
    if (!error) return;
    if (error.code !== "23505") throw error;
  }
}

/**
 * Your answer to someone who asked. A yes also puts you in the group the question was
 * about, and answers what came of that. `sawGroup`: your app showed which; an older one
 * doesn't, and then you are added as by any friend.
 */
export async function answerShare(
  db: Db,
  me: string,
  other: string,
  yes: boolean,
  sawGroup: string | null = null,
): Promise<Joined> {
  const row = await shareRow(db, me, other);
  if (shareFor(row, me, Date.now()) !== "asks") {
    throw new HttpError(404, "That question is no longer open.");
  }
  if (yes) {
    if (!(await agree(db, me, other))) throw new HttpError(404, "That question is no longer open.");
    return await joinAsked(db, me, row, !!row?.group_id && row.group_id === sawGroup);
  }
  const { error } = await db
    .from("calendar_shares")
    .update({ declined_at: new Date().toISOString() })
    .match(pairOf(me, other))
    .eq("asked_by", other)
    .is("agreed_at", null);
  if (error) throw error;
  return {};
}

/** The groups those asking you want you in, by who asks: what a yes also says yes to. */
export async function groupsOffered(db: Db, me: string): Promise<Map<string, string>> {
  const { data, error } = await db
    .from("calendar_shares")
    .select(COLUMNS)
    .or(`a.eq.${me},b.eq.${me}`)
    .not("group_id", "is", null);
  if (error) throw error;
  return new Map(
    (data as ShareRow[])
      .filter((row) => shareFor(row, me, Date.now()) === "asks")
      .map((row) => [row.asked_by, row.group_id!]),
  );
}

/**
 * The yes in a friend link: whoever made it said so by sending it, and `me` by the
 * tap. Kept as asked by them, so they are the one told of it.
 */
export async function shareByLink(db: Db, me: string, madeBy: string): Promise<void> {
  const now = new Date().toISOString();
  const asked = await shareRow(db, me, madeBy);
  const { data, error } = await db
    .from("calendar_shares")
    .update({ asked_by: madeBy, agreed_at: now, declined_at: null })
    .match(pairOf(me, madeBy))
    .is("agreed_at", null)
    .select("a");
  if (error) throw error;
  // A question between you, whichever of you asked, is answered by it, its group too.
  if (data.length > 0) {
    await joinAsked(db, me, asked, false);
    await joinAsked(db, madeBy, asked, false);
    return;
  }
  const { error: insertErr } = await db
    .from("calendar_shares")
    .insert({ ...pairOf(me, madeBy), asked_by: madeBy, agreed_at: now });
  // Already sharing.
  if (insertErr && insertErr.code !== "23505") throw insertErr;
}

/** Takes your own open question back, its group too. False when there was none, or a yes by now. */
export async function withdrawAsk(db: Db, me: string, other: string): Promise<boolean> {
  const { data, error } = await db
    .from("calendar_shares")
    .update({ withdrawn_at: new Date().toISOString(), group_id: null })
    .match(pairOf(me, other))
    .eq("asked_by", me)
    .is("agreed_at", null)
    .is("withdrawn_at", null)
    .select("a");
  if (error) throw error;
  return data.length > 0;
}

/** Stops sharing, for both. A question that is only asked stays as it is. */
export async function stopSharing(db: Db, me: string, other: string): Promise<void> {
  const { error } = await db
    .from("calendar_shares")
    .delete()
    .match(pairOf(me, other))
    .not("agreed_at", "is", null);
  if (error) throw error;
}

/** Those of `memberIds` whose time `me` may see: their own, and their friends' (#334), in every group alike. */
export async function visibleTo(db: Db, me: string, memberIds: string[]): Promise<string[]> {
  const shares = await sharesOf(db, me);
  return memberIds.filter((id) => id === me || shares.get(id) === "on");
}

/**
 * Those whose time counts when `me` looks for a date: everyone in a group, friends or
 * not, as whoever isn't is counted without a name. In a plan with friends (#285's
 * hidden groups, which nobody was asked about), and for people picked one by one with
 * no group, a time without a name would still be a known person's, so only friends'.
 */
export async function countedFor(
  db: Db,
  me: string,
  groupId: string | null,
  memberIds: string[],
): Promise<string[]> {
  if (groupId !== null) {
    const { data: group, error } = await db
      .from("friend_groups")
      .select("hidden")
      .eq("id", groupId)
      .maybeSingle();
    if (error) throw error;
    if (group?.hidden === false) return memberIds;
  }
  return await visibleTo(db, me, memberIds);
}
