/** The groups function's members, names and group list (#160, split out of index.ts). */
import { DEFAULT_ZONE } from "../_shared/timezones.ts";
import {
  aiConsentVersion,
  aiTesterAllowed,
  CONSENT_STILL_GOOD,
  CONSENT_VERSION,
} from "../_shared/aiAccess.ts";
import { type Caller } from "../_shared/auth.ts";
import { blindGroups, hasBlindDates } from "../_shared/blindDates.ts";
import { comingPerGroup, displayNameFor, loginName } from "../_shared/groups.ts";
import { NO_NAME, shownName, type Lang } from "../_shared/i18n.ts";
import { HttpError } from "../_shared/http.ts";
import { pictureLinks } from "../_shared/pictures.ts";
import { type Db } from "../_shared/supabaseAdmin.ts";

/**
 * Remember what the caller is called, from their own verified login.
 *
 * This is how a member list can say "Simon": names live in auth.users, which
 * group queries can't join to, so each person's name is copied into `profiles`
 * whenever they use the app.
 *
 * Goes through the remember_login_name function rather than a plain upsert
 * because it has to back off once someone has chosen their own name: a plain
 * upsert would stomp a custom name right back to the login-derived one on the
 * very next call.
 */
export async function rememberName(db: Db, caller: Caller): Promise<void> {
  const { error } = await db.rpc("remember_login_name", {
    p_id: caller.id,
    p_display_name: displayNameFor(caller),
  });
  if (error) throw error;
}

/** How long a group says who added you. */
const ADDED_SAID_MS = 7 * 24 * 3600_000;

/**
 * Everyone in a group, for a caller who must be in it. Only a member may read
 * or refresh a group's availability, and the membership check is what decides
 * it: holding the group's id proves nothing. One query answers both "who is in
 * it" and "is the caller in it".
 */
export async function membersAsMember(
  db: Db,
  groupId: string,
  profileId: string,
): Promise<string[]> {
  const { data: members, error } = await db
    .from("group_members")
    .select("profile_id")
    .eq("group_id", groupId);
  if (error) throw error;
  const memberIds = members.map((m) => m.profile_id as string);
  if (!memberIds.includes(profileId)) throw new HttpError(403, "You are not in that group.");
  return memberIds;
}

/**
 * The groups this person is in, each with its members' names.
 *
 * Two round trips whatever the number of groups: one for the groups with all
 * their members (embedded through the foreign keys), one for the names.
 * `callerName` is the caller's own name straight from their login, so they
 * are named correctly even before rememberName's write has landed.
 */
