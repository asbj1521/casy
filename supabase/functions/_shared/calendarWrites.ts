/**
 * Putting agreed events into people's primary calendars, and taking them out
 * again when an event is cancelled (see the calendar_event_writes migration).
 *
 * Three steps, each safe to repeat:
 *
 *  - Say what should happen: wantInCalendar (an "Add to my calendar" click),
 *    queueAutoAdds (everyone with "Add automatically" on), unwantEverywhere
 *    (a cancel). These only write rows.
 *  - processWrites carries out whatever rows are left to do: it logs in to
 *    iCloud once per account, finds the calendar, and PUTs or DELETEs.
 *  - catchUpWrites does both: the events function after each change, once its
 *    answer has gone, and the hourly sync for anything that failed or was
 *    missed (someone leaving a group can complete an event, for instance).
 *
 * Only iCloud calendars can be written to so far. Every write is keyed by the
 * event (eventResourceName), and iCloud is told never to overwrite, so a retry
 * never makes a second copy.
 *
 * An entry deleted by hand is noticed by the next sync of that account
 * (markGoneEntries): the row is closed and marked `gone_at`, the page offers
 * "Add it again", and "Add automatically" leaves it alone rather than fight
 * its owner.
 *
 * A row outlives its event (#320): when a group is deleted, its coming events
 * are marked to be taken out as they go (take_out_with_event in the database),
 * and taking one out needs only its id.
 *
 * An event that moves to another date (a vote whose decided date someone
 * can no longer make, #74) marks its added entries `requeue`: each is taken
 * out like a cancelled one, and then its row is deleted, so the new date
 * goes in as a newly agreed event would.
 */
import {
  CalDavError,
  type CalDavCredentials,
  deleteEvent,
  discoverCalendars,
  putEvent,
} from "./caldav.ts";
import { type AgreedEvent, buildEventIcs, eventResourceName, eventUid } from "./eventIcs.ts";
import { ruleOf, seriesTimes, type RepeatRule } from "./series.ts";
import { currentDate } from "./events.ts";
import { type Lang, NO_NAME } from "./i18n.ts";
import { decryptSecret, encryptionKeyFromEnv } from "./secretBox.ts";
import type { Db } from "./supabaseAdmin.ts";
import { APP_NAME } from "./brand.ts";

/**
 * Failed tries before a write is left alone: about two days at four an hour (#320),
 * so an event cancelled while Apple can't be reached still leaves the calendar.
 */
export const MAX_ATTEMPTS = 200;
/** Rows handled per run; the rest wait for the next. */
const BATCH = 50;

/** Which rows a call is about: one event, one person, or (neither) everyone. */
export interface WriteScope {
  proposalId?: string;
  profileId?: string;
}

export interface WriteRow {
  proposal_id: string;
  profile_id: string;
  source_id: string | null;
  wanted: boolean;
  added: boolean;
  attempts: number;
  /** Taken out because the event moved: once out, the row goes (see the top). */
  requeue: boolean;
  /** In the calendar, but its place or note changed since (#84): to be replaced. */
  refresh: boolean;
}

/**
 * What to do with one row, given the event as it is now:
 *
 * - "put":     add it to the calendar
 * - "replace": write the entry already there again, with its new details
 * - "settle":  its details changed, but there is nothing to rewrite any more
 *              (the event is over, or the calendar is gone): drop the flag
 * - "delete":  take it out of the calendar
 * - "forget": nothing can or should be written any more (the event was
 *             cancelled or is over before it was added, or the calendar is
 *             gone), so the row is closed without touching any calendar
 * - "none":   nothing left to do
 */
export function nextStep(
  row: Pick<WriteRow, "wanted" | "added" | "source_id"> & { refresh?: boolean },
  event: { status: string; end: string | null } | null,
  now: number,
): "put" | "replace" | "settle" | "delete" | "forget" | "none" {
  const addable =
    !!event && event.status === "scheduled" && !!event.end && Date.parse(event.end) > now;
  if (row.wanted === row.added) {
    if (!row.wanted || !row.refresh) return "none";
    return addable && row.source_id ? "replace" : "settle";
  }
  if (row.wanted) return addable && row.source_id ? "put" : "forget";
  return row.source_id ? "delete" : "forget";
}

