/**
 * Sharing calendars with a friend (#306): one yes, both ways, for people who
 * share no group. Members of a group see when each other are busy, as they are
 * told when they join; a friend is seen only once both have said yes, one by
 * asking and one by answering.
 *
 * A no is never told: whoever asked keeps seeing that they have, and can ask
 * again after 30 days. Nor is a stop: they are simply not sharing any more.
 * Blocking wins over all of it, quietly.
 */
import { HttpError } from "./http.ts";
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
}

/** As one of the two sees it: sharing, you have asked, they are asking you, or nothing. */
export type Share = "on" | "asked" | "asks";

const COLUMNS = "a, b, asked_by, asked_at, agreed_at, declined_at";

export const pairOf = (one: string, other: string) =>
  one < other ? { a: one, b: other } : { a: other, b: one };

const stands = (row: ShareRow, now: number) => Date.parse(row.asked_at) > now - ASK_STANDS_MS;

export function shareFor(row: ShareRow | null, me: string, now: number): Share | null {
  if (!row) return null;
  if (row.agreed_at) return "on";
  if (!stands(row, now)) return null;
  // Their no isn't told: it looks as though they haven't answered.
  if (row.asked_by === me) return "asked";
  return row.declined_at ? null : "asks";
}

/**
 * What asking does. Someone whose own question still stands has said yes
 * already, so asking them back settles it, also after a no to it.
 */
export function onAsk(row: ShareRow | null, me: string, now: number): "nothing" | "agree" | "ask" {
  if (row?.agreed_at) return "nothing";
  if (!row || !stands(row, now)) return "ask";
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

/** Everyone you share with, have asked or are asked by, by their id. */
export async function sharesOf(db: Db, me: string, now = Date.now()): Promise<Map<string, Share>> {
  const { data, error } = await db
    .from("calendar_shares")
    .select(COLUMNS)
    .or(`a.eq.${me},b.eq.${me}`);
  if (error) throw error;
  const out = new Map<string, Share>();
  for (const row of data as ShareRow[]) {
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
    .is("agreed_at", null)
    .select("a");
  if (error) throw error;
  return data.length > 0;
};

/** Asks a friend to share calendars, or says yes when they have asked already. */
export async function askToShare(db: Db, me: string, other: string): Promise<void> {
  const [friend, blocks] = await Promise.all([
    db.from("friends").select("friend_id").eq("profile_id", me).eq("friend_id", other),
    db
      .from("blocked_people")
      .select("blocker_id")
      .or(
        `and(blocker_id.eq.${me},blocked_id.eq.${other}),and(blocked_id.eq.${me},blocker_id.eq.${other})`,
      ),
  ]);
  if (friend.error) throw friend.error;
  if (blocks.error) throw blocks.error;
  if (friend.data.length === 0 || blocks.data.some((b) => b.blocker_id === me)) {
    throw new HttpError(400, "You can only share calendars with your friends.");
  }
  // Blocked by them: kept as a question they never see, so nothing gives it away.
  const unseen = blocks.data.length > 0;

  // Twice: when both ask at the same moment, the second finds the first's question.
  for (let tries = 0; tries < 2; tries++) {
    const row = await shareRow(db, me, other);
    const what = onAsk(row, me, Date.now());
    if (what === "nothing") return;
    if (what === "agree") {
      if (await agree(db, me, other)) return;
      continue;
    }
    const { count, error: countErr } = await db
      .from("calendar_shares")
      .select("a", { count: "exact", head: true })
      .eq("asked_by", me)
      .gt("asked_at", new Date(Date.now() - 24 * 3600_000).toISOString());
    if (countErr) throw countErr;
    if ((count ?? 0) >= MAX_ASKS_PER_DAY) {
      throw new HttpError(429, "You have asked a lot of friends today. Try again tomorrow.");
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
      ...(unseen ? { declined_at: new Date().toISOString() } : {}),
    });
    if (!error) return;
    if (error.code !== "23505") throw error;
  }
}

/** Your answer to a friend who asked. */
export async function answerShare(db: Db, me: string, other: string, yes: boolean): Promise<void> {
  if (shareFor(await shareRow(db, me, other), me, Date.now()) !== "asks") {
    throw new HttpError(404, "That question is no longer open.");
  }
  if (yes) {
    if (!(await agree(db, me, other))) throw new HttpError(404, "That question is no longer open.");
    return;
  }
  const { error } = await db
    .from("calendar_shares")
    .update({ declined_at: new Date().toISOString() })
    .match(pairOf(me, other))
    .eq("asked_by", other)
    .is("agreed_at", null);
  if (error) throw error;
}

/**
 * The yes in a friend link: whoever made it said so by sending it, and `me` by the
 * tap. Kept as asked by them, so they are the one told of it.
 */
export async function shareByLink(db: Db, me: string, madeBy: string): Promise<void> {
  const now = new Date().toISOString();
  const { data, error } = await db
    .from("calendar_shares")
    .update({ asked_by: madeBy, agreed_at: now, declined_at: null })
    .match(pairOf(me, madeBy))
    .is("agreed_at", null)
    .select("a");
  if (error) throw error;
  // A question between you, whichever of you asked, is answered by it.
  if (data.length > 0) return;
  const { error: insertErr } = await db
    .from("calendar_shares")
    .insert({ ...pairOf(me, madeBy), asked_by: madeBy, agreed_at: now });
  // Already sharing.
  if (insertErr && insertErr.code !== "23505") throw insertErr;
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

/**
 * Those of a group's members whose time `me` may see: all of a group people
 * chose to be in, but in a plan with friends (#285's hidden groups, which
 * nobody was asked about) only those `me` shares a real group or calendars with.
 * Without a group, for friends picked in the shared calendar, it is the same.
 */
export async function visibleTo(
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

  const [near, shares] = await Promise.all([
    db
      .from("group_members")
      .select("friend_groups!inner(hidden, group_members(profile_id))")
      .eq("profile_id", me)
      .eq("friend_groups.hidden", false),
    sharesOf(db, me),
  ]);
  if (near.error) throw near.error;
  type Row = { friend_groups: { group_members: { profile_id: string }[] } };
  const seen = new Set([
    me,
    ...(near.data as unknown as Row[]).flatMap((r) =>
      r.friend_groups.group_members.map((m) => m.profile_id),
    ),
    ...[...shares].filter(([, share]) => share === "on").map(([id]) => id),
  ]);
  return memberIds.filter((id) => seen.has(id));
}