export async function listGroups(
  db: Db,
  profileId: string,
  callerName: string,
  lang: Lang,
  /** Hidden groups too (#285), each marked `hidden`: only for an app that asks. */
  withHidden = false,
) {
  type Row = {
    /** Your own choice for the group: whether you are asked for blind dates (#311). */
    prime_dates: boolean;
    friend_groups: {
      id: string;
      name: string;
      description: string | null;
      created_at: string;
      created_by: string | null;
      picture_path: string | null;
      hidden: boolean;
      time_zone: string | null;
      group_members: { profile_id: string; joined_at: string; added_by: string | null }[];
    } | null;
  };
  const { data: mine, error: mineErr } = await db
    .from("group_members")
    .select(
      "prime_dates, friend_groups(id, name, description, created_at, created_by, picture_path, hidden, time_zone, group_members(profile_id, joined_at, added_by))",
    )
    .eq("profile_id", profileId);
  if (mineErr) throw mineErr;

  // A to-one embed comes back as a single row, which the untyped client
  // can't know; hence the cast.
  const rows = mine as unknown as Row[];
  const primeOff = new Set(
    rows.filter((r) => r.prime_dates === false && r.friend_groups).map((r) => r.friend_groups!.id),
  );
  const groups = rows
    .map((r) => r.friend_groups)
    .filter((g) => g !== null)
    .filter((g) => withHidden || !g.hidden)
    .sort((a, b) => Date.parse(a.created_at) - Date.parse(b.created_at));
  if (groups.length === 0) return [];

  // The caller's own id is included here too, not just other members': if
  // they have chosen a custom name, that is what they should see themself
  // called, the same as everyone else does.
  const memberIds = [...new Set(groups.flatMap((g) => g.group_members.map((m) => m.profile_id)))];
  // The names and the invitations only need the groups, so both are asked
  // for side by side (#158).
  const [
    { data: names, error: namesErr },
    { data: invitations, error: invitationsErr },
    { data: friends, error: friendsErr },
    coming,
  ] = await Promise.all([
    db.from("profiles").select("id, display_name, name_is_custom, avatar_path").in("id", memberIds),
    db
      .from("group_invitations")
      .select("group_id, profile_id")
      // Whoever left has a row too (#334), which is nobody's to see.
      .neq("status", "left")
      .in(
        "group_id",
        groups.map((g) => g.id),
      ),
    db.from("friends").select("friend_id").eq("profile_id", profileId),
    comingPerGroup(
      db,
      groups.map((g) => g.id),
    ),
  ]);
  if (namesErr) throw namesErr;
  if (friendsErr) throw friendsErr;
  const profileOf = new Map(names.map((p) => [p.id, p]));
  // Everyone's profile picture (#187) and each group's (#188), linked in one call.
  const pictures = await pictureLinks(db, [
    ...names.map((p) => p.avatar_path as string | null),
    ...groups.map((g) => g.picture_path),
  ]);
  const avatarOf = (id: string) => {
    const path = profileOf.get(id)?.avatar_path as string | null | undefined;
    return (path && pictures.get(path)) ?? null;
  };

  // The caller's own login-derived name (callerName) is fresher than
  // whatever rememberName last saved, so it wins unless a custom name is on
  // file: that one only a deliberate "set-name" call can produce.
  const own = profileOf.get(profileId);
  const ownName = own?.name_is_custom && own.display_name ? own.display_name : callerName;

  // Who has been invited to each group, but only people the caller already
  // knows, from a group now or as a friend (#222): anyone else's name (or the fact that an email found
  // an account) is not theirs to learn. Declined invitations read as invited,
  // so a "no thanks" is never reported back.
  const known = new Set([...memberIds, ...friends.map((f) => f.friend_id as string)]);
  if (invitationsErr) throw invitationsErr;
  const invitedTo = new Map<string, string[]>();
  for (const i of invitations) {
    if (!known.has(i.profile_id)) continue;
    invitedTo.set(i.group_id, [...(invitedTo.get(i.group_id) ?? []), i.profile_id]);
  }

  // The friend who put you in the group (#334), said for the first days.
  const addedBy = (g: (typeof groups)[number]) => {
    const you = g.group_members.find((m) => m.profile_id === profileId);
    if (!you?.added_by || Date.parse(you.joined_at) < Date.now() - ADDED_SAID_MS) return null;
    const name = profileOf.get(you.added_by)?.display_name as string | undefined;
    // They have left it since.
    return name
      ? { profileId: you.added_by, name: shownName(name, lang), at: you.joined_at }
      : null;
  };

  const blind = blindGroups();
  return groups.map((g) => ({
    id: g.id,
    name: g.name,
    // A plan with friends (#285): kept out of Grupper by the app.
    ...(g.hidden ? { hidden: true } : {}),
    // What the group is for (#152), in its members' words; null for none.
    description: g.description,
    // Its home time zone (#94): where its plans are searched and shown.
    timeZone: g.time_zone ?? DEFAULT_ZONE,
    createdAt: g.created_at,
    // Whoever made the group, so the frontend can offer them (and only
    // them) the delete action. Grants nothing by itself; every membership
    // check still runs.
    createdBy: g.created_by,
    // The group's picture (#188), set by any member; null for none.
    pictureUrl: (g.picture_path && pictures.get(g.picture_path)) ?? null,
    // Blind date (#311): whether the group has them at all, and your own choice there.
    blindDates: !g.hidden && hasBlindDates(g.id, blind),
    primeDates: !primeOff.has(g.id),
    // What deleting the group cancels for everyone, said in the question before it (#320).
    comingEvents: coming.get(g.id) ?? 0,
    members: [...g.group_members]
      .sort((a, b) => Date.parse(a.joined_at) - Date.parse(b.joined_at))
      .map((m) => ({
        profileId: m.profile_id,
        name: shownName(
          m.profile_id === profileId
            ? ownName
            : (profileOf.get(m.profile_id)?.display_name ?? NO_NAME),
          lang,
        ),
        isYou: m.profile_id === profileId,
        joinedAt: m.joined_at,
        avatarUrl: avatarOf(m.profile_id),
      })),
    invited: invitedTo.get(g.id) ?? [],
    ...(addedBy(g) ? { addedBy: addedBy(g) } : {}),
  }));
}