/** Rows with work left: to add, to take out, or added but to be rewritten. */
export const TODO_FILTER =
  "and(wanted.eq.true,added.eq.false),and(wanted.eq.false,added.eq.true)," +
  "and(wanted.eq.true,added.eq.true,refresh.eq.true)";

/**
 * The rows a scope covers that still have work to do, for the server itself:
 * rows whose calendar is on a phone are the iPhone app's (phoneWrites.ts),
 * and aren't even fetched, so phones left unopened can't crowd the batch.
 */
function todoQuery(db: Db, scope: WriteScope) {
  let q = db
    .from("calendar_event_writes")
    .select("proposal_id, profile_id, source_id, wanted, added, attempts, requeue, refresh")
    .or(TODO_FILTER)
    .eq("on_phone", false)
    .lt("attempts", MAX_ATTEMPTS)
    .order("updated_at", { ascending: true })
    .limit(BATCH);
  if (scope.proposalId) q = q.eq("proposal_id", scope.proposalId);
  if (scope.profileId) q = q.eq("profile_id", scope.profileId);
  return q;
}

/**
 * Ask for an event to be in someone's primary calendar. Answers "no_primary"
 * when they haven't chosen one, and changes nothing then.
 */
export async function wantInCalendar(
  db: Db,
  proposalId: string,
  profileId: string,
): Promise<"queued" | "no_primary"> {
  const [{ data: primary, error: primaryErr }, { data: existing, error: existingErr }] =
    await Promise.all([
      db.from("primary_calendars").select("source_id").eq("profile_id", profileId).maybeSingle(),
      db
        .from("calendar_event_writes")
        .select("source_id, added, requeue")
        .eq("proposal_id", proposalId)
        .eq("profile_id", profileId)
        .maybeSingle(),
    ]);
  if (primaryErr) throw primaryErr;
  if (existingErr) throw existingErr;
  if (!primary) return "no_primary";
  // The entry on the old date is still being taken out after a move: the
  // new date goes in once it is (catchUpWrites), so nothing to change here.
  if (existing?.requeue) return "queued";

  const { error } = await db.from("calendar_event_writes").upsert(
    {
      proposal_id: proposalId,
      profile_id: profileId,
      // Already in a calendar: it stays there. Otherwise the primary one.
      source_id: existing?.added ? existing.source_id : primary.source_id,
      wanted: true,
      attempts: 0,
      last_error: null,
      gone_at: null,
      updated_at: new Date().toISOString(),
    },
    { onConflict: "proposal_id,profile_id" },
  );
  if (error) throw error;
  return "queued";
}

/** An added entry, as markGoneEntries checks it. */
export interface AddedEntry {
  proposal_id: string;
  /** When the row last changed: an entry added after the check began is skipped. */
  updated_at: string;
  status: string;
  /** The event's current date; null if it has none. */
  start: string | null;
  end: string | null;
}

/**
 * The events whose entry is missing from an account that was just read in
 * full: scheduled, inside the window that was read, added before the read
 * began, and with no event carrying its UID anywhere in the account.
 */
export function missingEntries(
  entries: AddedEntry[],
  seenUids: ReadonlySet<string>,
  readStartedAt: Date,
  windowStart: Date,
  windowEnd: Date,
): string[] {
  return entries
    .filter(
      (e) =>
        e.status === "scheduled" &&
        !!e.start &&
        !!e.end &&
        Date.parse(e.updated_at) < readStartedAt.getTime() &&
        // Only what the read could have seen: it overlaps the window.
        Date.parse(e.start) < windowEnd.getTime() &&
        Date.parse(e.end) > windowStart.getTime() &&
        !seenUids.has(eventUid(e.proposal_id)),
    )
    .map((e) => e.proposal_id);
}

