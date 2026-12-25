/**
 * The blind dates' own work (#311, _shared/blindDates.ts): on Sundays a day is
 * found for each group and those who can are asked; when it is time, the
 * answers are looked at, and with two or more on it becomes an event. Nothing
 * here says in the log who was asked or what anybody answered.
 */
import { agreedBusy, type AgreedEvent } from "../_shared/agreedBusy.ts";
import {
  blindSettings,
  drawDay,
  goodDays,
  LAST_AHEAD,
  looks,
  NEAR_DAYS,
  saysYes,
  type Span,
  stillFree,
} from "../_shared/blindDates.ts";
import { wakePhones } from "../_shared/phoneWakes.ts";
import { scoreDates } from "../_shared/rankDates.ts";
import type { Db } from "../_shared/supabaseAdmin.ts";
import { groupBusy } from "../groups/busy.ts";

const DAY_MS = 86_400_000;
/** Groups looked at per call, so none comes near an Edge Function's processor time; the next call is five minutes later. */
const GROUPS = 8;
const LOOKS = 20;

const spans = (blocks: readonly { start: string; end: string }[] | undefined): Span[] =>
  (blocks ?? []).map((b) => ({ start: Date.parse(b.start), end: Date.parse(b.end) }));

const random = () => crypto.getRandomValues(new Uint32Array(1))[0] / 2 ** 32;

/** What the group has agreed on, or null while it is voting: then it is planning already. */
async function planned(db: Db, groupId: string, now: number): Promise<Span[] | null> {
  const { data, error } = await db
    .from("event_proposals")
    .select(
      "status, settings, event_invitees(profile_id), " +
        "dates:event_proposal_dates(starts_at, ends_at, declined_at, created_at, chosen_at, event_responses(profile_id))",
    )
    .eq("group_id", groupId)
    .in("status", ["pending", "scheduled"])
    .eq("dates.event_responses.response", "declined");
  if (error) throw error;
  const events = data as unknown as (AgreedEvent & { status: string })[];
  const voting = events.some(
    (e) => e.status === "pending" && e.dates.some((d) => Date.parse(d.starts_at) > now),
  );
  if (voting) return null;
  const agreed = agreedBusy(
    events.filter((e) => e.status === "scheduled"),
    new Date(now),
    new Date(now + (LAST_AHEAD + NEAR_DAYS + 2) * DAY_MS),
  );
  return [...agreed.values()].flatMap(spans);
}

/** Finds this group a day and asks about it. False when there was none worth asking about. */
export async function askGroup(
  db: Db,
  groupId: string,
  now = Date.now(),
  chance = random,
): Promise<boolean> {
  const [members, earlier, closed] = await Promise.all([
    db.from("group_members").select("profile_id, prime_dates").eq("group_id", groupId),
    db.from("blind_dates").select("starts_at, ends_at").eq("group_id", groupId),
    planned(db, groupId, now),
  ]);
  if (members.error) throw members.error;
  if (earlier.error) throw earlier.error;
  if (closed === null) return false;
  const everyone = members.data.map((m) => m.profile_id as string);
  const wanting = members.data.filter((m) => m.prime_dates).map((m) => m.profile_id as string);
  const { busy, connected } = await groupBusy(
    db,
    groupId,
    everyone,
    new Date(now),
    new Date(now + (LAST_AHEAD + 2) * DAY_MS),
  );
  const known = wanting.filter((id) => connected[id]).map((id) => ({ id, busy: spans(busy[id]) }));
  const asked = earlier.data.map((b) => Date.parse(b.starts_at));
  // Never the same day twice.
  const days = goodDays(known, wanting.length, closed, now).filter(
    (d) => !asked.some((start) => Math.abs(start - d.start) < DAY_MS / 2),
  );
  if (days.length === 0) return false;
  // An exam the next morning makes a free evening much less of one (#119).
  const worth = await Promise.all(
    days.map(async (day) => {
      try {
        const { scores, counted } = await scoreDates(db, {
          groupId,
          members: day.can,
          profile: null,
          single: true,
          dates: [{ start: iso(day.start), end: iso(day.end) }],
        });
        return counted > 0 ? { ...day, value: day.value * (0.5 + scores[0] / 200) } : day;
      } catch (err) {
        console.error(`blind dates: group ${groupId}'s days couldn't be scored`, err);
        return day;
      }
    }),
  );
  const day = drawDay(worth, chance())!;
  const when = looks(now, day.start, chance());
  const { data: id, error } = await db.rpc("blind_ask", {
    p_group_id: groupId,
    p_starts_at: iso(day.start),
    p_ends_at: iso(day.end),
    p_people: day.can,
    p_first_look: when.first === null ? null : iso(when.first),
    p_last_look: iso(when.last),
  });
  if (error) throw error;
  return id !== null;
}

