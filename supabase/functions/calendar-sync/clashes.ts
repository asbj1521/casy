/**
 * Something new in somebody's calendar at the same time as an event they are going to
 * (#343), looked for after each scheduled sync, when everyone's busy time is fresh. Only
 * that person is told, once per date, and never what it is: we only know they are busy.
 * What counts as new: _shared/clashes.ts.
 *
 * Only meetings on one date. A repeating event is watched week by week (series.ts), and
 * on a trip or a holiday what comes into the calendar is mostly the trip itself.
 * Never what they could skip or a guess about an all-day event, and never the event's own
 * copy in their calendar (`without`).
 */
import { groupBusy } from "../groups/busy.ts";
import { during, judge, type Span, storedSpans } from "../_shared/clashes.ts";
import type { Db } from "../_shared/supabaseAdmin.ts";

/** At most this many events a run; the rest wait for the next, longest waiting first. */
const CLASH_BATCH = 50;
/** An event is looked at again at most this often. */
const CLASH_EVERY_MS = 55 * 60_000;

interface EventRow {
  id: string;
  group_id: string;
  event_proposal_dates: {
    id: string;
    starts_at: string;
    ends_at: string;
    chosen_at: string;
    event_responses: { profile_id: string; response: string; responded_at: string }[];
  }[];
  event_invitees: { profile_id: string }[];
}

/** Look at the events due; answers how many. */
export async function watchClashes(db: Db, now = Date.now()): Promise<number> {
  // What was remembered of an event that is over is of no use any more.
  const { data: over, error: overErr } = await db
    .from("event_clashes")
    .select("date_id, event_proposal_dates!inner(ends_at)")
    .lt("event_proposal_dates.ends_at", new Date(now).toISOString())
    .limit(500);
  if (overErr) throw overErr;
  if (over.length > 0) {
    const ids = [...new Set(over.map((r) => r.date_id as string))];
    const { error } = await db.from("event_clashes").delete().in("date_id", ids);
    if (error) throw error;
  }

  const due = new Date(now - CLASH_EVERY_MS).toISOString();
  const { data, error } = await db
    .from("event_proposals")
    .select(
      "id, group_id, event_proposal_dates!inner(id, starts_at, ends_at, chosen_at, " +
        "event_responses(profile_id, response, responded_at)), event_invitees(profile_id)",
    )
    .eq("status", "scheduled")
    .eq("settings->>kind", "single")
    .is("settings->repeat", null)
    .not("event_proposal_dates.chosen_at", "is", null)
    .gt("event_proposal_dates.starts_at", new Date(now).toISOString())
    .or(`clash_checked_at.is.null,clash_checked_at.lt.${due}`)
    .order("clash_checked_at", { ascending: true, nullsFirst: true })
    .limit(CLASH_BATCH);
  if (error) throw error;
  let looked = 0;
  for (const event of (data ?? []) as unknown as EventRow[]) {
    try {
      await watchOne(db, event, now);
      looked++;
    } catch (err) {
      // One event's trouble never stops the rest; it is tried again next time.
      console.error(`event ${event.id} not checked for clashes`, err);
    }
  }
  return looked;
}

async function watchOne(db: Db, event: EventRow, now: number): Promise<void> {
  const date = event.event_proposal_dates[0];
  const said = new Map(date.event_responses.map((r) => [r.profile_id, r]));
  const going = event.event_invitees
    .map((i) => i.profile_id)
    .filter((id) => said.get(id)?.response !== "declined");
  if (going.length > 0) await lookAt(db, event, date, going, said);
  const { error } = await db
    .from("event_proposals")
    .update({ clash_checked_at: new Date(now).toISOString() })
    .eq("id", event.id);
  if (error) throw error;
}

async function lookAt(
  db: Db,
  event: EventRow,
  date: EventRow["event_proposal_dates"][number],
  going: string[],
  said: Map<string, { responded_at: string }>,
): Promise<void> {
  const time: Span = [Date.parse(date.starts_at), Date.parse(date.ends_at)];
  const [{ busy }, known, accounts] = await Promise.all([
    groupBusy(db, event.group_id, going, new Date(time[0]), new Date(time[1]), {
      rules: false,
      maybe: true,
      without: { event: event.id, start: time[0], end: time[1] },
    }),
    db
      .from("event_clashes")
      .select("profile_id, seen, settled, clashing, told_at")
      .eq("date_id", date.id),
    db
      .from("calendar_connections")
      .select("profile_id, last_synced_at")
      .in("profile_id", going)
      .eq("status", "connected"),
  ]);
  if (known.error) throw known.error;
  if (accounts.error) throw accounts.error;

  for (const id of going) {
    const row = known.data.find((k) => k.profile_id === id);
    const taken = busy[id].filter((b) => b.priority !== "skip" && b.priority !== "maybe");
    const spans = during(time, taken);
    // Someone who joined later (#342) said yes later.
    const since = Math.max(
      Date.parse(date.chosen_at),
      Date.parse(said.get(id)?.responded_at ?? date.chosen_at),
    );
    const read = accounts.data
      .filter((a) => a.profile_id === id)
      .every((a) => Date.parse((a.last_synced_at as string | null) ?? "") > since);
    const next = judge(
      spans,
      row
        ? { seen: storedSpans(row.seen), settled: row.settled, told: row.told_at !== null }
        : null,
      read,
    );
    const mine = { date_id: date.id, profile_id: id };
    if (next?.do === "remember") {
      const { error } = await db
        .from("event_clashes")
        .upsert({ ...mine, seen: spans, settled: next.settled });
      if (error) throw error;
    } else if (next?.do === "tell") {
      const { error } = await db.rpc("tell_clash", { p_date_id: date.id, p_profile_id: id });
      if (error) throw error;
    } else if (next?.do === "mark" && next.clashing !== row!.clashing) {
      const { error } = await db
        .from("event_clashes")
        .update({ clashing: next.clashing })
        .match(mine);
      if (error) throw error;
    }
  }
}
