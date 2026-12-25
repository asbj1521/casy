/**
 * Saving a connected account: the connection, its secret, its calendars and
 * their busy blocks. Everything is fetched and parsed *before* any of this
 * runs, so a bad link or a wrong password never leaves rows behind.
 *
 * An account connected before goes on as the same connection with the new
 * secret (#321): its calendars are matched by the provider's id, so whatever
 * hangs on them (categories, names, single events' choices, the primary
 * calendar, where we put an event) stays without being copied. An "account" is
 * (profile, provider, email), and for a link the link itself.
 *
 * Google and Outlook record the attempt first (createConnection), so a failed
 * or repeated callback has a row to show or to be compared against (oauth.ts).
 * That row becomes the connection of a new account, and goes for an old one.
 */
import { storeBusy } from "./busyCache.ts";
import type { RawBusyInterval } from "./intervals.ts";
import type { Db } from "./supabaseAdmin.ts";
import type { Provider } from "./sync.ts";
import { syncWindow } from "./syncWindow.ts";

/** One calendar inside the account, with its busy blocks already computed. */
export interface CalendarToStore {
  /** The provider's own id for this calendar; unique within the connection. */
  externalId: string;
  displayName: string | null;
  /** Casy may add events to it; left out (all but iCloud) means no. */
  writable?: boolean;
  /** Null when it couldn't be read this time: what was there before, if anything, is kept. */
  intervals: RawBusyInterval[] | null;
}

export interface AccountToStore {
  /** What the profile page shows for the account (a link's name, an email). */
  accountLabel: string | null;
  /** Columns of calendar_secrets to fill, already encrypted by the caller. */
  secrets: Record<string, string>;
  calendars: CalendarToStore[];
}

/** Saving failed; the message is for the logs, not for the user. */
export class StoreError extends Error {}

/** A connection's row as it is created: an OAuth attempt, or an account being saved. */
export interface NewConnection {
  id: string;
  created_at: string;
}

/** A new connection, pending until its calendars are stored. */
export async function createConnection(
  db: Db,
  profileId: string,
  provider: Provider,
): Promise<NewConnection> {
  const { data, error } = await db
    .from("calendar_connections")
    .insert({ profile_id: profileId, provider, status: "pending" })
    .select("id, created_at")
    .single();
  if (error || !data) {
    throw new StoreError(`Failed to create calendar_connections row: ${error?.message}`);
  }
  return data;
}

/** The connection this account already has, the newest if several. */
async function connectionOf(
  db: Db,
  { profileId, provider, accountLabel, secrets }: StoreInput,
): Promise<string | null> {
  const { data, error } = await db
    .from("calendar_connections")
    .select("id, account_label, calendar_secrets(ics_url_hash)")
    .eq("profile_id", profileId)
    .eq("provider", provider)
    .eq("status", "connected")
    .order("created_at", { ascending: false });
  if (error) throw error;
  type Row = {
    id: string;
    account_label: string | null;
    calendar_secrets: { ics_url_hash: string | null } | null;
  };
  const same = (data as unknown as Row[]).find((c) =>
    provider === "ics"
      ? c.calendar_secrets?.ics_url_hash === secrets.ics_url_hash
      : accountLabel !== null && c.account_label?.toLowerCase() === accountLabel.toLowerCase(),
  );
  return same?.id ?? null;
}

/**
 * Store the account's secret, calendars and busy blocks, and mark it connected.
 * The secret goes first: should the rest fail for an account connected before,
 * it is still a working connection, and the next sync does what is missing.
 */
async function fillConnection(
  db: Db,
  { id, created_at }: NewConnection,
  account: AccountToStore,
): Promise<void> {
  const { error: secretErr } = await db
    .from("calendar_secrets")
    .upsert({ connection_id: id, ...account.secrets }, { onConflict: "connection_id" });
  if (secretErr) throw secretErr;

  const { data: before, error: beforeErr } = await db
    .from("calendar_sources")
    .select("id, external_calendar_id")
    .eq("connection_id", id);
  if (beforeErr) throw beforeErr;
  const now = new Set(account.calendars.map((c) => c.externalId));
  const gone = before.filter((s) => !now.has(s.external_calendar_id)).map((s) => s.id);
  if (gone.length > 0) {
    const { error } = await db.from("calendar_sources").delete().in("id", gone);
    if (error) throw error;
  }

  if (account.calendars.length > 0) {
    const { data: sources, error: sourcesErr } = await db
      .from("calendar_sources")
      .upsert(
        account.calendars.map((c) => ({
          connection_id: id,
          external_calendar_id: c.externalId,
          display_name: c.displayName,
          writable: c.writable ?? false,
        })),
        { onConflict: "connection_id,external_calendar_id" },
      )
      .select("id, external_calendar_id");
    if (sourcesErr) throw sourcesErr;
    const read = account.calendars.filter((c) => c.intervals !== null);
    await storeBusy(
      db,
      id,
      sources,
      {
        busy: Object.fromEntries(read.map((c) => [c.externalId, c.intervals!])),
        failed: account.calendars.filter((c) => c.intervals === null).map((c) => c.externalId),
      },
      syncWindow().start,
    );
  }

  const { error: updateErr } = await db
    .from("calendar_connections")
    .update({
      status: "connected",
      account_label: account.accountLabel,
      // When it was last connected: what a repeated callback is measured against.
      created_at,
      last_synced_at: new Date().toISOString(),
      sync_error: null,
      needs_reconnect: false,
    })
    .eq("id", id);
  if (updateErr) throw updateErr;
}

interface StoreInput extends AccountToStore {
  profileId: string;
  provider: Exclude<Provider, "device">;
  /** Google and Outlook: the attempt's own row, already there. */
  attempt?: NewConnection;
}

/**
 * Store a whole account and return its connection's id. Throws StoreError if
 * anything goes wrong, after removing the connection it made, if it made one.
 */
export async function storeCalendars(db: Db, input: StoreInput): Promise<{ connectionId: string }> {
  const { attempt } = input;
  const known = await connectionOf(db, input);
  const created_at = attempt?.created_at ?? new Date().toISOString();
  const connection = known
    ? { id: known, created_at }
    : (attempt ?? (await createConnection(db, input.profileId, input.provider)));
  try {
    await fillConnection(db, connection, input);
  } catch (err) {
    // The connection's secret, calendars and blocks cascade with it.
    if (!known && !attempt) {
      await db.from("calendar_connections").delete().eq("id", connection.id);
    }
    throw new StoreError(`Failed while saving: ${describe(err)}`);
  }
  if (known && attempt) {
    // Left behind it would only be cleared as a stale attempt (connections.ts).
    const { error } = await db.from("calendar_connections").delete().eq("id", attempt.id);
    if (error) console.error("could not remove a finished attempt", error);
  }
  return { connectionId: connection.id };
}

/** The database client's errors are plain objects, which String() makes "[object Object]". */
const describe = (err: unknown) =>
  err instanceof Error ? String(err) : ((err as { message?: string })?.message ?? String(err));