/**
 * After an iCloud account was read in full (every calendar, so nothing is
 * missing just because a calendar failed to load): close the rows whose
 * entry is no longer there, which is what its owner deleting it by hand
 * looks like. Returns how many were closed.
 */
export async function markGoneEntries(
  db: Db,
  connectionId: string,
  seenUids: ReadonlySet<string>,
  readStartedAt: Date,
  windowStart: Date,
  windowEnd: Date,
): Promise<number> {
  const { data, error } = await db
    .from("calendar_event_writes")
    .select("proposal_id, profile_id, updated_at, calendar_sources!inner(connection_id)")
    .eq("added", true)
    .eq("wanted", true)
    .eq("calendar_sources.connection_id", connectionId);
  if (error) throw error;

  const rows = (data ?? []) as { proposal_id: string; profile_id: string; updated_at: string }[];
  if (rows.length === 0) return 0;
  // Asked for on their own: a row may outlive its event, so the two aren't tied
  // together in the database.
  const { data: events, error: eventsErr } = await db
    .from("event_proposals")
    .select(
      "id, status, event_proposal_dates(starts_at, ends_at, declined_at, created_at, chosen_at)",
    )
    .in(
      "id",
      rows.map((r) => r.proposal_id),
    );
  if (eventsErr) throw eventsErr;
  type EventRow = {
    id: string;
    status: string;
    event_proposal_dates: {
      starts_at: string;
      ends_at: string;
      declined_at: string | null;
      created_at: string;
      chosen_at: string | null;
    }[];
  };
  const eventOf = new Map(((events ?? []) as unknown as EventRow[]).map((e) => [e.id, e]));
  const entries = rows.flatMap((r) => {
    const event = eventOf.get(r.proposal_id);
    if (!event) return [];
    const current = currentDate(event.event_proposal_dates);
    return {
      proposal_id: r.proposal_id,
      updated_at: r.updated_at,
      status: event.status,
      start: current?.starts_at ?? null,
      end: current?.ends_at ?? null,
    };
  });
  const missing = new Set(missingEntries(entries, seenUids, readStartedAt, windowStart, windowEnd));

  let closed = 0;
  for (const r of rows.filter((r) => missing.has(r.proposal_id))) {
    const now = new Date().toISOString();
    const { data: updated, error: updErr } = await db
      .from("calendar_event_writes")
      .update({
        wanted: false,
        added: false,
        gone_at: now,
        attempts: 0,
        last_error: null,
        updated_at: now,
      })
      .eq("proposal_id", r.proposal_id)
      .eq("profile_id", r.profile_id)
      // Unless it changed while the account was being read.
      .eq("added", true)
      .eq("wanted", true)
      .lt("updated_at", readStartedAt.toISOString())
      .select("proposal_id");
    if (updErr) throw updErr;
    closed += (updated ?? []).length;
  }
  return closed;
}

/** A cancelled event: take it out of every calendar Casy put it in. */
export async function unwantEverywhere(
  db: Db,
  proposalId: string,
  profileId?: string,
): Promise<void> {
  let query = db
    .from("calendar_event_writes")
    .update({ wanted: false, attempts: 0, last_error: null, updated_at: new Date().toISOString() })
    .eq("proposal_id", proposalId)
    .eq("wanted", true);
  // Only one person's entry, when they leave the event.
  if (profileId) query = query.eq("profile_id", profileId);
  const { error } = await query;
  if (error) throw error;
}

/**
 * After a group is deleted: take its events out now rather than at the next
 * run. Whatever else is waiting is done with them.
 */
export async function takeOutGone(db: Db): Promise<void> {
  await processWrites(db, encryptionKeyFromEnv(), {}, { budgetMs: 30_000 });
}

/**
 * Queue every scheduled, upcoming event for the people in `scope` who have
 * "Add automatically" on and don't have it queued or added already. Returns
 * how many were queued.
 */
