/**
 * Admin mode: a whole-app view for the project owner, and the few actions
 * that go with it (delete any group, remove someone from a group, delete an
 * account, re-sync a calendar account).
 *
 * Who is an admin is decided here and only here: the caller's verified login
 * (_shared/auth.ts) must be listed in the ADMIN_USER_IDS secret
 * (_shared/admin.ts). The profile page hides the admin button from everyone
 * else, but that is a convenience; this check is the actual lock. Every
 * action but `status` re-checks it, so a hand-made request gets a 403.
 *
 * `status` answers any signed-in person with a yes or no, which is how the
 * page knows whether to show the button at all.
 *
 * Even an admin sees only what support needs: names, dates, counts and sync
 * health. Never an email address, never a calendar's name or account label
 * (a Google account's label is its email), never a busy time or anything
 * about an event.
 */
import { isAdminId } from "../_shared/admin.ts";
import { usageSummary, type UsageRow } from "../_shared/ai.ts";
import { deleteAccount } from "../_shared/accounts.ts";
import { requireCaller } from "../_shared/auth.ts";
import { takeOutGone } from "../_shared/calendarWrites.ts";
import { comingPerGroup, displayNameFor } from "../_shared/groups.ts";
import { healthOf, readSyncFacts } from "../_shared/health.ts";
import { afterResponse, HttpError, requireString, serve } from "../_shared/http.ts";
import { deletePictures, groupPicturePath, pictureLinks } from "../_shared/pictures.ts";
import { apnsKeyFromEnv } from "../_shared/apns.ts";
import { wake } from "../_shared/phoneWakes.ts";
import { readPages } from "../_shared/pages.ts";
import { pushToProfile } from "../_shared/push.ts";
import { encryptionKeyFromEnv } from "../_shared/secretBox.ts";
import { type Db, supabaseAdmin } from "../_shared/supabaseAdmin.ts";
// Only the type here. The sync code itself (with ical.js and an XML parser
// behind it) is imported inside the sync actions, so the everyday calls,
// "status" above all, don't pay for loading it on a cold start.
import type { SyncTarget } from "../_shared/sync.ts";
import { APP_NAME } from "../_shared/brand.ts";

/** Auth's admin API pages users; this many per page, this many pages at most. */
const USERS_PER_PAGE = 1000;
const MAX_USER_PAGES = 10;

interface AuthUserRow {
  id: string;
  email?: string | null;
  user_metadata?: Record<string, unknown>;
  created_at: string;
  last_sign_in_at?: string | null;
}

/** Every account, from Supabase Auth. Emails are read only to derive a name. */
async function allUsers(db: Db): Promise<{ users: AuthUserRow[]; truncated: boolean }> {
  const users: AuthUserRow[] = [];
  for (let page = 1; page <= MAX_USER_PAGES; page++) {
    const { data, error } = await db.auth.admin.listUsers({ page, perPage: USERS_PER_PAGE });
    if (error) throw error;
    users.push(...(data.users as AuthUserRow[]));
    if (data.users.length < USERS_PER_PAGE) return { users, truncated: false };
  }
  return { users, truncated: true };
}

interface ConnectionRow {
  id: string;
  profile_id: string;
  provider: string;
  status: string;
  created_at: string;
  last_synced_at: string | null;
  last_sync_attempt_at: string | null;
  sync_error: string | null;
  needs_reconnect: boolean;
  wake_token: string | null;
  woken_at: string | null;
  wake_answered_at: string | null;
  calendar_sources: { count: number }[];
}

