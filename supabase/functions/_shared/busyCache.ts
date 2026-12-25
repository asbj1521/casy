/**
 * Swapping an account's stored busy times for freshly read ones, after a sync
 * (sync.ts) and when an account is connected (storeCalendars.ts).
 */
import type { RawBusyInterval } from "./intervals.ts";
import type { Db } from "./supabaseAdmin.ts";

const KEEP_PAGE = 1000;

/** What was just read of an account, by the provider's calendar id. */
export interface FreshBusy {
  busy: Record<string, RawBusyInterval[]>;
  /** Calendars that couldn't be read this time; their old blocks are kept. */
  failed?: string[];
}

/** Replace everything from `windowStart` on, in one transaction; answers how many blocks are stored. */
export async function storeBusy(
  db: Db,
  connectionId: string,
  sources: { id: string; external_calendar_id: string }[],
  fresh: FreshBusy,
  windowStart: Date,
): Promise<number> {
  const blocks = sources.flatMap((s) =>
    (fresh.busy[s.external_calendar_id] ?? []).map((iv) => ({
      source_id: s.id,
      start_at: iv.start,
      end_at: iv.end,
    })),
  );
  // A calendar that couldn't be read keeps what it had, rather than looking
  // free until it answers again. The rest of the account still updates.
  const keepIds = sources
    .filter((s) => fresh.failed?.includes(s.external_calendar_id))
    .map((s) => s.id);
  // Paged: the API returns at most 1000 rows per request (max_rows).
  for (let from = 0; keepIds.length > 0; from += KEEP_PAGE) {
    const { data: kept, error } = await db
      .from("calendar_busy_cache")
      .select("source_id, start_at, end_at")
      .in("source_id", keepIds)
      .gt("end_at", windowStart.toISOString())
      .order("id")
      .range(from, from + KEEP_PAGE - 1);
    if (error) throw error;
    blocks.push(...(kept ?? []));
    if ((kept ?? []).length < KEEP_PAGE) break;
  }
  const { data: stored, error } = await db.rpc("replace_busy_blocks", {
    p_connection_id: connectionId,
    p_from: windowStart.toISOString(),
    p_blocks: blocks,
  });
  if (error) throw error;
  return stored as number;
}