const iso = (ms: number) => new Date(ms).toISOString();

/** The groups whose turn it is this Sunday, a few at a time. Answers how many were asked. */
export async function askGroups(
  db: Db,
  groups: string[] | null,
  now = Date.now(),
): Promise<number> {
  if (groups?.length === 0) return 0;
  const { data, error } = await db.rpc("blind_claim_groups", {
    p_limit: GROUPS,
    p_before: iso(now - 2 * DAY_MS),
    p_groups: groups,
  });
  if (error) throw error;
  let asked = 0;
  for (const groupId of data as string[]) {
    try {
      if (await askGroup(db, groupId, now)) asked++;
    } catch (err) {
      console.error(`blind dates: group ${groupId} couldn't be asked`, err);
      // Taken up again by the next call.
      const { error: put } = await db.from("blind_date_groups").delete().eq("group_id", groupId);
      if (put) console.error("blind dates: the group wasn't put back", put);
    }
  }
  return asked;
}

interface Due {
  id: string;
  group_id: string;
  starts_at: string;
  ends_at: string;
  last_look: string;
  blind_date_people: { profile_id: string; answer: string | null }[];
}

/** One question's answers looked at. The event's id when it is on. */
export async function look(
  db: Db,
  due: Due,
  key: string,
  now = Date.now(),
): Promise<string | null> {
  const span = { start: Date.parse(due.starts_at), end: Date.parse(due.ends_at) };
  const said = await Promise.all(
    due.blind_date_people.map(async (p) => ({
      ...p,
      yes: await saysYes(p.answer, due.id, p.profile_id, key),
    })),
  );
  let going = said.filter((p) => p.yes);
  if (going.length >= 2) {
    const { data: members, error } = await db
      .from("group_members")
      .select("profile_id")
      .eq("group_id", due.group_id);
    if (error) throw error;
    const { busy } = await groupBusy(
      db,
      due.group_id,
      members.map((m) => m.profile_id as string),
      new Date(span.start),
      new Date(span.end),
    );
    going = going.filter((p) => stillFree(spans(busy[p.profile_id]), span));
  }
  if (going.length >= 2 && span.start > now) {
    const { data: eventId, error } = await db.rpc("blind_on", {
      p_id: due.id,
      p_going: going.map((p) => ({ id: p.profile_id, answer: p.answer })),
      p_settings: blindSettings(span.start),
    });
    if (error) throw error;
    // Null: an answer was changed this very moment. The next call looks again.
    return eventId as string | null;
  }
  if (Date.parse(due.last_look) <= now) {
    const { error } = await db.rpc("blind_over", { p_id: due.id });
    if (error) throw error;
  } else {
    const { error } = await db.from("blind_dates").update({ first_look: null }).eq("id", due.id);
    if (error) throw error;
  }
  return null;
}

/** Every question whose time it is. Answers the events that came of them, for the calendars. */
export async function lookAtAnswers(db: Db, key: string, now = Date.now()): Promise<string[]> {
  const { data, error } = await db
    .from("blind_dates")
    .select("id, group_id, starts_at, ends_at, last_look, blind_date_people(profile_id, answer)")
    .eq("status", "asking")
    // Quoted: a timestamp's ":" and "." are reserved inside PostgREST's or().
    .or(`first_look.lte."${iso(now)}",last_look.lte."${iso(now)}"`)
    .order("last_look")
    .limit(LOOKS);
  if (error) throw error;
  const events: string[] = [];
  // One after another: somebody on in two groups the same evening is busy by the second.
  for (const due of data as unknown as Due[]) {
    try {
      const eventId = await look(db, due, key, now);
      if (eventId) events.push(eventId);
    } catch (err) {
      console.error(`blind date ${due.id} couldn't be looked at`, err);
    }
  }
  return events;
}

/** A quarter to five on Sundays: the groups' phones woken (#309), so their calendars are fresh. */
export async function wakeGroups(db: Db, groups: string[] | null): Promise<number> {
  if (groups?.length === 0) return 0;
  let query = db
    .from("group_members")
    .select("profile_id, friend_groups!inner(hidden)")
    .eq("prime_dates", true)
    .eq("friend_groups.hidden", false);
  if (groups) query = query.in("group_id", groups);
  const { data, error } = await query;
  if (error) throw error;
  return await wakePhones(db, [...new Set(data.map((m) => m.profile_id as string))]);
}