/** Whether they have a name to ask a stranger by (#334): never the part of an email address. */
export const hasName = async (db: Db, caller: Caller): Promise<boolean> =>
  !(await resolveOwnName(db, caller)).needsName;

/**
 * What this person is called: their chosen name if they set one, else their login-derived name.
 * And whether others can find them by it (#334): not before they have been told so, nor by a name
 * that is only the part of an email address (`find_people` holds to the same).
 */
async function resolveOwnName(db: Db, caller: Caller) {
  const { data, error } = await db
    .from("profiles")
    .select("display_name, name_is_custom, findable_since, before_friends, searchable")
    .eq("id", caller.id)
    .maybeSingle();
  if (error) throw error;
  const chosen = data?.name_is_custom ? (data.display_name as string | null) : null;
  const own = chosen || loginName(caller);
  return {
    name: chosen || displayNameFor(caller),
    findable: !!data?.findable_since,
    searchable: data?.searchable !== false,
    beforeFriends: !!data?.before_friends,
    needsName: !own || own.includes("@"),
  };
}

/**
 * Who the caller is, for the page (the `whoami` action): their name and what
 * of the AI is on for them. The checks don't depend on each other, so they
 * run side by side (#158). Any of them failing (a migration not yet applied)
 * is "not yet", never a broken page.
 */
export async function whoAmI(db: Db, caller: Caller, lang: Lang) {
  const profileId = caller.id;
  const orNo = (what: string) => (err: unknown) => {
    console.error(`whoami: couldn't check ${what}`, err);
    return false;
  };
  const [{ name, findable, searchable, beforeFriends, needsName }, consent, tester, avatarUrl] =
    await Promise.all([
      resolveOwnName(db, caller),
      // Which wording they said yes to the AI under (#120).
      aiConsentVersion(db, profileId).catch(orNo("AI consent")),
      // Whether this person is an admin or AI tester. Also as eventLabels, the name app builds from
      // before testers read it by.
      aiTesterAllowed(db, profileId).catch(orNo("AI testers")),
      // Your own profile picture (#187), for the profile.
      ownAvatar(db, profileId).catch((err) => {
        console.error("whoami: couldn't link the profile picture", err);
        return null;
      }),
    ]);
  return {
    name: shownName(name, lang),
    // No name of their own yet: the home page offers to choose one (#170).
    unnamed: name === NO_NAME,
    // Told that anyone can find them by name (#334), and whether they still need one to be found by.
    findable,
    needsName,
    // Their switch: off, only people they know find them.
    searchable,
    // From before friends, and not told yet: told what is new, not only asked for a name.
    beforeFriends,
    // The AI is there for everyone (#147); builds from before that read this.
    aiAllowed: true,
    aiConsent: Number(consent) >= CONSENT_STILL_GOOD,
    // Whether that yes names everything the AI may do now (#310): if not, the app asks about the rest.
    aiConsentCurrent: Number(consent) >= CONSENT_VERSION,
    aiTester: tester,
    eventLabels: tester,
    avatarUrl,
  };
}

/** A link to this person's profile picture (#187), or null for none. */
async function ownAvatar(db: Db, profileId: string): Promise<string | null> {
  const { data, error } = await db
    .from("profiles")
    .select("avatar_path")
    .eq("id", profileId)
    .maybeSingle();
  if (error) throw error;
  const path = data?.avatar_path as string | null | undefined;
  if (!path) return null;
  return (await pictureLinks(db, [path])).get(path) ?? null;
}
