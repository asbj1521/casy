/** The groups function's invitations and invite links (#160, split out of index.ts). */
import {
  addToGroup,
  askToShare,
  asksLeft,
  sharesOf,
  tooManyAsks,
} from "../_shared/calendarShares.ts";
import {
  type Invitees,
  looksLikeInviteToken,
  MAX_EMAIL_LOOKUPS_PER_DAY,
  MAX_GROUP_MEMBERS,
  MAX_PICKED_PER_DAY,
} from "../_shared/groups.ts";
import { HttpError } from "../_shared/http.ts";
import { encryptionKeyFromEnv, lookupHash } from "../_shared/secretBox.ts";
import { type Db } from "../_shared/supabaseAdmin.ts";
import { NO_NAME } from "../_shared/i18n.ts";
import { pictureLinks } from "../_shared/pictures.ts";

export const DAY_MS = 24 * 60 * 60 * 1000;

/**
 * Everyone the caller may pick to invite: who they share a group with right
 * now, and their friends from groups since gone (#222), themself left out.
 */
export async function knownPeople(db: Db, profileId: string): Promise<Set<string>> {
  const { data: friends, error: friendsErr } = await db
    .from("friends")
    .select("friend_id")
    .eq("profile_id", profileId);
  if (friendsErr) throw friendsErr;
  const known = friends.map((f) => f.friend_id as string);
  const { data: mine, error: mineErr } = await db
    .from("group_members")
    .select("group_id")
    .eq("profile_id", profileId);
  if (mineErr) throw mineErr;
  if (mine.length === 0) return new Set(known);
  const { data: others, error } = await db
    .from("group_members")
    .select("profile_id")
    .in(
      "group_id",
      mine.map((m) => m.group_id),
    )
    .neq("profile_id", profileId);
  if (error) throw error;
  return new Set([...known, ...others.map((o) => o.profile_id as string)]);
}

/** Who is about to be brought in: friends, other people picked, and the accounts behind the emails. */
export interface ResolvedInvitees {
  friends: string[];
  others: string[];
  byEmail: string[];
}

/**
 * Check the daily limits and work out who the invitees are, before anything
 * is changed (so a refused request makes no group and sends nothing).
 *
 * Picked people must be known to the caller (knownPeople) or be found by name (#334);
 * anyone else is dropped without a word, since only a doctored request could name them.
 * Those who aren't friends are asked to be, and `named` says whether the caller has a
 * name to ask by. Whatever would stop it halfway is said here: no room for the friends
 * picked, or somebody the caller has blocked. `groupId` is null for a group not made yet.
 *
 * Email addresses are where care is needed: nothing the caller gets back may
 * say whether an address has an account. So their limit counts every lookup
 * (in group_email_lookups, which stores no address), never the matches, and
 * an address that matches nobody is simply not invited.
 */