/** Everything admin mode shows, in one round trip. */
async function overview(db: Db) {
  const [
    { users, truncated },
    { rows: profiles },
    { rows: groups },
    { rows: memberRows },
    { rows: connectionRows },
    { count: busyBlocks, error: busyErr },
    { data: aiAccess, error: aiAccessErr },
  ] = await Promise.all([
    allUsers(db),
    readPages<{ id: string; display_name: string | null }>((count) =>
      db.from("profiles").select("id, display_name", count).order("id"),
    ),
    readPages<{ id: string; name: string; created_at: string; created_by: string | null }>(
      (count) =>
        db
          .from("friend_groups")
          .select("id, name, created_at, created_by", count)
          .order("created_at", { ascending: false })
          .order("id"),
    ),
    readPages<{ group_id: string; profile_id: string; joined_at: string }>((count) =>
      db
        .from("group_members")
        .select("group_id, profile_id, joined_at", count)
        .order("joined_at", { ascending: true })
        .order("group_id")
        .order("profile_id"),
    ),
    readPages<ConnectionRow>((count) =>
      db
        .from("calendar_connections")
        .select(
          "id, profile_id, provider, status, created_at, last_synced_at, last_sync_attempt_at, sync_error, needs_reconnect, wake_token, woken_at, wake_answered_at, calendar_sources(count)",
          count,
        )
        .order("created_at", { ascending: false })
        .order("id"),
    ),
    db.from("calendar_busy_cache").select("id", { count: "exact", head: true }),
    db.from("ai_access").select("profile_id, tester"),
  ]);
  if (busyErr) throw busyErr;
  // Before the migration that adds it, nobody but admins has AI: said as such.
  if (aiAccessErr) console.error("admin: couldn't read who has AI", aiAccessErr);
  type AccessRow = { profile_id: string; tester: boolean };
  const accessRows = (aiAccess ?? []) as AccessRow[];
  const testers = new Set(accessRows.filter((r) => r.tester).map((r) => r.profile_id));
  const adminIds = Deno.env.get("ADMIN_USER_IDS");

  // The name people chose shows in groups (profiles); anyone who never used
  // groups falls back to the same rule that fills profiles in the first place.
  const storedName = new Map(profiles.map((p) => [p.id, p.display_name]));
  const nameOf = new Map(users.map((u) => [u.id, storedName.get(u.id) ?? displayNameFor(u)]));
  const name = (id: string | null) =>
    id ? (nameOf.get(id) ?? "Deleted account") : "Deleted account";

  const groupsJoined = new Map<string, number>();
  for (const m of memberRows)
    groupsJoined.set(m.profile_id, (groupsJoined.get(m.profile_id) ?? 0) + 1);
  const calendarsLinked = new Map<string, number>();
  for (const c of connectionRows) {
    if (c.status === "connected")
      calendarsLinked.set(c.profile_id, (calendarsLinked.get(c.profile_id) ?? 0) + 1);
  }

  const health = healthOf(await readSyncFacts(db));
  // The AI's use per skill and its estimated cost (#111): counts, never who.
  // A failure here (the migration not yet applied) leaves it out rather than
  // the overview.
  const { data: aiRows, error: aiError } = await db.rpc("ai_usage");
  if (aiError) console.error("admin: couldn't read the AI's usage", aiError);
  const coming = await comingPerGroup(
    db,
    groups.map((g) => g.id),
  );
  const failing = connectionRows.filter(
    (c) => c.status === "connected" && (c.needs_reconnect || c.sync_error),
  ).length;

  return {
    // The same answer the uptime monitor gets from the health function.
    health,
    ai: aiError ? null : usageSummary((aiRows ?? []) as UsageRow[]),
    stats: {
      users: users.length,
      groups: (groups ?? []).length,
      connectedAccounts: connectionRows.filter((c) => c.status === "connected").length,
      failingSyncs: failing,
      busyBlocks: busyBlocks ?? 0,
    },
    groups: (groups ?? []).map(
      (g: { id: string; name: string; created_at: string; created_by: string | null }) => ({
        id: g.id,
        name: g.name,
        createdAt: g.created_at,
        createdBy: g.created_by,
        createdByName: g.created_by ? name(g.created_by) : null,
        comingEvents: coming.get(g.id) ?? 0,
        members: memberRows
          .filter((m) => m.group_id === g.id)
          .map((m) => ({
            profileId: m.profile_id,
            name: name(m.profile_id),
            joinedAt: m.joined_at,
          })),
      }),
    ),
    users: users
      .map((u) => ({
        id: u.id,
        name: name(u.id),
        createdAt: u.created_at,
        lastSignInAt: u.last_sign_in_at ?? null,
        groups: groupsJoined.get(u.id) ?? 0,
        calendars: calendarsLinked.get(u.id) ?? 0,
        // Everyone has the AI (#147); an admin can't be made a tester.
        ai: isAdminId(u.id, adminIds) ? "admin" : "allowed",
        // An AI tester: more daily calls, and what is only for testing.
        tester: isAdminId(u.id, adminIds) || testers.has(u.id),
      }))
      .sort((a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt)),
    usersTruncated: truncated,
    connections: connectionRows.map((c) => ({
      id: c.id,
      ownerId: c.profile_id,
      ownerName: name(c.profile_id),
      provider: c.provider,
      status: c.status,
      calendars: c.calendar_sources?.[0]?.count ?? 0,
      createdAt: c.created_at,
      lastSyncedAt: c.last_synced_at,
      lastSyncAttemptAt: c.last_sync_attempt_at,
      syncError: c.sync_error,
      needsReconnect: c.needs_reconnect,
      // A phone's own calendars (#309): whether it can be woken to send them, and how that went.
      ...(c.provider === "device"
        ? {
            canWake: c.wake_token !== null,
            wokenAt: c.woken_at,
            answeredAt: c.wake_answered_at,
          }
        : {}),
    })),
  };
}

