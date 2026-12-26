/**
 * Real friend groups, backed by the `groups` Edge Function.
 *
 * This replaces the generated groups in mockData.ts as the source of who you
 * schedule with. The generated ones stay on as a clearly labelled example for
 * anyone who has not made a group yet, so an empty account still has
 * something to look at.
 *
 * Nothing here says who is calling: the function takes that from the login
 * token the call carries. A group id in one of these requests only gets you
 * as far as your membership already does.
 */
import { queryOptions } from "@tanstack/react-query";

import { withHolidayBlocks } from "@/lib/holidayBlocks";
import { isNativeApp } from "@/lib/nativeApp";
import { firstFromStart } from "@/api/start";
import { callFunction } from "@/lib/supabaseFunctions";
import { unnamedPeople } from "@/lib/unnamed";
import { APP_TIME_ZONE } from "@/lib/zone";
import type { BusyInterval, EventCategory } from "@/types";
import { currentMessages } from "@/i18n/current";

/** One person in a group, as other members see them: a name, nothing more. */
export interface GroupMember {
  profileId: string;
  name: string;
  /** True for the signed-in person, so the list can say "you". */
  isYou: boolean;
  joinedAt: string;
  /** A link to their profile picture (#187), for a week; null for none. */
  avatarUrl?: string | null;
}

export interface Group {
  id: string;
  name: string;
  /** What the group is for, in its members' words (#152); null for none. */
  description: string | null;
  createdAt: string;
  /**
   * Whoever made the group — null if their account is gone (created_by is set
   * null on delete, see the migration). Grants nothing except the ability to
   * delete the group outright; every other action is open to any member.
   */
  createdBy: string | null;
  /** A link to the group's picture (#188), set by any member; null or missing for none. */
  pictureUrl?: string | null;
  /**
   * Your own choice: whether you are asked for a blind date with this group
   * (#311; named after the star before it, #171). Missing from older answers: on.
   */
  primeDates?: boolean;
  /**
   * Whether the group has blind dates at all (#311, `BLIND_DATE_GROUPS`): only
   * then is there a switch for them. Missing from older answers: no.
   */
  blindDates?: boolean;
  /**
   * How many coming events deleting the group cancels for everyone (#320).
   * Missing from answers cached before it existed.
   */
  comingEvents?: number;
  /**
   * A plan with friends picked one by one in the app (#285): only ever sent to
   * the app, which asks for them (`withHidden`); the website never sees one.
   */
  hidden?: boolean;
  members: GroupMember[];
  /**
   * People invited who haven't joined, as profile ids, but only those you
   * already know, from a group or as a friend (the function leaves out anyone else). A "no
   * thanks" still reads as invited here: declining is never reported back.
   */
  invited: string[];
  /** The friend who put you in it (#334), said for its first week. */
  addedBy?: { profileId: string; name: string; at: string };
}

/** Who to invite: people picked from your groups, and email addresses. */
export interface Invitees {
  profileIds: string[];
  emails: string[];
}

/** An invitation waiting for your answer. */
export interface Invitation {
  groupId: string;
  groupName: string;
  /** What the group is for (#152), so the invited person knows what they'd join. */
  groupDescription: string | null;
  memberCount: number;
  /** Who invited you; null if their account has since been deleted. */
  invitedBy: string | null;
  /** The group's picture, else the inviter's (#224); none shows a letter. */
  pictureUrl?: string | null;
  createdAt: string;
}

/** What the group's members are busy with, as far as anyone else may know. */
export interface GroupBusy {
  /** Busy blocks per member id. A member with no calendar linked has none. */
  busy: Record<string, { start: string; end: string; category?: EventCategory }[]>;
  /** Whether each member has a working calendar at all. */
  connected: Record<string, boolean>;
  /**
   * Members whose calendar hasn't been updated for two days or more, and when
   * it last was (ISO). Their busy times still count. Missing from answers
   * cached before it existed.
   */
  outdated?: Record<string, string>;
  /** Members who aren't your friends (#334): `busy` and `connected` say nothing of them. */
  notShared?: string[];
  /** When those of them who have a calendar are busy, a list for each, without saying whose. */
  others?: BusyInterval[][];
  /** True if the backend stopped early because there were too many blocks. */
  truncated: boolean;
}

/**
 * The cache key for a person's groups, shared by every place that reads or
 * writes it (the query itself, and any mutation that hands back a fresh
 * group list) so a successful create/join/leave/delete can update the cache
 * directly instead of triggering a refetch.
 */