export async function queueAutoAdds(db: Db, scope: WriteScope, now = Date.now()): Promise<number> {
  let primaries = db.from("primary_calendars").select("profile_id, source_id").eq("auto_add", true);
  if (scope.profileId) primaries = primaries.eq("profile_id", scope.profileId);
  const { data: auto, error: autoErr } = await primaries;
  if (autoErr) throw autoErr;
  if (!auto || auto.length === 0) return 0;
  const sourceOf = new Map<string, string>(
    auto.map((p: { profile_id: string; source_id: string }) => [p.profile_id, p.source_id]),
  );

  let invited = db
    .from("event_invitees")
    .select(
      "proposal_id, profile_id, event_proposals!inner(status, event_proposal_dates(ends_at, declined_at, created_at, chosen_at))",
    )
    .in("profile_id", [...sourceOf.keys()])
    .eq("event_proposals.status", "scheduled");
  if (scope.proposalId) invited = invited.eq("proposal_id", scope.proposalId);
  const { data: invites, error: invitesErr } = await invited;
  if (invitesErr) throw invitesErr;

  type Invite = {
    proposal_id: string;
    profile_id: string;
    event_proposals: {
      event_proposal_dates: {
        ends_at: string;
        declined_at: string | null;
        created_at: string;
        chosen_at: string | null;
      }[];
    };
  };
  // Upcoming only: the current date (the chosen one, else the newest not declined) hasn't ended.
  const upcoming = ((invites ?? []) as unknown as Invite[]).filter((i) => {
    const current = currentDate(i.event_proposals.event_proposal_dates);
    return !!current && Date.parse(current.ends_at) > now;
  });
  if (upcoming.length === 0) return 0;

  // Anything already queued, added, or taken out again is left as it is.
  const { data: known, error: knownErr } = await db
    .from("calendar_event_writes")
    .select("proposal_id, profile_id")
    .in("proposal_id", [...new Set(upcoming.map((i) => i.proposal_id))]);
  if (knownErr) throw knownErr;
  const seen = new Set(
    (known ?? []).map(
      (k: { proposal_id: string; profile_id: string }) => `${k.proposal_id}:${k.profile_id}`,
    ),
  );

  const rows = upcoming
    .filter((i) => !seen.has(`${i.proposal_id}:${i.profile_id}`))
    .map((i) => ({
      proposal_id: i.proposal_id,
      profile_id: i.profile_id,
      source_id: sourceOf.get(i.profile_id),
      wanted: true,
    }));
  if (rows.length === 0) return 0;
  // ignoreDuplicates: a click or another run may have queued one meanwhile.
  const { error } = await db
    .from("calendar_event_writes")
    .upsert(rows, { onConflict: "proposal_id,profile_id", ignoreDuplicates: true });
  if (error) throw error;
  return rows.length;
}

/**
 * Bring the calendars in `scope` in line: queue the automatic adds it calls
 * for, then carry out every write still to do, within `budgetMs`.
 */
export async function catchUpWrites(
  db: Db,
  key: string,
  scope: WriteScope,
  budgetMs?: number,
): Promise<void> {
  const queued = await queueAutoAdds(db, scope);
  let { done, failed } = await processWrites(db, key, scope, { budgetMs });
  // Entries taken out because their event moved free their rows: the new
  // date's entries are queued and written now rather than in an hour.
  if (done > 0 && (await queueAutoAdds(db, scope)) > 0) {
    const again = await processWrites(db, key, scope, { budgetMs });
    done += again.done;
    failed += again.failed;
  }
  if (queued || done || failed) {
    console.log(`calendar writes: ${queued} queued, ${done} done, ${failed} failed`);
  }
}

/**
 * What carrying out `rows` needs to know: each event as it is now (with its
 * current date), each calendar and its account's provider, each person's
 * language, and the entry to write for a row (AgreedEvent), named with
 * everyone else invited. Shared by the server's worker and the phone's
 * (phoneWrites.ts), so an entry reads the same wherever it is written.
 */
