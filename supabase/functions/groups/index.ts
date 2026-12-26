/**
 * Friend groups: making one, inviting people, joining, leaving, deleting one
 * you made, and reading back the members with their busy times.
 *
 * One function rather than six, because every action is the same shape
 * underneath: work out who is calling, check they belong to the group, touch
 * two tables. Six near-identical files would be six things to deploy and keep
 * in step. The action is picked by the `action` field of the POST body.
 *
 * Identity always comes from the caller's verified login (_shared/auth.ts).
 * Nothing about who you are is ever read from the request, so being handed a
 * group id or an invite token gets you no further than being a member does.
 *
 * `preview` is the one action that works signed out: someone following an
 * invite link needs to see what they are joining before they sign in. It
 * reveals only the group's name, what it is for, how many people are in it
 * and who made the link (#211), to whoever already holds the link they were
 * sent.
 *
 * What members learn about each other is deliberately narrow: a display name
 * and busy time ranges. Never an email address, never a calendar's name,
 * never an event title (none are stored anywhere, see the calendar tables).
 *
 * Invitations (invite-members, invitations, accept-invitation,
 * decline-invitation) bring people in from inside Casy: someone you share a
 * group with, or the exact email of an account. Joining always takes the
 * invited person's own yes, and an email never reveals whether it matched.
 *
 * Report and block (#142, _shared/safety.ts): `report` files a report of a
 * group, an event in it or a member, `block`/`unblock` stop or allow one
 * person's invitations, `blocked` lists who you blocked.
 *
 * `find-people` finds anyone by name (#334), a few at a time and never by an email
 * address; `be-found` is the caller's having been told that others can find them,
 * and `set-searchable` their switch for it.
 *
 * Being friends (#306, #334): `share-ask`, `share-answer`, `share-withdraw` (your own
 * question taken back) and `share-stop`, one yes
 * between two people, which a group can come along with. Friends are put in a group at
 * once (`invite-members`), and told. `busy` in a plan with friends answers only for those
 * who share with the caller.
 *
 * `refresh` syncs the members' calendars that are more than a few minutes
 * old, while someone plans for the group, so the search doesn't offer a time
 * filled since the hourly sync (_shared/groupRefresh.ts).
 */
import { isTimeZoneName } from "../_shared/events.ts";
import { requireCaller } from "../_shared/auth.ts";
import { takeOutGone } from "../_shared/calendarWrites.ts";
import { groupForFriends, readPicked, refuseHidden } from "./planWith.ts";
import { langOf } from "../_shared/i18n.ts";
import {
  addFriendByLink,
  listFriends,
  makeFriendLink,
  previewFriendLink,
  removeFriend,
} from "./friends.ts";
import { beFound, findPeople, setSearchable } from "./findPeople.ts";
import {
  answerShare,
  askToShare,
  countedFor,
  stopSharing,
  withdrawAsk,
} from "../_shared/calendarShares.ts";
import { allowedFrontends, inviteFrontend } from "../_shared/frontend.ts";
import { claimStaleConnections, freshForMs, refreshTargets } from "../_shared/groupRefresh.ts";
import { wakePhones } from "../_shared/phoneWakes.ts";
import {
  cleanDisplayName,
  cleanGroupName,
  displayNameFor,
  INVITE_LIFETIME_MS,
  inviteUrl,
  isMember,
  newInviteToken,
  readInvitees,
  requireMember,
  cleanGroupDescription,
} from "../_shared/groups.ts";
import { afterResponse, HttpError, readRange, requireString, serve } from "../_shared/http.ts";
import {
  blockPerson,
  alertAboutReport,
  fileReport,
  listBlocked,
  readReport,
  unblockPerson,
} from "../_shared/safety.ts";
import { calendarStatus } from "../_shared/calendarStatus.ts";
import { refuseBlockedWords } from "../_shared/contentFilter.ts";
import { encryptionKeyFromEnv, lookupHash } from "../_shared/secretBox.ts";
import { deletePictures, groupPicturePath, pictureLinks } from "../_shared/pictures.ts";
import { type Db, supabaseAdmin } from "../_shared/supabaseAdmin.ts";
import { syncConnection } from "../_shared/sync.ts";
import { hasName, rememberName, membersAsMember, listGroups, whoAmI } from "./members.ts";
import {
  resolveInvitees,
  sendInvites,
  listInvitations,
  findInvite,
  namedInviter,
  rememberLeft,
} from "./invitations.ts";
import { readPlan } from "../_shared/eventReads.ts";
import { groupBusy } from "./busy.ts";

