/**
 * What a notification can be answered with, straight from the lock screen
 * (#344): which buttons it gets, and the one date a vote asks about, so the
 * text can say it. The app has the buttons themselves (PushAnswer.swift); here
 * is only which of them fit, and what they answer.
 *
 * A button can't warn as the app does, so there are none where the app may
 * have had something to say: the person is busy then as far as we know (an
 * all-day event nobody can tell about included), their calendar is outdated,
 * or something important of theirs is near. A tap opens the vote as always.
 * Nor for what repeats, as that is more than the one date.
 */
import { impactOn, strongestClash } from "../_shared/dayScores.ts";
import { cleanProfile } from "../_shared/profileAi.ts";
import type { AnswerIn, ToAnswer } from "../_shared/pushQueue.ts";
import { factsOfMembers } from "../_shared/rankDates.ts";
import type { Db } from "../_shared/supabaseAdmin.ts";
import { groupBusy } from "../groups/busy.ts";
import { EVENT, type EventRow, membersOf, openDates } from "./ruleNotes.ts";

interface Span {
  start: number;
  end: number;
}

const spanOf = (d: { starts_at: string; ends_at: string }): Span => ({
  start: Date.parse(d.starts_at),
  end: Date.parse(d.ends_at),
});

/** Whether the app would have nothing to warn `me` of on this date. */
async function nothingToSay(
  db: Db,
  me: string,
  groupId: string,
  date: Span,
  impact: unknown = null,
  single = true,
): Promise<boolean> {
  const [members, [facts]] = await Promise.all([
    membersOf(db, [groupId]),
    factsOfMembers(db, [me]),
  ]);
  const profile = impact ? cleanProfile(impact) : null;
  if (strongestClash(impactOn(profile, date, single), facts)) return false;
  const everyone = [...new Set([...(members.get(groupId) ?? []), me])];
  const { busy, outdated, truncated } = await groupBusy(
    db,
    groupId,
    everyone,
    new Date(date.start),
    new Date(date.end),
    { maybe: true },
  );
  if (truncated || outdated[me]) return false;
  return !busy[me].some(
    (b) =>
      b.priority !== "skip" && Date.parse(b.start) < date.end && Date.parse(b.end) > date.start,
  );
}

async function aboutVote(
  db: Db,
  me: string,
  proposalId: string,
  ready: readonly string[],
  now: number,
): Promise<ToAnswer> {
  const { data, error } = await db
    .from("event_proposals")
    .select(EVENT)
    .eq("id", proposalId)
    .maybeSingle();
  if (error) throw error;
  const event = data as unknown as EventRow | null;
  const settings = event?.settings as { kind?: string; repeat?: unknown } | null;
  if (!event || event.status !== "pending" || settings?.repeat) return {};
  const open = openDates(event, now);
  if (open.length === 0) return {};
  const { data: mine, error: mineErr } = await db
    .from("event_responses")
    .select("date_id")
    .eq("profile_id", me)
    .in(
      "date_id",
      open.map((d) => d.id),
    );
  if (mineErr) throw mineErr;
  const answered = new Set(mine.map((r) => r.date_id as string));
  const left = open.filter((d) => !answered.has(d.id));
  const only = left.length === 1 ? spanOf(left[0]) : undefined;
  // Their rule has a yes ready for every date (#299): it was only made ready where they are free.
  if (left.length > 0 && left.every((d) => ready.includes(d.id))) {
    return { only, buttons: { kind: "ready", dates: left.map((d) => d.id) } };
  }
  if (!only) return {};
  const quiet = await nothingToSay(
    db,
    me,
    event.group_id,
    only,
    event.impact,
    settings?.kind === "single",
  );
  return quiet ? { only, buttons: { kind: "vote", dates: [left[0].id] } } : { only };
}

async function aboutAsk(db: Db, me: string, proposalId: string, now: number): Promise<ToAnswer> {
  const { data, error } = await db
    .from("event_proposals")
    .select(EVENT)
    .eq("id", proposalId)
    .maybeSingle();
  if (error) throw error;
  const event = data as unknown as EventRow | null;
  const settings = event?.settings as { kind?: string; repeat?: unknown } | null;
  if (!event || settings?.repeat) return {};
  const [date] = openDates(event, now);
  if (event.status !== "scheduled" || !date) return {};
  const single = settings?.kind === "single";
  return (await nothingToSay(db, me, event.group_id, spanOf(date), event.impact, single))
    ? { buttons: { kind: "ask" } }
    : {};
}

async function aboutBlind(db: Db, me: string, blindId: string, now: number): Promise<ToAnswer> {
  const { data, error } = await db
    .from("blind_dates")
    .select("group_id, starts_at, ends_at, status")
    .eq("id", blindId)
    .maybeSingle();
  if (error) throw error;
  if (!data || data.status !== "asking") return {};
  const date = spanOf(data as { starts_at: string; ends_at: string });
  if (date.start <= now) return {};
  return (await nothingToSay(db, me, data.group_id as string, date))
    ? { buttons: { kind: "blind" } }
    : {};
}

/** Which buttons a queued notification gets, and the date it is about when a vote has one left. */
export const answerIn: AnswerIn = async (db, row, ready, now = Date.now()) => {
  const me = row.profile_id;
  switch (row.topic) {
    case "invited":
    case "new_dates":
    case "reminder":
    case "deadline":
      return row.proposal_id ? await aboutVote(db, me, row.proposal_id, ready, now) : {};
    case "ask_in":
      return row.proposal_id ? await aboutAsk(db, me, row.proposal_id, now) : {};
    // That they are busy is what it says: there is only one thing to answer.
    case "clash":
      return { buttons: { kind: "clash" } };
    case "blind_ask":
      return row.blind_id ? await aboutBlind(db, me, row.blind_id, now) : {};
    default:
      return {};
  }
};