export async function loadWriteContext(
  db: Db,
  rows: Pick<WriteRow, "proposal_id" | "profile_id" | "source_id">[],
) {
  const proposalIds = [...new Set(rows.map((r) => r.proposal_id))];
  const sourceIds = [...new Set(rows.map((r) => r.source_id).filter((id): id is string => !!id))];
  const profileIds = [...new Set(rows.map((r) => r.profile_id))];

  const [proposals, sources, langs, invitees, weeksOff] = await Promise.all([
    db
      .from("event_proposals")
      .select(
        "id, title, place, note, status, settings, friend_groups(name), event_proposal_dates(starts_at, ends_at, declined_at, created_at, chosen_at)",
      )
      .in("id", proposalIds),
    sourceIds.length > 0
      ? db
          .from("calendar_sources")
          .select("id, external_calendar_id, calendar_connections!inner(id, provider)")
          .in("id", sourceIds)
      : Promise.resolve({ data: [], error: null }),
    db.from("primary_calendars").select("profile_id, lang").in("profile_id", profileIds),
    db.from("event_invitees").select("proposal_id, profile_id").in("proposal_id", proposalIds),
    // Weekly events' weeks called off (#94): left out of the repeating entry.
    db
      .from("event_series_weeks")
      .select("proposal_id, starts_at")
      .in("proposal_id", proposalIds)
      .eq("cancelled", true),
  ]);
  for (const r of [proposals, sources, langs, invitees, weeksOff]) if (r.error) throw r.error;
  const offOf = new Map<string, string[]>();
  for (const w of (weeksOff.data ?? []) as { proposal_id: string; starts_at: string }[]) {
    offOf.set(w.proposal_id, [...(offOf.get(w.proposal_id) ?? []), w.starts_at]);
  }

  type ProposalRow = {
    id: string;
    title: string;
    place: string | null;
    note: string | null;
    status: string;
    settings: { kind?: string; repeat?: unknown; timeZone?: string } | null;
    friend_groups: { name: string } | null;
    event_proposal_dates: {
      starts_at: string;
      ends_at: string;
      declined_at: string | null;
      created_at: string;
      chosen_at: string | null;
    }[];
  };
  /**
   * When an entry is over: the event's end, or for a weekly one (#94) the end
   * of its last rolling week, so a series whose first week is past is still written.
   */
  const untilOf = (p: ProposalRow): string | null => {
    const date = currentDate(p.event_proposal_dates);
    if (!date || !p.settings?.repeat) return date?.ends_at ?? null;
    const weeks = seriesTimes(
      Date.parse(date.starts_at),
      Date.parse(date.ends_at),
      Date.now(),
      p.settings.timeZone,
      ruleOf(p.settings.repeat),
    );
    return new Date(weeks[weeks.length - 1].end).toISOString();
  };
  const proposalById = new Map(
    ((proposals.data ?? []) as unknown as ProposalRow[]).map((p) => [
      p.id,
      { ...p, current: currentDate(p.event_proposal_dates), until: untilOf(p) },
    ]),
  );
  type SourceRow = {
    id: string;
    external_calendar_id: string;
    calendar_connections: { id: string; provider: string };
  };
  const sourceById = new Map(
    ((sources.data ?? []) as unknown as SourceRow[]).map((s) => [s.id, s]),
  );
  const langOf = new Map(
    ((langs.data ?? []) as { profile_id: string; lang: Lang }[]).map((l) => [l.profile_id, l.lang]),
  );

  // Everyone's names, for "Agreed in Casy with Anna and Bo".
  const inviteeRows = (invitees.data ?? []) as { proposal_id: string; profile_id: string }[];
  const { data: names, error: namesErr } = await db
    .from("profiles")
    .select("id, display_name")
    .in("id", [...new Set(inviteeRows.map((i) => i.profile_id))]);
  if (namesErr) throw namesErr;
  const nameById = new Map(
    (names ?? []).map((n: { id: string; display_name: string | null }) => [n.id, n.display_name]),
  );

  /** The entry for one row: the event, named with everyone else invited. */
  const agreedEventFor = (row: Pick<WriteRow, "proposal_id" | "profile_id">): AgreedEvent => {
    const proposal = proposalById.get(row.proposal_id)!;
    const others = inviteeRows
      .filter((i) => i.proposal_id === row.proposal_id && i.profile_id !== row.profile_id)
      .map((i) => nameById.get(i.profile_id) ?? null)
      .filter((n): n is string => !!n && n !== NO_NAME)
      .sort((a, b) => a.localeCompare(b));
    return {
      id: proposal.id,
      title: proposal.title,
      place: proposal.place,
      note: proposal.note,
      groupName: proposal.friend_groups?.name ?? APP_NAME,
      others,
      kind: proposal.settings?.kind ?? "single",
      start: proposal.current!.starts_at,
      end: proposal.current!.ends_at,
      ...(proposal.settings?.repeat
        ? {
            repeat: repeatOf(
              proposal.id,
              proposal.current!,
              proposal.settings.timeZone,
              ruleOf(proposal.settings.repeat),
            ),
          }
        : {}),
    };
  };
  /** A repeating event's repeat (#94): to the last of its coming times, without those off. */
  const repeatOf = (
    id: string,
    date: { starts_at: string; ends_at: string },
    zone: string | undefined,
    rule: RepeatRule,
  ) => {
    const weeks = seriesTimes(
      Date.parse(date.starts_at),
      Date.parse(date.ends_at),
      Date.now(),
      zone,
      rule,
    );
    return {
      zone,
      rule,
      until: new Date(weeks[weeks.length - 1].start).toISOString(),
      off: (offOf.get(id) ?? []).map((iso) => new Date(iso).toISOString()).sort(),
    };
  };
  return { proposalById, sourceById, langOf, agreedEventFor };
}

