/**
 * Rules that find a day when it has been a while (#299), looked at once a day
 * by the rules-check function. For each group such a rule is about: is it due
 * (_shared/nudges.ts), and which day looks free for everyone in it. The rule's
 * owner gets a notification that opens Planlæg on that day; nobody else is
 * told anything, and nothing is suggested until they send it themselves.
 */
import { storedBuilt } from "../_shared/builtRules.ts";
import { currentDate, type EventMode } from "../_shared/events.ts";
import { freeDay, isDue, LAST_DAY, type Nudge, nudgesOf, type Seen } from "../_shared/nudges.ts";
import type { Db } from "../_shared/supabaseAdmin.ts";
import { groupBusy } from "../groups/busy.ts";

const DAY_MS = 86_400_000;
/** The check runs at about the same time each day: an hour's slip is not a day more. */
const SLACK_MS = 3_600_000;
const PAGE = 500;

const span = (d: { starts_at: string; ends_at: string }) => ({
  start: Date.parse(d.starts_at),
  end: Date.parse(d.ends_at),
});

/** Everyone whose rules find a day, and the groups they watch. */
async function watching(db: Db): Promise<{ me: string; nudges: Nudge[] }[]> {
  const out: { me: string; nudges: Nudge[] }[] = [];
  for (let from = 0; ; from += PAGE) {
    const { data, error } = await db
      .from("personal_rules")
      .select("profile_id, built")
      .contains("built", JSON.stringify([{ effect: "nudge" }]))
      .order("profile_id")
      .range(from, from + PAGE - 1);
    if (error) throw error;
    for (const row of data) {
      const nudges = nudgesOf(storedBuilt(row.built));
      if (nudges.length > 0) out.push({ me: row.profile_id, nudges });
    }
    if (data.length < PAGE) return out;
  }
}

/** The person's own events with these groups that are agreed or voted about, by group. */
async function eventsWith(db: Db, me: string, groupIds: string[]): Promise<Map<string, Seen[]>> {
  const { data, error } = await db
    .from("event_invitees")
    .select(
      "event_proposals!inner(group_id, status, mode, settings, event_proposal_dates(id, starts_at, ends_at, declined_at, created_at, chosen_at))",
    )
    .eq("profile_id", me)
    .in("event_proposals.group_id", groupIds)
    .in("event_proposals.status", ["pending", "scheduled"])
    .limit(1000);
  if (error) throw error;
  type Row = {
    group_id: string;
    status: string;
    mode: EventMode;
    settings: { repeat?: unknown } | null;
    event_proposal_dates: {
      id: string;
      starts_at: string;
      ends_at: string;
      declined_at: string | null;
      created_at: string;
      chosen_at: string | null;
    }[];
  };
  const events = (data as unknown as { event_proposals: Row }[]).map((r) => {
    const event = r.event_proposals;
    const agreed =
      event.status === "scheduled" ? currentDate(event.event_proposal_dates, event.mode) : null;
    return { event, agreed };
  });
  // One they said no to is no time they met.
  const agreedIds = events.flatMap((e) => (e.agreed ? [e.agreed.id] : []));
  const { data: noes, error: noesErr } =
    agreedIds.length > 0
      ? await db
          .from("event_responses")
          .select("date_id")
          .eq("profile_id", me)
          .eq("response", "declined")
          .in("date_id", agreedIds)
      : { data: [], error: null };
  if (noesErr) throw noesErr;
  const declined = new Set((noes ?? []).map((n) => n.date_id as string));
  const out = new Map<string, Seen[]>();
  for (const { event, agreed } of events) {
    const seen: Seen = {
      agreed: agreed && !declined.has(agreed.id) ? span(agreed) : null,
      voting: event.status === "pending" ? event.event_proposal_dates.map(span) : [],
      repeats: !!event.settings?.repeat,
    };
    out.set(event.group_id, [...(out.get(event.group_id) ?? []), seen]);
  }
  return out;
}

async function nudgeOne(db: Db, me: string, nudges: Nudge[], now: number): Promise<number> {
  const groupIds = nudges.map((n) => n.groupId);
  const [mine, told, phones] = await Promise.all([
    db
      .from("group_members")
      .select("group_id, joined_at")
      .eq("profile_id", me)
      .in("group_id", groupIds),
    db.from("rule_nudges").select("group_id, told_at").eq("profile_id", me),
    db.from("push_devices").select("token", { count: "exact", head: true }).eq("profile_id", me),
  ]);
  for (const r of [mine, told, phones]) if (r.error) throw r.error;
  // No phone to tell: looked at again tomorrow.
  if (!phones.count) return 0;
  const joined = new Map(mine.data!.map((m) => [m.group_id as string, Date.parse(m.joined_at)]));
  const toldAt = new Map(told.data!.map((t) => [t.group_id as string, Date.parse(t.told_at)]));
  // Told once, it is quiet for as long again.
  const open = nudges.filter(
    (n) =>
      joined.has(n.groupId) && now - (toldAt.get(n.groupId) ?? 0) >= n.unmet * DAY_MS - SLACK_MS,
  );
  if (open.length === 0) return 0;
  const events = await eventsWith(
    db,
    me,
    open.map((n) => n.groupId),
  );
  let sent = 0;
  for (const nudge of open) {
    const { groupId, unmet } = nudge;
    if (!isDue(unmet, joined.get(groupId)!, events.get(groupId) ?? [], now)) continue;
    const { data: members, error } = await db
      .from("group_members")
      .select("profile_id")
      .eq("group_id", groupId);
    if (error) throw error;
    const ids = members.map((m) => m.profile_id as string);
    // Alone in it there is nobody to meet.
    if (ids.length < 2) continue;
    const { busy } = await groupBusy(
      db,
      groupId,
      ids,
      new Date(now),
      new Date(now + (LAST_DAY + 2) * DAY_MS),
      { seenBy: me },
    );
    const taken = Object.values(busy)
      .flat()
      .map((b) => ({ start: Date.parse(b.start), end: Date.parse(b.end) }));
    const day = freeDay(nudge, taken, now);
    const { data: first, error: failed } = await db.rpc("nudge_rule_owner", {
      p_profile_id: me,
      p_group_id: groupId,
      p_day: day === null ? null : new Date(day).toISOString(),
      p_told_before: new Date(now - unmet * DAY_MS + SLACK_MS).toISOString(),
    });
    if (failed) throw failed;
    if (first) sent++;
  }
  return sent;
}

/** Everyone's rules that find a day, looked at once; answers how many were told. */
export async function checkNudges(db: Db, now = Date.now()): Promise<number> {
  let sent = 0;
  for (const { me, nudges } of await watching(db)) {
    try {
      sent += await nudgeOne(db, me, nudges, now);
    } catch (err) {
      // One person's trouble never stops the rest.
      console.error(`nudges: ${me} failed`, err);
    }
  }
  return sent;
}