serve("admin", async (req, body) => {
  const action = requireString(body, "action");
  const db = supabaseAdmin();
  const caller = await requireCaller(req, db);
  const isAdmin = isAdminId(caller.id, Deno.env.get("ADMIN_USER_IDS"));

  if (action === "status") return { isAdmin };
  if (!isAdmin) throw new HttpError(403, "Admins only.");

  switch (action) {
    case "overview":
      return await overview(db);

    // A test notification to the admin's own phones (#139), proving the
    // whole way to Apple and back works before anything real is sent.
    case "pushTest": {
      const lang = body.lang === "en" ? "en" : "da";
      return await pushToProfile(db, caller.id, {
        title: APP_NAME,
        body: lang === "en" ? "Notifications work." : "Notifikationer virker.",
        url: "/profile/settings",
      });
    }

    // The corrections of the AI people sent for review (#122), newest first:
    // what they say and never whose they are, so a mistake the AI makes for
    // everyone can become a sharper prompt and a made-up eval case.
    case "corrections": {
      const { data, error } = await db
        .from("ai_corrections")
        .select("id, kind, data, created_at")
        .order("created_at", { ascending: false })
        .limit(200);
      if (error) throw error;
      return {
        corrections: (data ?? []).map((r) => ({
          id: r.id as string,
          kind: r.kind as string,
          data: r.data as unknown,
          createdAt: r.created_at as string,
        })),
      };
    }

    // One reviewed: its lesson is in the prompt or the evals now, so it goes.
    case "correctionHandled": {
      const id = requireString(body, "id");
      const { data, error } = await db.from("ai_corrections").delete().eq("id", id).select("id");
      if (error) throw error;
      if (!data || data.length === 0) throw new HttpError(404, "That correction is already gone.");
      console.log(`admin ${caller.id} handled correction ${id}`);
      return { outcome: "handled" };
    }

    // Reports of what people wrote (#142), newest first: what was reported,
    // why and the copy kept, never who sent it. The group id lets the admin
    // delete the group from the report.
    case "reports": {
      const { data, error } = await db
        .from("content_reports")
        .select("id, kind, reason, note, content, group_id, created_at")
        .order("created_at", { ascending: false })
        .limit(200);
      if (error) throw error;
      // A reported member's or group's picture (#187, #188), linked for the admin to see.
      const pathOf = (content: unknown) => {
        const c = content as { avatarPath?: string | null; picturePath?: string | null };
        return c.avatarPath ?? c.picturePath ?? null;
      };
      const pictures = await pictureLinks(
        db,
        (data ?? []).map((r) => pathOf(r.content)),
      );
      return {
        reports: (data ?? []).map((r) => ({
          id: r.id as string,
          kind: r.kind as string,
          reason: r.reason as string,
          note: (r.note as string | null) ?? null,
          content: r.content as Record<string, unknown>,
          pictureUrl: pictures.get(pathOf(r.content) ?? "") ?? null,
          groupId: (r.group_id as string | null) ?? null,
          createdAt: r.created_at as string,
        })),
      };
    }

    // One dealt with (or nothing to do): it goes.
    case "reportHandled": {
      const id = requireString(body, "id");
      const { data, error } = await db.from("content_reports").delete().eq("id", id).select("id");
      if (error) throw error;
      if (!data || data.length === 0) throw new HttpError(404, "That report is already gone.");
      console.log(`admin ${caller.id} handled report ${id}`);
      return { outcome: "handled" };
    }

    // A reported profile picture taken down (#187): the person keeps the
    // account and can pick another.
    case "removeAvatar": {
      const memberId = requireString(body, "memberId");
      const { data, error } = await db
        .from("profiles")
        .select("avatar_path")
        .eq("id", memberId)
        .maybeSingle();
      if (error) throw error;
      const path = (data?.avatar_path as string | null | undefined) ?? null;
      if (path) {
        const { error: updErr } = await db
          .from("profiles")
          .update({ avatar_path: null })
          .eq("id", memberId);
        if (updErr) throw updErr;
        await deletePictures(db, [path]);
      }
      console.log(`admin ${caller.id} removed the picture of ${memberId}`);
      return { outcome: "removed" };
    }

    // A reported group picture taken down (#188): the group keeps going.
    case "removeGroupPicture": {
      const groupId = requireString(body, "groupId");
      const path = await groupPicturePath(db, groupId);
      if (path) {
        const { error } = await db
          .from("friend_groups")
          .update({ picture_path: null, picture_by: null, picture_at: null })
          .eq("id", groupId);
        if (error) throw error;
        await deletePictures(db, [path]);
      }
      console.log(`admin ${caller.id} removed the picture of group ${groupId}`);
      return { outcome: "removed" };
    }

    case "deleteGroup": {
      const groupId = requireString(body, "groupId");
      // Members and invites cascade off the group (friend_groups migration);
      // its picture (#188) is a file they can't reach.
      const picture = await groupPicturePath(db, groupId);
      // Its coming events are cancelled for everyone, who are told (#320).
      const { data: existed, error } = await db.rpc("delete_friend_group", {
        p_group_id: groupId,
      });
      if (error) throw error;
      if (!existed) throw new HttpError(404, "That group no longer exists.");
      afterResponse("calendar writes after deleting a group", () => takeOutGone(db));
      await deletePictures(db, [picture]);
      console.log(`admin ${caller.id} deleted group ${groupId}`);
      return { outcome: "deleted" };
    }

    case "removeMember": {
      const groupId = requireString(body, "groupId");
      const profileId = requireString(body, "profileId");
      // The same transaction as leaving, so removing the last member deletes
      // the group rather than leaving an empty one nobody can reach.
      const picture = await groupPicturePath(db, groupId);
      const { data: outcome, error } = await db.rpc("leave_friend_group", {
        p_group_id: groupId,
        p_profile_id: profileId,
      });
      if (error) throw error;
      if (outcome === "not_a_member") throw new HttpError(404, "They are not in that group.");
      if (outcome === "group_deleted") {
        afterResponse("calendar writes after deleting a group", () => takeOutGone(db));
        await deletePictures(db, [picture]);
      }
      console.log(`admin ${caller.id} removed ${profileId} from group ${groupId}: ${outcome}`);
      return { outcome };
    }

    case "deleteUser": {
      const profileId = requireString(body, "profileId");
      // Deleting yourself from here would be an accident, never the intent.
      if (profileId === caller.id) {
        throw new HttpError(400, "You can't delete your own account from admin mode.");
      }
      const { data: found, error } = await db.auth.admin.getUserById(profileId);
      if (error || !found.user) throw new HttpError(404, "That account no longer exists.");

      // The same as someone deleting their own account (_shared/accounts.ts).
      const { leftGroups, deletedGroups } = await deleteAccount(db, profileId);
      console.log(
        `admin ${caller.id} deleted user ${profileId}; left ${leftGroups} groups, ${deletedGroups} deleted as empty`,
      );
      return { outcome: "deleted", leftGroups, deletedGroups };
    }

    case "setAiTester": {
      // Mark someone as an AI tester, or not: more daily calls, the AI without
      // the yes, and what is only for testing. Admins always are.
      const profileId = requireString(body, "profileId");
      if (typeof body.allowed !== "boolean")
        throw new HttpError(400, "allowed must be true or false");
      if (isAdminId(profileId, Deno.env.get("ADMIN_USER_IDS"))) {
        throw new HttpError(400, "Admins always have AI.");
      }
      const { error } = await db
        .from("ai_access")
        .upsert({ profile_id: profileId, tester: body.allowed }, { onConflict: "profile_id" });
      if (error) throw error;
      console.log(
        `admin ${caller.id} made ${profileId} ${body.allowed ? "an" : "no longer an"} AI tester`,
      );
      return { tester: body.allowed };
    }

    // Every phone whose calendars haven't come in for a quarter, as when somebody plans, woken
    // (#309): nothing is shown on it. Whether each answers is in the overview a moment later. Those that can't be
    // woken yet have an app from before it could.
    case "wakePhones": {
      const before = new Date(Date.now() - 15 * 60_000).toISOString();
      const { rows: old } = await readPages<{
        id: string;
        wake_token: string | null;
        wake_environment: "production" | "sandbox" | null;
      }>((count) =>
        db
          .from("calendar_connections")
          .select("id, wake_token, wake_environment", count)
          .eq("provider", "device")
          .eq("status", "connected")
          .lt("last_synced_at", before)
          .order("id"),
      );
      const phones = old.flatMap((c) =>
        c.wake_token ? [{ id: c.id, token: c.wake_token, environment: c.wake_environment }] : [],
      );
      if (phones.length > 0) {
        const { error: markErr } = await db
          .from("calendar_connections")
          .update({ woken_at: new Date().toISOString() })
          .eq("provider", "device")
          .eq("status", "connected")
          .lt("last_synced_at", before)
          .not("wake_token", "is", null);
        if (markErr) throw markErr;
      }
      const woken = phones.length > 0 ? await wake(db, phones, apnsKeyFromEnv()) : 0;
      console.log(`admin ${caller.id} woke ${woken} of ${old.length} phones`);
      return { woken, refused: phones.length - woken, cannot: old.length - phones.length };
    }

    case "syncConnection": {
      const connectionId = requireString(body, "connectionId");
      const { data: target, error } = await db
        .from("calendar_connections")
        .select("id, provider, status")
        .eq("id", connectionId)
        .maybeSingle();
      if (error) throw error;
      if (!target) throw new HttpError(404, "That account no longer exists.");
      if (target.status !== "connected") throw new HttpError(400, "That account isn't connected.");
      const key = encryptionKeyFromEnv();
      console.log(`admin ${caller.id} re-synced connection ${connectionId}`);
      const { syncConnection } = await import("../_shared/sync.ts");
      // Never throws; the outcome is recorded on the connection either way.
      return await syncConnection(db, target as SyncTarget, key);
    }

    case "syncUser": {
      // Every connected account of one person, like their own "Sync now"
      // but without its cooldown: an admin asking means now.
      const profileId = requireString(body, "userId");
      const { data: targets, error } = await db
        .from("calendar_connections")
        .select("id, provider")
        .eq("profile_id", profileId)
        .eq("status", "connected")
        .neq("provider", "device");
      if (error) throw error;
      const key = encryptionKeyFromEnv();
      const { syncConnection } = await import("../_shared/sync.ts");
      let synced = 0;
      let failed = 0;
      let busyBlocks = 0;
      // One at a time, as the person's own sync does: a handful of
      // accounts, and parallel calls only risk a provider's rate limit.
      for (const target of targets as SyncTarget[]) {
        const outcome = await syncConnection(db, target, key);
        if (outcome.ok) {
          synced++;
          busyBlocks += outcome.busyBlocks;
        } else failed++;
      }
      console.log(`admin ${caller.id} re-synced user ${profileId}: ${synced} ok, ${failed} failed`);
      return { synced, failed, busyBlocks };
    }

    default:
      throw new HttpError(400, `Unknown action "${action}"`);
  }
});