/** What one account needs to be written to: its login and its calendars. */
interface Account {
  creds: CalDavCredentials;
  calendarUrlById: Map<string, string>;
}

/**
 * Carry out the rows in `scope` that still have work to do. Never throws for
 * one row: a failure is counted and its reason stored on the row, for the
 * page and the next try. Stops starting new rows after `budgetMs`.
 */
export async function processWrites(
  db: Db,
  key: string,
  scope: WriteScope,
  { now = Date.now(), budgetMs = 60_000 }: { now?: number; budgetMs?: number } = {},
): Promise<{ done: number; failed: number }> {
  const { data: todo, error: todoErr } = await todoQuery(db, scope);
  if (todoErr) throw todoErr;
  const rows = (todo ?? []) as WriteRow[];
  if (rows.length === 0) return { done: 0, failed: 0 };

  const { proposalById, sourceById, langOf, agreedEventFor } = await loadWriteContext(db, rows);

  // One login and calendar listing per account, however many rows it has.
  const accounts = new Map<string, Promise<Account>>();
  const accountFor = (connectionId: string) => {
    let account = accounts.get(connectionId);
    if (!account) {
      account = openAccount(db, connectionId, key);
      accounts.set(connectionId, account);
    }
    return account;
  };

  const started = Date.now();
  let done = 0;
  let failed = 0;
  for (const row of rows) {
    if (Date.now() - started > budgetMs) break;
    const proposal = proposalById.get(row.proposal_id) ?? null;
    const source = row.source_id ? (sourceById.get(row.source_id) ?? null) : null;
    const step = nextStep(
      // A calendar that is no longer iCloud's can't be written: treat it as gone.
      {
        ...row,
        source_id: source?.calendar_connections.provider === "apple" ? row.source_id : null,
      },
      proposal ? { status: proposal.status, end: proposal.until } : null,
      now,
    );
    try {
      if (step === "none") continue;
      if (step === "settle") {
        const { error } = await db
          .from("calendar_event_writes")
          .update({ refresh: false, updated_at: new Date().toISOString() })
          .eq("proposal_id", row.proposal_id)
          .eq("profile_id", row.profile_id);
        if (error) throw error;
        done++;
        continue;
      }
      if (step === "forget" && row.requeue) {
        // Nothing to take out after all (the calendar is gone): the row goes.
        await forgetMoved(db, row);
        done++;
        continue;
      }
      if (step === "forget") {
        // Close the row: wanted and added both say "not in the calendar".
        const { error } = await db
          .from("calendar_event_writes")
          .update({ wanted: false, added: false, updated_at: new Date().toISOString() })
          .eq("proposal_id", row.proposal_id)
          .eq("profile_id", row.profile_id)
          // Only as it was read: a write that finished meanwhile must not be
          // forgotten, or a cancel could never take it out again.
          .eq("wanted", row.wanted)
          .eq("added", row.added);
        if (error) throw error;
        done++;
        continue;
      }

      const account = await accountFor(source!.calendar_connections.id);
      const calendarUrl = account.calendarUrlById.get(source!.external_calendar_id);
      if (!calendarUrl) throw new CalDavError("That calendar is no longer in the Apple account.");
      const resource = eventResourceName(row.proposal_id);

      if (step === "put" || step === "replace") {
        await putEvent(
          account.creds,
          calendarUrl,
          resource,
          buildEventIcs(agreedEventFor(row), langOf.get(row.profile_id) ?? "da"),
          { replace: step === "replace" },
        );
        const { error } = await db
          .from("calendar_event_writes")
          .update({
            added: true,
            refresh: false,
            attempts: 0,
            last_error: null,
            updated_at: new Date().toISOString(),
          })
          .eq("proposal_id", row.proposal_id)
          .eq("profile_id", row.profile_id);
        if (error) throw error;
      } else if (row.requeue) {
        await deleteEvent(account.creds, calendarUrl, resource);
        await forgetMoved(db, row);
      } else {
        await deleteEvent(account.creds, calendarUrl, resource);
        const { error } = await db
          .from("calendar_event_writes")
          .update({
            added: false,
            refresh: false,
            attempts: 0,
            last_error: null,
            updated_at: new Date().toISOString(),
          })
          .eq("proposal_id", row.proposal_id)
          .eq("profile_id", row.profile_id);
        if (error) throw error;
      }
      done++;
    } catch (err) {
      failed++;
      console.error("calendar write failed", step, row.proposal_id, err);
      // Only messages written for people are stored; anything else is generic.
      const message =
        err instanceof CalDavError
          ? err.message
          : "Couldn't reach Apple Calendar. We'll try again within the hour.";
      const { error } = await db
        .from("calendar_event_writes")
        .update({
          attempts: row.attempts + 1,
          last_error: message,
          updated_at: new Date().toISOString(),
        })
        .eq("proposal_id", row.proposal_id)
        .eq("profile_id", row.profile_id);
      if (error) console.error("could not record the failed calendar write", error);
    }
  }
  return { done, failed };
}