export function groupsQueryKey(userId: string) {
  return ["groups", userId] as const;
}

/**
 * Your groups. `userId` only keys the cache so one person's answer is never
 * served to the next; the function itself learns who is asking from the token.
 */
export function groupsQuery(userId: string) {
  return queryOptions({
    queryKey: groupsQueryKey(userId),
    queryFn: (): Promise<Group[]> =>
      firstFromStart(userId, "groups", async () => {
        const body = await callFunction<{ groups?: Group[] }>("groups", {
          body: { action: "list" },
          errorMessage: currentMessages().api.loadGroups,
        });
        return body.groups ?? [];
      }),
    staleTime: 60_000,
  });
}

/** Everyone's busy time in one group, across the scheduling search window. */
export function groupBusyQuery(userId: string, groupId: string | null, from: string, to: string) {
  return queryOptions({
    queryKey: ["group-busy", userId, groupId, from, to],
    queryFn: async (): Promise<GroupBusy> =>
      await callFunction<GroupBusy>("groups", {
        body: { action: "busy", groupId, from, to },
        errorMessage: currentMessages().api.loadGroupCalendars,
      }),
    enabled: !!groupId,
    staleTime: 60_000,
  });
}

/**
 * Sync the members' calendars that haven't been for a while (the groups
 * function's `refresh`), so the next search uses fresh busy times. Answers
 * within about 10 seconds: `complete` is false if some syncs were still
 * running then (they finish on the server anyway), `synced` whether any
 * account was due at all.
 */
export async function refreshGroupCalendars(
  groupId: string,
  /** How recently an account must have synced to be left alone (the server keeps it to 1-10 min). */
  freshForSeconds: number,
): Promise<{ complete: boolean; synced: boolean }> {
  return await callFunction("groups", {
    body: { action: "refresh", groupId, freshForSeconds },
  });
}

/**
 * A new group. The server also takes invitations to send with it; the app
 * invites in a step of its own since #153, so it sends none.
 */
export async function createGroup({
  name,
  description,
  invitees,
}: {
  name: string;
  /** What the group is for (#152), optional. */
  description?: string;
  invitees?: Invitees;
}): Promise<{ groups: Group[]; createdId: string }> {
  return await callFunction("groups", {
    body: { action: "create", name, description, ...invitees },
    errorMessage: currentMessages().api.createGroup,
  });
}

/**
 * Invite people to a group you're in. The answer never says which emails
 * matched an account: that is the invited person's business.
 */
export async function inviteMembers(
  groupId: string,
  invitees: Invitees,
): Promise<{ groups: Group[] }> {
  return await callFunction("groups", {
    body: { action: "invite-members", groupId, ...invitees },
    errorMessage: currentMessages().api.inviteMembers,
  });
}

export function invitationsQueryKey(userId: string) {
  return ["invitations", userId] as const;
}

/** Invitations to groups, waiting for your yes or no. */
export function invitationsQuery(userId: string) {
  return queryOptions({
    queryKey: invitationsQueryKey(userId),
    queryFn: (): Promise<Invitation[]> =>
      firstFromStart(userId, "invitations", async () => {
        const body = await callFunction<{ invitations?: Invitation[] }>("groups", {
          body: { action: "invitations" },
          errorMessage: currentMessages().api.loadInvitations,
        });
        return body.invitations ?? [];
      }),
    staleTime: 60_000,
  });
}

/**
 * A short fingerprint of everything that can change for you (groups,
 * invitations, events and answers): different whenever any of it changed.
 * How often it is asked is up to useLiveUpdates (lib/livePace.ts); it is
 * asked at once when you come back to the tab, never while the tab is hidden.
 */
export function pulseQuery(userId: string) {
  return queryOptions({
    queryKey: ["pulse", userId],
    queryFn: (): Promise<string> =>
      firstFromStart(userId, "pulse", async () => {
        const body = await callFunction<{ pulse: string }>("groups", { body: { action: "pulse" } });
        return body.pulse;
      }),
    staleTime: 0,
    // A missed beat is simply asked again on the next one.
    retry: false,
  });
}

/** Join the group you were invited to. */
export async function acceptInvitation(
  groupId: string,
): Promise<{ groups: Group[]; invitations: Invitation[]; joinedId: string }> {
  return await callFunction("groups", {
    body: { action: "accept-invitation", groupId },
    errorMessage: currentMessages().api.answerInvitation,
  });
}