/**
 * Everyone's busy blocks in a group, for a window, grouped by person.
 *
 * Only the time ranges cross over: which calendar a block came from, and what
 * that calendar is called, stay with their owner. So a member sees when you
 * are busy, never that it was "Work" or "Dentist".
 */
serve("groups", async (req, body) => {
  const action = requireString(body, "action");
  const db = supabaseAdmin();

  // Previewing an invite is the one thing that happens before signing in:
  // the link itself is the only thing proving you were meant to see it.
  if (action === "preview") {
    const { groupId, groupName, groupDescription, groupPicture, madeBy } = await findInvite(
      db,
      body.token,
    );
    const [members, maker] = await Promise.all([
      db
        .from("group_members")
        .select("profile_id", { count: "exact", head: true })
        .eq("group_id", groupId),
      madeBy
        ? db.from("profiles").select("display_name, avatar_path").eq("id", madeBy).maybeSingle()
        : { data: null, error: null },
    ]);
    if (members.error) throw members.error;
    if (maker.error) throw maker.error;
    // The group's picture, else the maker's (#224).
    const picture = groupPicture ?? maker.data?.avatar_path;
    return {
      group: {
        pictureUrl: (await pictureLinks(db, [picture])).get(picture ?? "") ?? null,
        id: groupId,
        name: groupName,
        description: groupDescription,
        memberCount: members.count ?? 0,
        invitedBy: namedInviter(maker.data?.display_name),
      },
    };
  }

  // A friend link's page, also before signing in (#226).
  if (action === "preview-friend") return await previewFriendLink(db, body.token);

  const caller = await requireCaller(req, db);

  // Asked every few seconds by every open page, so it does nothing else: no
  // name saved, one read-only query (live_pulse in the live_pulse migration).
  if (action === "pulse") {
    const { data, error } = await db.rpc("live_pulse", { p_profile_id: caller.id });
    if (error) throw error;
    return { pulse: data as string };
  }

  const profileId = caller.id;
  const callerName = displayNameFor(caller);
  const lang = langOf(req);
  // Saved in the background: nothing below waits on it, since the caller's
  // own name is taken straight from their login wherever it is shown. The
  // worst a failure does is leave a slightly stale name.
  afterResponse("remember_login_name", () => rememberName(db, caller));
  // Hidden groups (#285) only for an app that knows them: never the website's
  // or an older app's lists, where they would show as groups.
  const withHidden = body.withHidden === true;
  const list = async () => ({
    groups: await listGroups(db, profileId, callerName, lang, withHidden),
  });

  switch (action) {
    case "list":
      return await list();

    case "whoami":
      return await whoAmI(db, caller, lang);

    // Everything a page asks for as it opens, in one call (#158): who you are,
    // your groups, your invitations, your calendar accounts and the live pulse, worked out side by
    // side. Each is also its own action, for asking again later.
    case "start": {
      const [whoami, groups, invitations, connections, pulse] = await Promise.all([
        whoAmI(db, caller, lang),
        listGroups(db, profileId, callerName, lang, withHidden),
        listInvitations(db, profileId),
        calendarStatus(db, profileId),
        db.rpc("live_pulse", { p_profile_id: profileId }).then(({ data, error }) => {
          if (error) throw error;
          return data as string;
        }),
      ]);
      return { whoami, groups, invitations, connections, pulse };
    }

    case "set-name": {
      const name = cleanDisplayName(body.name);
      if (!name) throw new HttpError(400, "Give yourself a name.");
      refuseBlockedWords(name);
      const { error } = await db.from("profiles").upsert(
        {
          id: profileId,
          display_name: name,
          name_is_custom: true,
          updated_at: new Date().toISOString(),
        },
        { onConflict: "id" },
      );
      if (error) throw error;
      return { name };
    }

    case "create": {
      const name = cleanGroupName(body.name);
      if (!name) throw new HttpError(400, "Give the group a name.");
      // Limits and lookups first: a refused invitation makes no group.
      const invitees = await resolveInvitees(
        db,
        profileId,
        readInvitees(body),
        await hasName(db, caller),
        null,
      );
      const description = cleanGroupDescription(body.description);
      refuseBlockedWords(name, description);
      const { data: group, error: groupErr } = await db
        .from("friend_groups")
        .insert({ name, description, created_by: profileId })
        .select("id")
        .single();
      if (groupErr) throw groupErr;

      // The creator is simply its first member; nothing else marks them out.
      const { error: memberErr } = await db
        .from("group_members")
        .insert({ group_id: group.id, profile_id: profileId });
      if (memberErr) {
        // The limit trigger refused, so undo the group rather than leave one
        // nobody is in.
        await db.from("friend_groups").delete().eq("id", group.id);
        throw new HttpError(400, memberErr.message);
      }
      await sendInvites(db, group.id, profileId, invitees);
      return { ...(await list()), createdId: group.id };
    }

    // Planlæg with friends picked one by one (#285): their hidden group.
    case "plan-with": {
      const picked = readPicked(body.profileIds, profileId);
      if (!picked) throw new HttpError(400, "Pick the friends to plan with.");
      const groupId = await groupForFriends(db, profileId, callerName, picked, lang);
      return {
        groups: await listGroups(db, profileId, callerName, lang, true),
        groupId,
      };
    }

    case "invite-members": {
      const groupId = requireString(body, "groupId");
      // Any member may invite, as with links.
      await requireMember(db, groupId, profileId);
      await refuseHidden(db, groupId);
      await sendInvites(
        db,
        groupId,
        profileId,
        await resolveInvitees(
          db,
          profileId,
          readInvitees(body),
          await hasName(db, caller),
          groupId,
        ),
      );
      return await list();
    }

    case "invitations":
      return { invitations: await listInvitations(db, profileId) };

    case "accept-invitation": {
      const groupId = requireString(body, "groupId");
      const { data: outcome, error } = await db.rpc("accept_group_invitation", {
        p_group_id: groupId,
        p_profile_id: profileId,
      });
      // The member limits trigger refused (group full, or 20 groups already).
      if (error) throw new HttpError(400, error.message);
      if (outcome === "not_invited") {
        throw new HttpError(404, "That invitation is no longer open.");
      }
      return {
        ...(await list()),
        invitations: await listInvitations(db, profileId),
        joinedId: groupId,
      };
    }

    case "decline-invitation": {
      const groupId = requireString(body, "groupId");
      // Kept as declined, which stops new invitations to this group until
      // the nightly cleanup deletes it, 6 months after it was sent
      // (cleanup_old_data); the inviter is not told (their list shows the
      // person as invited still).
      const { error } = await db
        .from("group_invitations")
        .update({ status: "declined" })
        .eq("group_id", groupId)
        .eq("profile_id", profileId)
        .eq("status", "pending");
      if (error) throw error;
      return { invitations: await listInvitations(db, profileId) };
    }

    case "report": {
      const report = readReport(body);
      await fileReport(db, profileId, report);
      afterResponse("report alert", () => alertAboutReport(db, report));
      return { reported: true };
    }

    case "block":
      await blockPerson(db, profileId, body);
      return {
        blocked: await listBlocked(db, profileId),
        invitations: await listInvitations(db, profileId),
      };

    case "unblock":
      await unblockPerson(db, profileId, requireString(body, "profileId"));
      return { blocked: await listBlocked(db, profileId) };

    case "blocked":
      return { blocked: await listBlocked(db, profileId) };

    // People you have shared a group with (#222), to invite again.
    case "friends":
      return { friends: await listFriends(db, profileId, lang) };

    // Anyone, by their name (#334), to ask them to be friends.
    case "find-people":
      return { people: await findPeople(db, profileId, body.query) };

    // They have read that others can find them by name; before this nobody new could.
    case "be-found":
      // A new account's row may not be there yet.
      await rememberName(db, caller);
      await beFound(db, profileId);
      return await whoAmI(db, caller, lang);

    // The switch in Settings: whether people they don't know can find them.
    case "set-searchable":
      if (typeof body.on !== "boolean") throw new HttpError(400, "Say on or off.");
      await rememberName(db, caller);
      await setSearchable(db, profileId, body.on);
      return await whoAmI(db, caller, lang);

    case "remove-friend":
      await removeFriend(db, profileId, requireString(body, "profileId"));
      return { friends: await listFriends(db, profileId, lang) };

    // Asking someone to be friends (#306, #334, _shared/calendarShares.ts), and to come
    // along in a group you are in.
    case "share-ask": {
      const groupId = body.groupId == null ? null : requireString(body, "groupId");
      if (groupId) {
        await requireMember(db, groupId, profileId);
        await refuseHidden(db, groupId);
      }
      await askToShare(db, profileId, friendIn(body, profileId), {
        groupId,
        named: await hasName(db, caller),
      });
      return { friends: await listFriends(db, profileId, lang) };
    }

    case "share-answer": {
      if (typeof body.yes !== "boolean") throw new HttpError(400, "Say yes or no.");
      const joined = await answerShare(
        db,
        profileId,
        friendIn(body, profileId),
        body.yes,
        typeof body.groupId === "string" ? body.groupId : null,
      );
      return {
        friends: await listFriends(db, profileId, lang),
        // The group they are in now, to open, or why they aren't.
        ...joined,
      };
    }

    // Your own question taken back; they may have said yes to it just now.
    case "share-withdraw":
      if (!(await withdrawAsk(db, profileId, friendIn(body, profileId)))) {
        throw new HttpError(404, "That question is no longer open.");
      }
      return { friends: await listFriends(db, profileId, lang) };

    case "share-stop":
      await stopSharing(db, profileId, friendIn(body, profileId));
      return { friends: await listFriends(db, profileId, lang) };

    case "rename": {
      const groupId = requireString(body, "groupId");
      const name = cleanGroupName(body.name);
      if (!name) throw new HttpError(400, "Give the group a name.");
      refuseBlockedWords(name);
      // Any member may rename, the same as inviting: it is a shared label
      // for the group, not something only its creator should control.
      await requireMember(db, groupId, profileId);
      await refuseHidden(db, groupId);
      const { error } = await db.from("friend_groups").update({ name }).eq("id", groupId);
      if (error) throw error;
      return await list();
    }

    // What the group is for (#152): any member may change it, as with its
    // name; empty removes it.
    case "describe": {
      const groupId = requireString(body, "groupId");
      const description = cleanGroupDescription(body.description);
      refuseBlockedWords(description);
      await requireMember(db, groupId, profileId);
      await refuseHidden(db, groupId);
      const { error } = await db.from("friend_groups").update({ description }).eq("id", groupId);
      if (error) throw error;
      return await list();
    }

    // The group's home time zone (#94): any member may change it, as its name.
    case "set-time-zone": {
      const groupId = requireString(body, "groupId");
      const zone = requireString(body, "timeZone");
      if (!isTimeZoneName(zone) || !knownZone(zone)) throw new HttpError(400, "Unknown time zone.");
      await requireMember(db, groupId, profileId);
      const { error } = await db
        .from("friend_groups")
        .update({ time_zone: zone })
        .eq("id", groupId);
      if (error) throw error;
      return await list();
    }

    // Blind date (#311; Tid til hinanden's switch, #171): whether you are asked in
    // this group. Yours alone: nobody else sees it.
    case "set-prime-dates": {
      const groupId = requireString(body, "groupId");
      if (typeof body.on !== "boolean") throw new HttpError(400, "Say on or off.");
      await requireMember(db, groupId, profileId);
      const { error } = await db
        .from("group_members")
        .update({ prime_dates: body.on })
        .eq("group_id", groupId)
        .eq("profile_id", profileId);
      if (error) throw error;
      if (!body.on) {
        // Off a question that is open too, with whatever they answered.
        const { error: askedErr } = await db
          .from("blind_date_people")
          .delete()
          .eq("group_id", groupId)
          .eq("profile_id", profileId);
        if (askedErr) throw askedErr;
      }
      return await list();
    }

    case "invite": {
      const groupId = requireString(body, "groupId");
      // Any member may invite, which was a deliberate choice: asking the
      // group's creator to hand out every link is a bottleneck, not a
      // safeguard.
      await requireMember(db, groupId, profileId);
      await refuseHidden(db, groupId);

      // A new link every time this is pressed, and every unexpired link for
      // the group keeps working. That falls out of storing only a
      // fingerprint: nothing can turn a stored hash back into a link, so an
      // earlier one can't be handed out again, and replacing it would
      // quietly break the link already sent to someone else.
      //
      // Old links are left to expire on their own. Each is reusable by any
      // number of people for its seven days, so this is a handful of rows
      // per group, not a stream of them.
      const token = newInviteToken();
      const expiresAt = new Date(Date.now() + INVITE_LIFETIME_MS).toISOString();
      const { error } = await db.from("group_invites").insert({
        group_id: groupId,
        token_hash: await lookupHash(token, encryptionKeyFromEnv()),
        created_by: profileId,
        expires_at: expiresAt,
      });
      if (error) throw error;
      // The app says so itself (`app: true`): see inviteFrontend.
      const origin = inviteFrontend(
        req.headers.get("Origin"),
        body.app === true,
        allowedFrontends(),
      );
      return { url: inviteUrl(origin, token), expiresAt };
    }

    case "friend-link":
      return await makeFriendLink(
        db,
        profileId,
        // The app says so itself (`app: true`): see inviteFrontend.
        inviteFrontend(req.headers.get("Origin"), body.app === true, allowedFrontends()),
        body.share === true,
      );

    case "add-friend":
      await addFriendByLink(db, profileId, body.token, body.share === true);
      return { friends: await listFriends(db, profileId, lang) };

    case "join": {
      const { groupId } = await findInvite(db, body.token);
      // Already in it: nothing to do, rather than failing on the primary key
      // (or on the member limit, if the group is full with them in it).
      if (!(await isMember(db, groupId, profileId))) {
        const { error } = await db
          .from("group_members")
          .insert({ group_id: groupId, profile_id: profileId });
        if (error) throw new HttpError(400, error.message);
      }
      // In now, so any invitation to this group (open or declined) is done with.
      const { error: clearErr } = await db
        .from("group_invitations")
        .delete()
        .eq("group_id", groupId)
        .eq("profile_id", profileId);
      if (clearErr) throw clearErr;
      return { ...(await list()), joinedId: groupId };
    }

    case "leave": {
      const groupId = requireString(body, "groupId");
      // The database decides whether that was the last member, and deletes
      // the group with them if so (leave_friend_group, one transaction).
      const picture = await groupPicturePath(db, groupId);
      // Before leaving, so nobody can add them back in between.
      await requireMember(db, groupId, profileId);
      await rememberLeft(db, groupId, profileId);
      const { data: outcome, error } = await db.rpc("leave_friend_group", {
        p_group_id: groupId,
        p_profile_id: profileId,
      });
      if (error) throw error;
      if (outcome === "not_a_member") throw new HttpError(403, "You are not in that group.");
      // The group went with its last member: its picture too (#188).
      if (outcome === "group_deleted") {
        afterResponse("calendar writes after deleting a group", () => takeOutGone(db));
        await deletePictures(db, [picture]);
      }
      return { ...(await list()), outcome };
    }

    case "delete": {
      const groupId = requireString(body, "groupId");
      // Only the person who made the group may delete it outright: the one
      // power `created_by` actually grants. Everyone else's way out is
      // "leave", which only removes themself.
      const { data: group, error: groupErr } = await db
        .from("friend_groups")
        .select("created_by")
        .eq("id", groupId)
        .maybeSingle();
      if (groupErr) throw groupErr;
      if (!group) throw new HttpError(404, "That group no longer exists.");
      if (group.created_by !== profileId) {
        throw new HttpError(403, "Only the person who made this group can delete it.");
      }
      // Its members and links go with it (the friend_groups migration's
      // foreign keys); its picture (#188) is a file they can't reach. Its
      // coming events are cancelled for everyone, who are told (#320).
      const picture = await groupPicturePath(db, groupId);
      const { error } = await db.rpc("delete_friend_group", {
        p_group_id: groupId,
        p_by: profileId,
      });
      if (error) throw error;
      afterResponse("calendar writes after deleting a group", () => takeOutGone(db));
      await deletePictures(db, [picture]);
      return { ...(await list()), outcome: "deleted" };
    }

    case "busy": {
      const { from, to } = readRange(body.from, body.to);
      const { groupId, memberIds } = await whoseTime(db, body, profileId);
      // What is being planned (#295), for the rules that ask; an older app and the
      // website don't say, and then such a rule takes nothing away.
      return await groupBusy(db, groupId, memberIds, from, to, {
        by: profileId,
        plan: readPlan(body.plan),
        seenBy: profileId,
        maybe: body.maybe === true,
      });
    }

    // Someone is planning for this group: sync the members' calendars that
    // haven't been for `freshForSeconds` (one to ten minutes), so the search
    // uses busy times minutes old rather than up to an hour
    // (_shared/groupRefresh.ts). Answers by a
    // deadline; slower syncs finish after it. Says nothing about whose.
    case "refresh": {
      const asked = await whoseTime(db, body, profileId);
      const memberIds = await countedFor(db, profileId, asked.groupId, asked.memberIds);
      const key = encryptionKeyFromEnv();
      const due = await claimStaleConnections(db, memberIds, freshForMs(body.freshForSeconds));
      const [{ complete, synced, rest }, woken] = await Promise.all([
        refreshTargets(due, (target) => syncConnection(db, target, key)),
        // Only a phone can read its own calendars: those not sent lately are woken (#309).
        wakePhones(db, memberIds),
      ]);
      if (!complete) afterResponse("group refresh", () => rest);
      // A phone answers in its own time: something is still on its way, so look again.
      return { complete: complete && woken === 0, synced: synced || woken > 0 };
    }

    default:
      throw new HttpError(400, `Unknown action "${action}"`);
  }
});

