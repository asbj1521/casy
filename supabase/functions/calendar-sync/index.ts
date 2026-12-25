/**
 * Refresh connected calendars' busy times (see _shared/sync.ts).
 *
 * Two callers, told apart by how they prove who they are:
 *
 *  - The scheduler (pg_cron, every 15 minutes, #235) sends the shared secret
 *    in `x-sync-secret`, and what it wants as `scope` (#322): "accounts" syncs
 *    ten of the accounts due, least recently tried first, and is sent once per
 *    ten (_shared/scheduledSync.ts); "after" does the work that waits for the
 *    syncs (afterSyncs below), in a call of its own so nothing a sync does can
 *    stop it. Both continue in the background after a quick 202, because the
 *    scheduler doesn't wait for, or need, the result.
 *
 *  - The profile page's "Sync now" button sends the signed-in person's login
 *    and gets their own accounts synced, waiting for the result. An account
 *    tried in the last minute is skipped, so the button can't be used to
 *    hammer the providers.
 *
 * "after" and the button also catch up on calendar writes (_shared/calendarWrites.ts): agreed
 * events that should be in someone's primary calendar but aren't yet (a
 * failed try, or an event completed by someone leaving its group), and
 * cancelled ones still to be taken out.
 */
import { requireCaller } from "../_shared/auth.ts";
import { catchUpWrites } from "../_shared/calendarWrites.ts";
import { watchSeries } from "./series.ts";
import { forgetPastStates } from "./states.ts";
import { afterResponse, HttpError, json, serve } from "../_shared/http.ts";
import { claimDue, syncAll } from "../_shared/scheduledSync.ts";
import { encryptionKeyFromEnv } from "../_shared/secretBox.ts";
import { type Db, supabaseAdmin } from "../_shared/supabaseAdmin.ts";
import { syncConnection, type SyncOutcome, type SyncTarget } from "../_shared/sync.ts";

/** "Sync now" leaves an account alone if it was tried this recently. */
const MANUAL_COOLDOWN_MS = 60_000;
/** How long "Sync now" gives the calendar writes, after its answer has gone. */
const MANUAL_WRITES_BUDGET_MS = 30_000;
/** How long the scheduler's call gives them; the runtime's own limit is higher. */
const SCHEDULED_WRITES_BUDGET_MS = 100_000;

/** Compare secrets without leaking, through timing, how much of a guess was right. */
function sameSecret(a: string, b: string): boolean {
  const x = new TextEncoder().encode(a);
  const y = new TextEncoder().encode(b);
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  return diff === 0;
}

serve("calendar-sync", async (req, body) => {
  const key = encryptionKeyFromEnv();
  const db = supabaseAdmin();

  // --- The scheduler ---------------------------------------------------------
  const presented = req.headers.get("x-sync-secret");
  if (presented !== null) {
    const expected = Deno.env.get("CALENDAR_SYNC_SECRET");
    if (!expected || !sameSecret(presented, expected)) throw new HttpError(401, "Not allowed");
    if (body.scope === "after") {
      afterResponse("the work after the syncs", () => afterSyncs(db, key));
      return json({ queued: 0 }, 202);
    }
    const targets = await claimDue(db);
    afterResponse("scheduled sync", async () => {
      const { ok, failed } = await syncAll(targets, (target) => syncConnection(db, target, key));
      console.log(`scheduled sync: ${ok} ok, ${failed} failed`);
    });
    return json({ queued: targets.length }, 202);
  }

  // --- A signed-in person's "Sync now" ---------------------------------------
  const { id: profileId } = await requireCaller(req, db);
  const { data, error } = await db
    .from("calendar_connections")
    .select("id, provider, last_sync_attempt_at")
    .eq("profile_id", profileId)
    .eq("status", "connected")
    // The app syncs the phone's calendars itself, before calling this.
    .neq("provider", "device");
  if (error) throw error;
  const cutoff = Date.now() - MANUAL_COOLDOWN_MS;
  const due = data.filter(
    (c) => !c.last_sync_attempt_at || Date.parse(c.last_sync_attempt_at) < cutoff,
  ) as SyncTarget[];

  // One at a time: a person has a handful of accounts, and running them in
  // parallel would only risk tripping a provider's rate limit.
  const results: SyncOutcome[] = [];
  for (const target of due) results.push(await syncConnection(db, target, key));
  afterResponse("calendar writes after Sync now", () =>
    catchUpWrites(db, key, { profileId }, MANUAL_WRITES_BUDGET_MS),
  );
  return { results, skipped: data.length - due.length };
});

/** What the scheduler does besides the syncs. Each part's failure only waits for the next run. */
async function afterSyncs(db: Db, key: string): Promise<void> {
  // Votes past their deadline nobody has looked at since (#74): decided here,
  // so their calendar entries go in below.
  const { error } = await db.rpc("decide_due_votes", { p_profile_id: null });
  if (error) console.error("deciding due votes failed", error);
  // Weekly meetings (#94): each one's coming weeks against the fresh busy times.
  try {
    const looked = await watchSeries(db);
    if (looked > 0) console.log(`weekly series: ${looked} checked`);
  } catch (err) {
    console.error("checking weekly series failed", err);
  }
  // The days of people's states that have passed (#293) are deleted.
  try {
    await forgetPastStates(db);
  } catch (err) {
    console.error("forgetting past states failed", err);
  }
  await catchUpWrites(db, key, {}, SCHEDULED_WRITES_BUDGET_MS);
}