/**
 * The row of an entry taken out because its event moved, deleted, so the
 * new date can be queued like a newly agreed event. Only while it is still
 * that row: a write that changed it meanwhile is left to its next turn.
 */
export async function forgetMoved(
  db: Db,
  row: Pick<WriteRow, "proposal_id" | "profile_id">,
): Promise<void> {
  const { error } = await db
    .from("calendar_event_writes")
    .delete()
    .eq("proposal_id", row.proposal_id)
    .eq("profile_id", row.profile_id)
    .eq("requeue", true);
  if (error) throw error;
}

/** Log in to one iCloud account and list its calendars. */
async function openAccount(db: Db, connectionId: string, key: string): Promise<Account> {
  const { data: secrets, error } = await db
    .from("calendar_secrets")
    .select("caldav_username, caldav_password")
    .eq("connection_id", connectionId)
    .maybeSingle();
  if (error) throw error;
  if (!secrets?.caldav_username || !secrets.caldav_password) {
    throw new CalDavError("Reconnect your Apple account under Connected calendars.");
  }
  const creds = {
    username: secrets.caldav_username,
    password: await decryptSecret(secrets.caldav_password, key),
  };
  const calendars = await discoverCalendars(creds);
  return { creds, calendarUrlById: new Map(calendars.map((c) => [c.id, c.url])) };
}
