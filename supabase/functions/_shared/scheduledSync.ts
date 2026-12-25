/**
 * The scheduler's share of the calendar sync (#235, #322): every 15 minutes
 * one small call per 10 accounts due (calendar_sync_kick in the database), so
 * none comes near an Edge Function's two seconds of processor time. Accounts
 * are claimed as they are picked, so one that kills its call can't stay first
 * in line, and two calls never take the same one.
 */
import { runPooled } from "./groupRefresh.ts";
import type { Db } from "./supabaseAdmin.ts";
import type { SyncOutcome, SyncTarget } from "./sync.ts";

/** Accounts per call. calendar_sync_kick counts with the same number, and the 55 minutes below. */
export const SCHEDULED_BATCH = 10;
/** How many accounts sync at once. */
export const SCHEDULED_PARALLEL = 5;
/** An account is due this long after it was last tried: about hourly. */
export const STALE_AFTER_MS = 55 * 60_000;

/** The accounts this run will sync, already marked as tried. */
export async function claimDue(db: Pick<Db, "rpc">, now = new Date()): Promise<SyncTarget[]> {
  const { data, error } = await db.rpc("claim_sync_batch", {
    p_limit: SCHEDULED_BATCH,
    p_stale_before: new Date(now.getTime() - STALE_AFTER_MS).toISOString(),
  });
  if (error) throw error;
  return (data as { connection_id: string; connection_provider: SyncTarget["provider"] }[]).map(
    (row) => ({ id: row.connection_id, provider: row.connection_provider }),
  );
}

/** Sync `targets` a few at a time; answers how many worked and how many didn't. */
export async function syncAll(
  targets: SyncTarget[],
  sync: (target: SyncTarget) => Promise<SyncOutcome>,
): Promise<{ ok: number; failed: number }> {
  let ok = 0;
  await runPooled(targets, SCHEDULED_PARALLEL, async (target) => {
    if ((await sync(target)).ok) ok++;
  });
  return { ok, failed: targets.length - ok };
}
