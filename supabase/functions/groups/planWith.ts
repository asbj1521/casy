/**
 * Planning with friends, not only groups (#285). Picking friends in Planlæg
 * plans for exactly those people and you: underneath, a hidden group of the
 * same people (`friend_groups.hidden`), so votes, the live pulse, push and
 * calendar writes work as for any group. The same people again reuse it.
 *
 * Only friends (the `friends` table: people you have shared a group with or
 * added by link) can be picked, and a block either way refuses. They join
 * without an invitation (decided 3 Dec 2026): they already chose to be your
 * friends, and the vote they get can be answered no or left. That says nothing
 * of their calendar: `busy` tells only of those who share with whoever plans
 * (#306, _shared/calendarShares.ts).
 */
import { MAX_GROUP_NAME_LENGTH } from "../_shared/groups.ts";
import { HttpError } from "../_shared/http.ts";
import type { Lang } from "../_shared/i18n.ts";
import { type Db } from "../_shared/supabaseAdmin.ts";

/** People picked at once, at most: with you, a group's own limit of 20. */
export const MAX_PICKED_FRIENDS = 19;

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** The ids sent, once each and never the caller's own, or null when they aren't a pick. */
export function readPicked(raw: unknown, profileId: string): string[] | null {
  if (!Array.isArray(raw)) return null;
  const ids = [...new Set(raw)];
  if (ids.length === 0 || ids.length > MAX_PICKED_FRIENDS) return null;
  if (!ids.every((id) => typeof id === "string" && UUID.test(id) && id !== profileId)) return null;
  return ids as string[];
}

/** "Maja og Tilde", "Maja, Tilde og Jonas": the names as a sentence, cut to fit. */
export function namesTogether(names: string[], lang: Lang): string {
  const and = lang === "da" ? " og " : " and ";
  const text =
    names.length <= 1
      ? (names[0] ?? "")
      : `${names.slice(0, -1).join(", ")}${and}${names[names.length - 1]}`;
  return text.length <= MAX_GROUP_NAME_LENGTH
    ? text
    : `${text.slice(0, MAX_GROUP_NAME_LENGTH - 1).trimEnd()}…`;
}

/** Whether two member lists are the same people. */
export function samePeople(a: string[], b: string[]): boolean {
  if (a.length !== b.length) return false;
  const set = new Set(a);
  return b.every((id) => set.has(id));
}

/**
 * The hidden group of exactly you and `picked`: the one you share already, or
 * a new one named after everyone in it. Returns its id.
 */
export async function groupForFriends(
  db: Db,
  profileId: string,
  callerName: string,
  picked: string[],
  lang: Lang,
): Promise<string> {
  const [friendsRes, blocksRes] = await Promise.all([
    db.from("friends").select("friend_id").eq("profile_id", profileId).in("friend_id", picked),
    db
      .from("blocked_people")
      .select("blocker_id")
      .or(
        `and(blocker_id.eq.${profileId},blocked_id.in.(${picked.join(",")})),and(blocked_id.eq.${profileId},blocker_id.in.(${picked.join(",")}))`,
      ),
  ]);
  if (friendsRes.error) throw friendsRes.error;
  if (blocksRes.error) throw blocksRes.error;
  // Never says which one: a block is never told.
  if (friendsRes.data.length !== picked.length || blocksRes.data.length > 0) {
    throw new HttpError(400, "You can only plan with your friends.");
  }

  const everyone = [profileId, ...picked];
  type Row = {
    friend_groups: { id: string; hidden: boolean; group_members: { profile_id: string }[] } | null;
  };
  const { data: mine, error: mineErr } = await db
    .from("group_members")
    .select("friend_groups!inner(id, hidden, group_members(profile_id))")
    .eq("profile_id", profileId)
    .eq("friend_groups.hidden", true);
  if (mineErr) throw mineErr;
  const existing = (mine as unknown as Row[])
    .map((r) => r.friend_groups)
    .find(
      (g) =>
        g &&
        samePeople(
          g.group_members.map((m) => m.profile_id),
          everyone,
        ),
    );
  if (existing) return existing.id;

  const { data: profiles, error: namesErr } = await db
    .from("profiles")
    .select("id, display_name")
    .in("id", picked);
  if (namesErr) throw namesErr;
  const nameOf = new Map(profiles.map((p) => [p.id as string, (p.display_name as string) ?? ""]));
  const name = namesTogether(
    [callerName, ...picked.map((id) => nameOf.get(id) || "?")].map((n) => n.trim() || "?"),
    lang,
  );

  const { data: group, error: groupErr } = await db
    .from("friend_groups")
    .insert({ name, hidden: true, created_by: profileId })
    .select("id")
    .single();
  if (groupErr) throw groupErr;
  const { error: membersErr } = await db
    .from("group_members")
    .insert(everyone.map((id) => ({ group_id: group.id, profile_id: id })));
  if (membersErr) {
    // A limit refused someone: no half-made group left behind.
    await db.from("friend_groups").delete().eq("id", group.id);
    throw new HttpError(400, membersErr.message);
  }
  return group.id;
}

/** Refuses what only a visible group has: invites, links, a new name or description. */
export async function refuseHidden(db: Db, groupId: string): Promise<void> {
  const { data, error } = await db
    .from("friend_groups")
    .select("hidden")
    .eq("id", groupId)
    .maybeSingle();
  if (error) throw error;
  if (data?.hidden) throw new HttpError(400, "That is a plan with friends, not a group.");
}