/** Say no thanks. Whoever invited you isn't told. */
export async function declineInvitation(groupId: string): Promise<{ invitations: Invitation[] }> {
  return await callFunction("groups", {
    body: { action: "decline-invitation", groupId },
    errorMessage: currentMessages().api.answerInvitation,
  });
}

/** The signed-in person: what to call them, and whether AI is on for them (#111). */
export interface WhoAmI {
  name: string;
  /** No name of their own yet (#170): the home page offers to choose one. Missing reads as named. */
  unnamed?: boolean;
  /** Told that anyone can find them by name (#334), and findable since, once they have one. */
  findable?: boolean;
  /** Their switch in Settings: off, only people they know find them. Missing until the server has said. */
  searchable?: boolean;
  /** Has no name to be found by: none at all, or only the part of their email address. */
  needsName?: boolean;
  /** Had an account before friends, and hasn't been told what is new (#334). */
  beforeFriends?: boolean;
  /** A link to your profile picture (#187); null or missing for none. */
  avatarUrl?: string | null;
  /** Missing in answers from before #111 (a remembered copy): read as off. */
  aiAllowed?: boolean;
  /**
   * Whether this person gets the AI features that are admin-only while they
   * are tested: admins and AI testers. Missing reads as off.
   */
  aiTester?: boolean;
  /** The same, by its name before testers; read when aiTester is missing. */
  eventLabels?: boolean;
  /**
   * Whether they said yes, under a wording that still counts, to Casy's AI using
   * content from their calendar (#120). Missing reads as no.
   */
  aiConsent?: boolean;
  /**
   * Whether that yes names everything the AI may do now. The app asks about what is
   * new (#310); the website does nothing that needs it.
   */
  aiConsentCurrent?: boolean;
}

/** The cache key for the signed-in person's resolved display name. */
export function whoAmIQueryKey(userId: string) {
  return ["whoami", userId] as const;
}

/**
 * What to call the signed-in person: their chosen name if they set one on
 * the profile page, otherwise the name their login hands over (a Google name,
 * or the part of an email before the @).
 */
export function whoAmIQuery(userId: string) {
  return queryOptions({
    queryKey: whoAmIQueryKey(userId),
    queryFn: (): Promise<WhoAmI> =>
      firstFromStart(userId, "whoami", () =>
        callFunction<WhoAmI>("groups", {
          body: { action: "whoami" },
          errorMessage: currentMessages().api.loadProfile,
        }),
      ),
    staleTime: 60_000,
  });
}

/** Set a custom display name, shown to group members instead of the login-derived one. */
export async function setDisplayName(name: string): Promise<{ name: string }> {
  return await callFunction("groups", {
    body: { action: "set-name", name },
    errorMessage: currentMessages().api.setName,
  });
}

/** Rename a group. Any member can do this, not just whoever created it. */
export async function renameGroup(groupId: string, name: string): Promise<{ groups: Group[] }> {
  return await callFunction("groups", {
    body: { action: "rename", groupId, name },
    errorMessage: currentMessages().api.renameGroup,
  });
}

/** What the group is for (#152), set by any member; empty removes it. */
export async function describeGroup(
  groupId: string,
  description: string,
): Promise<{ groups: Group[] }> {
  return await callFunction("groups", {
    body: { action: "describe", groupId, description },
    errorMessage: currentMessages().api.describeGroup,
  });
}

/** Blind date on or off with a group, for you only (#311). */
export async function setPrimeDates(groupId: string, on: boolean): Promise<{ groups: Group[] }> {
  return await callFunction("groups", {
    body: { action: "set-prime-dates", groupId, on },
    errorMessage: currentMessages().api.setPrimeDates,
  });
}

/** A fresh invite link. Earlier links for the group keep working until they expire. */
export async function createInvite(groupId: string): Promise<{ url: string; expiresAt: string }> {
  return await callFunction("groups", {
    // From the app the link always points to casy.app, even when the app is
    // served by the dev server (live reload), whose address no other phone can open.
    body: { action: "invite", groupId, app: isNativeApp },
    errorMessage: currentMessages().api.invite,
  });
}

/** A new link to become your friend: the first to say yes is one at once (#226, #306). */
export async function createFriendLink(): Promise<{ url: string; expiresAt: string }> {
  return await callFunction("groups", {
    body: { action: "friend-link", app: isNativeApp, share: true },
    errorMessage: currentMessages().api.friendLink,
  });
}

