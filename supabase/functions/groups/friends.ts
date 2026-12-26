/**
 * People you know (#222, the `friends` table): you have shared a group, used a friend
 * link (#226) or are friends, which takes a yes (#334, _shared/calendarShares.ts,
 * `share`). Triggers fill the table. Blocking always wins.
 */
import {
  answerShare,
  askToShare,
  groupsOffered,
  type Share,
  shareByLink,
  sharesOf,
  stopSharing,
  withdrawAsk,
} from "../_shared/calendarShares.ts";
import { INVITE_LIFETIME_MS, looksLikeInviteToken, newInviteToken } from "../_shared/groups.ts";
import { HttpError } from "../_shared/http.ts";
import { encryptionKeyFromEnv, lookupHash } from "../_shared/secretBox.ts";
import { type Db } from "../_shared/supabaseAdmin.ts";
import { pictureLinks } from "../_shared/pictures.ts";
import { shownName, type Lang } from "../_shared/i18n.ts";
import { namedInviter } from "./invitations.ts";
import { readPicked } from "./planWith.ts";

const DAY_MS = 24 * 60 * 60 * 1000;
/** A person sends a link now and then; more than this in a day is not that. */
const MAX_FRIEND_LINKS_PER_DAY = 20;

export interface Friend {
  profileId: string;
  name: string;
  avatarUrl: string | null;
  /** Friends (#334), or a question about it; left out when there is neither. */
  share?: Share;
  /** They ask, and want you in this group: what a yes also says yes to. */
  group?: OfferedGroup;
}

export interface OfferedGroup {
  id: string;
  name: string;
  pictureUrl: string | null;
  memberCount: number;
  /** How many of its members are your friends. */
  friends: number;
}

/** The groups those asking want you in, by who asks: only one they are still in, and you aren't. */
async function offeredGroups(
  db: Db,
  me: string,
  shares: Map<string, Share>,
): Promise<Map<string, OfferedGroup>> {
  const offers = await groupsOffered(db, me);
  if (offers.size === 0) return new Map();
  const { data, error } = await db
    .from("friend_groups")
    .select("id, name, picture_path, group_members(profile_id)")
    .eq("hidden", false)
    .in("id", [...new Set(offers.values())]);
  if (error) throw error;
  const groups = data as {
    id: string;
    name: string;
    picture_path: string | null;
    group_members: { profile_id: string }[];
  }[];
  const pictures = await pictureLinks(
    db,
    groups.map((g) => g.picture_path),
  );
  const out = new Map<string, OfferedGroup>();
  for (const [asker, groupId] of offers) {
    const group = groups.find((g) => g.id === groupId);
    const members = group?.group_members.map((m) => m.profile_id) ?? [];
    if (!group || !members.includes(asker) || members.includes(me)) continue;
    out.set(asker, {
      id: group.id,
      name: group.name,
      pictureUrl: (group.picture_path && pictures.get(group.picture_path)) || null,
      memberCount: members.length,
      friends: members.filter((id) => shares.get(id) === "on").length,
    });
  }
  return out;
}

/** Everyone you know, are friends with or have a question with, without anyone you have blocked. */
export async function listFriends(db: Db, profileId: string, lang: Lang): Promise<Friend[]> {
  const [{ data: rows, error }, { data: blocked, error: blockedErr }, shares] = await Promise.all([
    db.from("friends").select("friend_id").eq("profile_id", profileId),
    db.from("blocked_people").select("blocked_id").eq("blocker_id", profileId),
    sharesOf(db, profileId),
  ]);
  if (error) throw error;
  if (blockedErr) throw blockedErr;
  const gone = new Set(blocked.map((b) => b.blocked_id as string));
  const ids = [...new Set([...rows.map((r) => r.friend_id as string), ...shares.keys()])].filter(
    (id) => !gone.has(id),
  );
  if (ids.length === 0) return [];
  const offered = await offeredGroups(db, profileId, shares);

  const { data: profiles, error: profilesErr } = await db
    .from("profiles")
    .select("id, display_name, avatar_path")
    .in("id", ids);
  if (profilesErr) throw profilesErr;
  const pictures = await pictureLinks(
    db,
    profiles.map((p) => p.avatar_path as string | null),
  );
  return profiles
    .filter((p) => p.display_name)
    .map((p) => ({
      profileId: p.id as string,
      name: shownName(p.display_name as string, lang),
      avatarUrl: p.avatar_path ? (pictures.get(p.avatar_path as string) ?? null) : null,
      ...(shares.has(p.id as string) ? { share: shares.get(p.id as string) } : {}),
      ...(offered.has(p.id as string) ? { group: offered.get(p.id as string) } : {}),
    }))
    .sort((a, b) => a.name.localeCompare(b.name));
}

/**
 * Both directions go: once either of you removes the other, neither is listed, and you are
 * no longer friends. A question they have asked gets a no, which isn't told, and one of
 * your own is taken back.
 */