export async function resolveInvitees(
  db: Db,
  profileId: string,
  invitees: Invitees,
  named: boolean,
  groupId: string | null,
): Promise<ResolvedInvitees> {
  const since = new Date(Date.now() - DAY_MS).toISOString();

  if (invitees.profileIds.length > 0) {
    const [invited, added] = await Promise.all([
      db
        .from("group_invitations")
        .select("profile_id", { count: "exact", head: true })
        .eq("invited_by", profileId)
        .eq("via_email", false)
        .gt("created_at", since),
      // Friends put in at once, who are told of it like of an invitation.
      db
        .from("group_members")
        .select("profile_id", { count: "exact", head: true })
        .eq("added_by", profileId)
        .gt("joined_at", since),
    ]);
    if (invited.error) throw invited.error;
    if (added.error) throw added.error;
    if (
      (invited.count ?? 0) + (added.count ?? 0) + invitees.profileIds.length >
      MAX_PICKED_PER_DAY
    ) {
      throw new HttpError(429, "You have sent too many invitations today. Try again tomorrow.");
    }
  }

  let byEmail: string[] = [];
  if (invitees.emails.length > 0) {
    const { count, error } = await db
      .from("group_email_lookups")
      .select("id", { count: "exact", head: true })
      .eq("profile_id", profileId)
      .gt("created_at", since);
    if (error) throw error;
    if ((count ?? 0) + invitees.emails.length > MAX_EMAIL_LOOKUPS_PER_DAY) {
      throw new HttpError(
        429,
        "You have looked up too many email addresses today. Try again tomorrow.",
      );
    }
    // Old rows only ever served yesterday's limit.
    const { error: pruneErr } = await db
      .from("group_email_lookups")
      .delete()
      .eq("profile_id", profileId)
      .lt("created_at", since);
    if (pruneErr) throw pruneErr;
    const { error: logErr } = await db
      .from("group_email_lookups")
      .insert(invitees.emails.map(() => ({ profile_id: profileId })));
    if (logErr) throw logErr;

    const found = await Promise.all(
      invitees.emails.map(async (email) => {
        const { data, error: findErr } = await db.rpc("find_user_by_email", { p_email: email });
        if (findErr) throw findErr;
        return data as string | null;
      }),
    );
    byEmail = found.filter((id): id is string => !!id && id !== profileId);
  }

  if (invitees.profileIds.length === 0) return { friends: [], others: [], byEmail };
  const [known, shares, findable, blocked, members] = await Promise.all([
    knownPeople(db, profileId),
    sharesOf(db, profileId),
    db
      .from("profiles")
      .select("id")
      .in("id", invitees.profileIds)
      .not("findable_since", "is", null),
    db
      .from("blocked_people")
      .select("blocked_id")
      .eq("blocker_id", profileId)
      .in("blocked_id", invitees.profileIds),
    groupId === null
      ? { data: [{ profile_id: profileId }], error: null }
      : db.from("group_members").select("profile_id").eq("group_id", groupId),
  ]);
  if (findable.error) throw findable.error;
  if (blocked.error) throw blocked.error;
  if (members.error) throw members.error;
  if (blocked.data.length > 0) throw new HttpError(400, "You have blocked someone you picked.");
  const found = new Set(findable.data.map((p) => p.id as string));
  const picked = invitees.profileIds.filter(
    (id) => id !== profileId && (known.has(id) || found.has(id)),
  );
  const friends = picked.filter((id) => shares.get(id) === "on");
  const others = picked.filter((id) => shares.get(id) !== "on");
  if (!named && others.some((id) => !known.has(id))) {
    throw new HttpError(400, "Give yourself a name.");
  }
  const inside = new Set(members.data.map((m) => m.profile_id as string));
  if (inside.size + friends.filter((id) => !inside.has(id)).length > MAX_GROUP_MEMBERS) {
    throw new HttpError(
      400,
      inside.size >= MAX_GROUP_MEMBERS
        ? "This group is full (20 members)."
        : "A group holds 20 people. Pick fewer.",
    );
  }
  const asks = others.filter((id) => !shares.has(id)).length;
  if (asks > 0 && asks > (await asksLeft(db, profileId))) throw tooManyAsks();
  return { friends, others, byEmail };
}

/**
 * Brings them in: a friend at once, anyone else by asking them to be friends and come
 * along (#334), and an email's by an invitation. Who was skipped (already in, already
 * asked) is never said.
 */
export async function sendInvites(
  db: Db,
  groupId: string,
  profileId: string,
  { friends, others, byEmail }: ResolvedInvitees,
): Promise<void> {
  // One at a time, so the group's limit counts each.
  for (const id of friends) await addToGroup(db, groupId, profileId, id);
  for (const id of others) await askToShare(db, profileId, id, { groupId });
  if (byEmail.length === 0) return;
  const { error } = await db.rpc("send_group_invitations", {
    p_group_id: groupId,
    p_inviter: profileId,
    p_profile_ids: byEmail,
    p_via_email: true,
  });
  if (error) throw error;
}

/**
 * Notes that someone leaves a group (#334): a friend can't just add them again, only ask.
 * It is gone once they are in it again, or the group is.
 */
