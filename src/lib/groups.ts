/**
 * The small rules about groups the browser needs to know too.
 *
 * The database and the `groups` Edge Function are what actually enforce these
 * (supabase/migrations/…_friend_groups.sql and _shared/groups.ts). The copies
 * here exist so a form can stop someone typing a 200-character name before
 * the round trip, not as the rule itself.
 */

/** Longest group name that will be stored. */
export const MAX_GROUP_NAME_LENGTH = 60;

/** Longest group description that will be stored (#152). */
export const MAX_GROUP_DESCRIPTION_LENGTH = 200;

/** Longest custom display name that will be stored. */
export const MAX_DISPLAY_NAME_LENGTH = 40;

/** Most email addresses one invitation may carry (the groups function's own limit). */
export const MAX_EMAILS_PER_INVITE = 10;

/** Someone you share at least one group with, and which groups those are. */
export interface KnownPerson {
  profileId: string;
  name: string;
  groupNames: string[];
  /** A link to their profile picture (#187), if they have one. */
  avatarUrl?: string | null;
}

/**
 * Everyone you're in a group with, to invite somewhere new: you left out, and
 * so is anyone already in `except` (the group being invited to). Sorted by
 * name, so the list reads the same every time it opens.
 */
export function knownPeople(
  groups: {
    id: string;
    name: string;
    members: { profileId: string; name: string; isYou: boolean; avatarUrl?: string | null }[];
  }[],
  except?: string,
  /** People from groups since gone (#222); they have no group to name. */
  friends: { profileId: string; name: string; avatarUrl?: string | null }[] = [],
): KnownPerson[] {
  const inExcept = new Set(
    groups.find((g) => g.id === except)?.members.map((m) => m.profileId) ?? [],
  );
  const people = new Map<string, KnownPerson>();
  for (const g of groups) {
    for (const m of g.members) {
      if (m.isYou || inExcept.has(m.profileId)) continue;
      const person = people.get(m.profileId);
      if (person) person.groupNames.push(g.name);
      else
        people.set(m.profileId, {
          profileId: m.profileId,
          name: m.name,
          groupNames: [g.name],
          ...(m.avatarUrl && { avatarUrl: m.avatarUrl }),
        });
    }
  }
  for (const f of friends) {
    if (inExcept.has(f.profileId) || people.has(f.profileId)) continue;
    people.set(f.profileId, {
      profileId: f.profileId,
      name: f.name,
      groupNames: [],
      ...(f.avatarUrl && { avatarUrl: f.avatarUrl }),
    });
  }
  return [...people.values()].sort((a, b) => a.name.localeCompare(b.name));
}

/** The friends you share no group with now: everyone else is listed under a group already. */
export function friendsOutsideGroups<F extends { profileId: string }>(
  friends: F[],
  groups: { members: { profileId: string }[] }[],
): F[] {
  const inGroups = new Set(groups.flatMap((g) => g.members.map((m) => m.profileId)));
  return friends.filter((f) => !inGroups.has(f.profileId));
}

/**
 * Who is in which group, as one string: equal for the same memberships in
 * any order. A change means some group's calendars need fetching again (a new
 * member's busy times are missing until then); anything else doesn't.
 */
export function membershipKey(
  groups: { id: string; members: { profileId: string }[] }[] | undefined,
): string {
  return (groups ?? [])
    .map(
      (g) =>
        `${g.id}:${g.members
          .map((m) => m.profileId)
          .sort()
          .join(",")}`,
    )
    .sort()
    .join(";");
}

/** Shaped like an email address: enough to catch a typo before asking the server. */
export function looksLikeEmail(text: string): boolean {
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(text.trim());
}

/** The words for "7 days", "3 hours" and so on, from the page's dictionary. */
interface InviteExpiryWords {
  expired: string;
  days: (n: number) => string;
  hours: (n: number) => string;
  underAnHour: string;
}

/**
 * How long is left on an invite link, in words: "7 days", "6 hours", or
 * "soon" for the last stretch. Whole units only, because an invite is
 * something you glance at before pasting it into a chat, not a countdown.
 */
export function inviteExpiryLabel(
  expiresAt: string,
  words: InviteExpiryWords,
  now = Date.now(),
): string {
  const left = Date.parse(expiresAt) - now;
  if (!Number.isFinite(left) || left <= 0) return words.expired;
  const days = Math.floor(left / 86_400_000);
  if (days >= 1) return words.days(days);
  const hours = Math.floor(left / 3_600_000);
  if (hours >= 1) return words.hours(hours);
  return words.underAnHour;
}

/**
 * What a swipe on a group does (#223). Only the person who made it can delete
 * it for everyone, which is asked first; anyone else leaves. Alone in it,
 * leaving deletes it (leave_friend_group), with nobody else to lose it.
 */
export function groupSwipe(
  group: { createdBy: string | null; members: unknown[] },
  youId: string,
): "delete-alone" | "delete-for-all" | "leave" {
  if (group.members.length <= 1) return "delete-alone";
  return group.createdBy === youId ? "delete-for-all" : "leave";
}

/** What each is called under their face: the first name, or the whole one where two share it. */
export function calledNames(names: string[]): string[] {
  const first = (name: string) => name.trim().split(/\s+/)[0] ?? name;
  return names.map((name) =>
    names.filter((other) => first(other) === first(name)).length > 1 ? name : first(name),
  );
}