/** Who made a friend link, for its page before anyone signs in. */
export async function previewFriend(token: string): Promise<{
  friend: { name: string | null; avatarUrl: string | null };
}> {
  return await callFunction("groups", {
    body: { action: "preview-friend", token },
    errorMessage: currentMessages().api.preview,
  });
}

/** Say yes to a friend link: friends, or, where someone used it before you, asked. */
export async function addFriend(token: string): Promise<{ friends: Friend[] }> {
  return await callFunction("groups", {
    body: { action: "add-friend", token, share: true },
    errorMessage: currentMessages().api.friendLink,
  });
}

/** The group behind an invite link, for the join page before anyone signs in. */
export async function previewInvite(token: string): Promise<{
  group: {
    id: string;
    name: string;
    description?: string | null;
    memberCount: number;
    /** Who made the link (#211); null once their account is gone. */
    invitedBy?: string | null;
    /** The group's picture, else the maker's (#224); none shows a letter. */
    pictureUrl?: string | null;
  };
}> {
  return await callFunction("groups", {
    body: { action: "preview", token },
    errorMessage: currentMessages().api.preview,
  });
}

export async function joinGroup(token: string): Promise<{ groups: Group[]; joinedId: string }> {
  return await callFunction("groups", {
    body: { action: "join", token },
    errorMessage: currentMessages().api.joinGroup,
  });
}

/** Leave a group. `outcome` is "group_deleted" when you were the last one in it. */
export async function leaveGroup(
  groupId: string,
): Promise<{ groups: Group[]; outcome: "left" | "group_deleted" }> {
  return await callFunction("groups", {
    body: { action: "leave", groupId },
    errorMessage: currentMessages().api.leaveGroup,
  });
}

/**
 * Delete a group outright, removing it (and everyone's membership) for good.
 * Only the person who created it can do this; anyone else should leave
 * instead.
 */
export async function deleteGroup(
  groupId: string,
): Promise<{ groups: Group[]; outcome: "deleted" }> {
  return await callFunction("groups", {
    body: { action: "delete", groupId },
    errorMessage: currentMessages().api.deleteGroup,
  });
}

/**
 * A real group in the shape the scheduling engine wants: participants each
 * carrying their own busy blocks.
 *
 * A member who has linked no calendar has no blocks, so nothing is known about
 * their time. They aren't searched (which finds the same dates as counting
 * them free, without the chart's "everyone can" claiming them) and are named
 * in `waitingFor`: they check suggested dates themselves and answer on My
 * events, and an event only goes ahead once they say yes (#82).
 *
 * If nobody in the group has a calendar, everyone is searched as free, so the
 * group still gets dates to answer by hand, and a decline still finds the
 * next one, rather than no date at all. While the busy times are still
 * loading (`data` undefined) nobody is searched.
 *
 * Members who aren't your friends (#334) are searched without a name
 * (unnamed.ts), and those of them with no calendar are only counted, in
 * `unnamedWaiting`.
 */
export function participantsFromGroup(
  group: Group,
  data: GroupBusy | undefined,
  /** How to mark you in the list, e.g. "Asbjørn (dig)"; unmarked if omitted. */
  markYou: (name: string) => string = (name) => name,
) {
  const connected = group.members.filter((m) => data?.connected[m.profileId]);
  const others = data?.others ?? [];
  const notShared = new Set(data?.notShared);
  const searched = connected.length + others.length > 0 || !data ? connected : group.members;
  return {
    // With Christmas and New Year blocked for everyone (holidayBlocks.ts):
    // every search of a real group starts here, the scheduler's and a
    // decline's alike.
    participants: withHolidayBlocks(
      [
        ...searched.map((m) => ({
          profileId: m.profileId,
          name: m.isYou ? markYou(m.name) : m.name,
          busy: (data?.busy[m.profileId] ?? []) as BusyInterval[],
        })),
        ...unnamedPeople(others, [...notShared]),
      ],
      APP_TIME_ZONE,
    ),
    /** Members with no calendar linked, who check suggested dates themselves. */
    waitingFor: group.members.filter(
      (m) => !data?.connected[m.profileId] && !notShared.has(m.profileId),
    ),
    unnamedWaiting: notShared.size - others.length,
    /** Members searched with a calendar that hasn't been updated for days, and since when. */
    outdated: connected.flatMap((m) => {
      const since = data?.outdated?.[m.profileId];
      return since ? [{ member: m, since }] : [];
    }),
  };
}