export async function removeFriend(db: Db, profileId: string, friendId: string): Promise<void> {
  // The id is written into the filter below, so it must be an id and nothing more.
  if (!readPicked([friendId], profileId)) {
    throw new HttpError(400, "That person isn't one of your friends.");
  }
  await stopSharing(db, profileId, friendId);
  await withdrawAsk(db, profileId, friendId);
  if ((await sharesOf(db, profileId)).get(friendId) === "asks") {
    await answerShare(db, profileId, friendId, false);
  }
  const { error } = await db
    .from("friends")
    .delete()
    .or(
      `and(profile_id.eq.${profileId},friend_id.eq.${friendId}),` +
        `and(profile_id.eq.${friendId},friend_id.eq.${profileId})`,
    );
  if (error) throw error;
}

/** The live link behind a token, and who made it; refused if it never was one or has expired. */
async function findFriendLink(
  db: Db,
  token: unknown,
): Promise<{ id: string; madeBy: string; shares: boolean }> {
  if (!looksLikeInviteToken(token)) throw new HttpError(400, "That friend link is not valid.");
  const { data, error } = await db
    .from("friend_links")
    .select("id, created_by, expires_at, shares")
    .eq("token_hash", await lookupHash(token, encryptionKeyFromEnv()))
    .maybeSingle();
  if (error) throw error;
  if (!data) throw new HttpError(404, "That friend link is not valid.");
  if (Date.parse(data.expires_at) <= Date.now()) {
    throw new HttpError(410, "That friend link has expired. Ask for a new one.");
  }
  return { id: data.id, madeBy: data.created_by, shares: data.shares === true };
}

/**
 * A new link to send (#226). A fresh one each time, as only a fingerprint is kept.
 * `shares` when it was made with the text that says a yes also shares calendars
 * (#306); an older app doesn't say, and its links make friends only.
 */
export async function makeFriendLink(db: Db, profileId: string, origin: string, shares: boolean) {
  const since = new Date(Date.now() - DAY_MS).toISOString();
  const { count, error: countErr } = await db
    .from("friend_links")
    .select("id", { count: "exact", head: true })
    .eq("created_by", profileId)
    .gt("created_at", since);
  if (countErr) throw countErr;
  if ((count ?? 0) >= MAX_FRIEND_LINKS_PER_DAY) {
    throw new HttpError(429, "You have made too many friend links today. Try again tomorrow.");
  }
  const token = newInviteToken();
  const expiresAt = new Date(Date.now() + INVITE_LIFETIME_MS).toISOString();
  const { error } = await db.from("friend_links").insert({
    token_hash: await lookupHash(token, encryptionKeyFromEnv()),
    created_by: profileId,
    expires_at: expiresAt,
    shares,
  });
  if (error) throw error;
  return { url: `${origin}/friend/${token}`, expiresAt };
}

/** Who made a link, and whether it is about calendars too, for the page it opens, before anyone signs in. */
export async function previewFriendLink(db: Db, token: unknown) {
  const { madeBy, shares } = await findFriendLink(db, token);
  const { data, error } = await db
    .from("profiles")
    .select("display_name, avatar_path")
    .eq("id", madeBy)
    .maybeSingle();
  if (error) throw error;
  const path = data?.avatar_path as string | null | undefined;
  return {
    friend: {
      name: namedInviter(data?.display_name),
      avatarUrl: (await pictureLinks(db, [path])).get(path ?? "") ?? null,
    },
    shares,
  };
}

/**
 * The holder's tap is the yes: you know each other now. Blocked either way reads as a
 * dead link, so the answer never says who blocked whom.
 *
 * With `share` the page said that a yes makes you friends, who see when each other are busy
 * (#306, #334). The first to do that by a link is a friend of whoever made it; anyone after
 * them asks, since a link passed on must never show a stranger when you are busy. So does
 * whoever has a link made by an app that didn't say so (`shares` false).
 */
export async function addFriendByLink(db: Db, profileId: string, token: unknown, share: boolean) {
  const { id, madeBy, shares } = await findFriendLink(db, token);
  if (madeBy === profileId) throw new HttpError(400, "This is your own friend link.");
  const { data: blocks, error: blockErr } = await db
    .from("blocked_people")
    .select("blocker_id")
    .or(
      `and(blocker_id.eq.${profileId},blocked_id.eq.${madeBy}),and(blocker_id.eq.${madeBy},blocked_id.eq.${profileId})`,
    );
  if (blockErr) throw blockErr;
  if (blocks.length > 0) throw new HttpError(404, "That friend link is not valid.");
  const { error } = await db.from("friends").upsert(
    [
      { profile_id: profileId, friend_id: madeBy },
      { profile_id: madeBy, friend_id: profileId },
    ],
    { onConflict: "profile_id,friend_id", ignoreDuplicates: true },
  );
  if (error) throw error;
  if (!share) return;
  // A second tap by someone who shares already never uses the link up.
  if ((await sharesOf(db, profileId)).get(madeBy) === "on") return;

  if (shares) {
    const { data: first, error: firstErr } = await db
      .from("friend_links")
      .update({ share_used: true })
      .eq("id", id)
      .eq("share_used", false)
      .select("id");
    if (firstErr) throw firstErr;
    if (first.length > 0) return await shareByLink(db, profileId, madeBy);
  }
  try {
    await askToShare(db, profileId, madeBy);
  } catch (err) {
    // Too many questions today: you know each other all the same, and can ask in Venner.
    if (!(err instanceof HttpError)) throw err;
  }
}