export async function rememberLeft(db: Db, groupId: string, profileId: string): Promise<void> {
  const { data: group, error } = await db
    .from("friend_groups")
    .select("hidden")
    .eq("id", groupId)
    .maybeSingle();
  if (error) throw error;
  if (!group || group.hidden) return;
  const { error: leftErr } = await db.from("group_invitations").upsert(
    {
      group_id: groupId,
      profile_id: profileId,
      invited_by: null,
      via_email: false,
      status: "left",
    },
    { onConflict: "group_id,profile_id" },
  );
  if (leftErr) throw leftErr;
}

/** The caller's open invitations: which group, who asked, how many are in it already. */
export async function listInvitations(db: Db, profileId: string) {
  const { data: rows, error } = await db
    .from("group_invitations")
    .select(
      "group_id, invited_by, created_at, friend_groups!inner(name, description, picture_path)",
    )
    .eq("profile_id", profileId)
    .eq("status", "pending")
    .order("created_at", { ascending: false });
  if (error) throw error;
  if (rows.length === 0) return [];

  const groupIds = rows.map((r) => r.group_id);
  const inviterIds = [...new Set(rows.map((r) => r.invited_by).filter((id) => id !== null))];
  const [members, inviters] = await Promise.all([
    db.from("group_members").select("group_id").in("group_id", groupIds),
    db.from("profiles").select("id, display_name, avatar_path").in("id", inviterIds),
  ]);
  if (members.error) throw members.error;
  if (inviters.error) throw inviters.error;
  const memberCount = new Map<string, number>();
  for (const m of members.data) memberCount.set(m.group_id, (memberCount.get(m.group_id) ?? 0) + 1);
  const nameOf = new Map(inviters.data.map((p) => [p.id, p.display_name]));
  const avatarOf = new Map(inviters.data.map((p) => [p.id, p.avatar_path as string | null]));
  // The group's picture, else the inviter's (#224).
  const pictureOf = (r: (typeof rows)[number]) =>
    (r.friend_groups as unknown as { picture_path: string | null }).picture_path ??
    (r.invited_by ? avatarOf.get(r.invited_by) : null);
  const pictures = await pictureLinks(db, rows.map(pictureOf));

  return rows.map((r) => ({
    groupId: r.group_id,
    pictureUrl: pictures.get(pictureOf(r) ?? "") ?? null,
    // A to-one embed, which the untyped client takes for a list.
    groupName: (r.friend_groups as unknown as { name: string }).name,
    groupDescription:
      (r.friend_groups as unknown as { description: string | null }).description ?? null,
    memberCount: memberCount.get(r.group_id) ?? 0,
    // Null once the inviter's account is gone, or they have no name; the invitation still stands.
    invitedBy: namedInviter(r.invited_by ? nameOf.get(r.invited_by) : null),
    createdAt: r.created_at,
  }));
}

/** An inviter's name, or null for someone with no name to give. */
export function namedInviter(name: string | null | undefined): string | null {
  return name && name !== NO_NAME ? name : null;
}

/** The live invite behind a link, with its group; refused if it never was one or has expired. */
export async function findInvite(db: Db, token: unknown) {
  if (!looksLikeInviteToken(token)) throw new HttpError(400, "That invite link is not valid.");
  const { data: invite, error } = await db
    .from("group_invites")
    .select(
      "group_id, expires_at, created_by, friend_groups!inner(name, description, picture_path)",
    )
    .eq("token_hash", await lookupHash(token, encryptionKeyFromEnv()))
    .maybeSingle();
  if (error) throw error;
  if (!invite) throw new HttpError(404, "That invite link is not valid.");
  if (Date.parse(invite.expires_at) <= Date.now()) {
    throw new HttpError(410, "That invite link has expired. Ask for a new one.");
  }
  // A to-one embed, which the untyped client takes for a list.
  const group = invite.friend_groups as unknown as {
    name: string;
    description: string | null;
    picture_path: string | null;
  };
  return {
    groupId: invite.group_id as string,
    groupName: group.name,
    groupDescription: group.description ?? null,
    groupPicture: group.picture_path,
    // Null once their account is gone; the link still works.
    madeBy: (invite.created_by as string | null) ?? null,
  };
}