/** Someone you know (#222), are friends with (#334), or have a question about it with: `share`. */
export interface Friend {
  profileId: string;
  name: string;
  avatarUrl?: string | null;
  /** Friends, who see when each other are busy (#306); you have asked, or they are asking you. */
  share?: "on" | "asked" | "asks";
  /** They ask, and a yes also puts you in this group of theirs. */
  group?: {
    id: string;
    name: string;
    pictureUrl: string | null;
    memberCount: number;
    /** How many of its members are your friends. */
    friends: number;
  };
}

/** Someone found by name (#334), who can be asked to be friends. */
export interface FoundPerson extends Friend {
  /** How many friends you have in common. */
  mutual: number;
}

export const friendsQueryKey = (userId: string) => ["friends", userId] as const;

/** Not among the remembered queries: these are other people (queryPersistence.ts). */
export function friendsQuery(userId: string) {
  return queryOptions({
    queryKey: friendsQueryKey(userId),
    queryFn: async () =>
      (
        await callFunction<{ friends: Friend[] }>("groups", {
          body: { action: "friends" },
          errorMessage: currentMessages().api.friends,
        })
      ).friends,
  });
}

/** How many ask to be friends and wait for your answer. */
export const shareAsks = (friends: Friend[] | undefined) =>
  (friends ?? []).filter((f) => f.share === "asks").length;

/** Anyone with an account by that name (#334), at most ten. Never remembered: other people. */
export function findPeopleQuery(userId: string, name: string) {
  return queryOptions({
    queryKey: ["find-people", userId, name] as const,
    queryFn: async () =>
      (
        await callFunction<{ people: FoundPerson[] }>("groups", {
          body: { action: "find-people", query: name },
          errorMessage: currentMessages().api.findPeople,
        })
      ).people,
    // There is a limit to how often a day may be looked, so each name is asked for once.
    staleTime: 5 * 60_000,
    retry: false,
  });
}

/** Your friends as they are after something about one of them. */
interface FriendsAnswer {
  friends: Friend[];
}

export async function removeFriend(profileId: string): Promise<Friend[]> {
  const { friends } = await callFunction<FriendsAnswer>("groups", {
    body: { action: "remove-friend", profileId },
    errorMessage: currentMessages().api.friends,
  });
  return friends;
}

/**
 * Asks somebody to be friends (#306, #334), and to come along in a group of yours; a friend is
 * put in it at once. A yes if they have asked you.
 */
export async function askToBeFriends(profileId: string, groupId?: string): Promise<Friend[]> {
  const { friends } = await callFunction<FriendsAnswer>("groups", {
    body: { action: "share-ask", profileId, groupId },
    errorMessage: currentMessages().api.shareAsk,
  });
  return friends;
}

/**
 * Your answer to somebody who asked; a no is never told. `groupId` is the group you were shown
 * that a yes puts you in: `joinedId` when it did, `missed` why it didn't (the group is full,
 * or you are in too many yourself, and it waits as an invitation).
 */
export async function answerFriend(
  profileId: string,
  yes: boolean,
  groupId?: string,
): Promise<FriendsAnswer & { joinedId?: string; missed?: "full" | "invited" }> {
  return await callFunction("groups", {
    body: { action: "share-answer", profileId, yes, groupId },
    errorMessage: currentMessages().api.shareAnswer,
  });
}

/** You have read that people find each other by name (#334): from now on you can be found. */
export async function beFound(): Promise<WhoAmI> {
  return await callFunction<WhoAmI>("groups", {
    body: { action: "be-found" },
    errorMessage: currentMessages().api.beFound,
  });
}

/** Whether people you don't know can find you by name (#334): the switch in Settings. */
export async function setSearchable(on: boolean): Promise<WhoAmI> {
  return await callFunction<WhoAmI>("groups", {
    body: { action: "set-searchable", on },
    errorMessage: currentMessages().api.beFound,
  });
}

/** Your own question taken back: gone for both of you, and never told. */
export async function takeBackAsk(profileId: string): Promise<Friend[]> {
  const { friends } = await callFunction<FriendsAnswer>("groups", {
    body: { action: "share-withdraw", profileId },
    errorMessage: currentMessages().api.shareWithdraw,
  });
  return friends;
}