/**
 * Whose time `busy` and `refresh` are about: a group's members, or you and the people
 * picked in the shared calendar (#306, `profileIds`), who needn't share a group. Being
 * asked about says nothing: countedFor and visibleTo decide whose is read.
 */
async function whoseTime(
  db: Db,
  body: Record<string, unknown>,
  profileId: string,
): Promise<{ groupId: string | null; memberIds: string[] }> {
  if (body.profileIds !== undefined) {
    const picked = readPicked(body.profileIds, profileId);
    if (!picked) throw new HttpError(400, "Pick the friends to plan with.");
    return { groupId: null, memberIds: [profileId, ...picked] };
  }
  const groupId = requireString(body, "groupId");
  return { groupId, memberIds: await membersAsMember(db, groupId, profileId) };
}

/** The friend an action is about: somebody's id, and never your own. */
function friendIn(body: Record<string, unknown>, profileId: string): string {
  const picked = readPicked([body.profileId], profileId);
  if (!picked) throw new HttpError(400, "You can only share calendars with your friends.");
  return picked[0];
}

/** A zone the runtime knows, so every date it is used for can be worked out. */
function knownZone(zone: string): boolean {
  try {
    new Intl.DateTimeFormat("en", { timeZone: zone });
    return true;
  } catch {
    return false;
  }
}
