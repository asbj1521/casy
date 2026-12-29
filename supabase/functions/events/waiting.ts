/**
 * The number on the app's icon (#345): how much in Aftaler waits for someone's
 * answer. The app counts the same itself when it is open (HomeModel's
 * `badges.events`), and sets it right then; this is the count a notification
 * brings while it is closed. Never news: a date that is found waits for nobody.
 *
 * Votes follow the app's `needsYourAnswer`, tied to it by the cases in
 * supabase/testdata/waitingCases.json.
 */
import type { Db } from "../_shared/supabaseAdmin.ts";
import { openAsks } from "./asks.ts";

export interface WaitingVote {
  status: string;
  mode: string;
  event_proposal_dates: {
    starts_at: string;
    event_responses: { profile_id: string; response: string }[];
  }[];
}

/** Whether a vote has a date to come that `me` hasn't answered. */
export function voteWaits(event: WaitingVote, me: string, now: number): boolean {
  return (
    event.status === "pending" &&
    event.mode === "vote" &&
    event.event_proposal_dates.some(
      (d) => Date.parse(d.starts_at) > now && !d.event_responses.some((a) => a.profile_id === me),
    )
  );
}

/** Votes to answer, blind dates on without them, and events they are asked to. */
export async function waitingFor(db: Db, me: string, now = Date.now()): Promise<number> {
  const [votes, blind, asks] = await Promise.all([
    db
      .from("event_proposals")
      .select(
        "status, mode, friend_groups!inner(group_members!inner(profile_id)), " +
          "event_proposal_dates(starts_at, event_responses(profile_id, response)), " +
          "mine:event_invitees!inner(profile_id)",
      )
      .eq("status", "pending")
      .eq("mode", "vote")
      // As the list: only what they are invited to, in groups they are still in.
      .eq("friend_groups.group_members.profile_id", me)
      .eq("mine.profile_id", me),
    db
      .from("blind_date_people")
      .select("blind_id, blind_dates!inner(status, starts_at)")
      .eq("profile_id", me)
      .eq("blind_dates.status", "on")
      .gt("blind_dates.starts_at", new Date(now).toISOString()),
    openAsks(db, me, now),
  ]);
  if (votes.error) throw votes.error;
  if (blind.error) throw blind.error;
  const waiting = (votes.data as unknown as WaitingVote[]).filter((e) => voteWaits(e, me, now));
  return waiting.length + blind.data.length + asks.length;
}
