/**
 * Why someone can't make a vote's dates (#66, part 4): a kind and, if they
 * want, one short line they approved themselves. One per person per event.
 * Only whoever suggested the event reads it, and the person themself: the
 * events function's list is the one place it is handed out (readReasons), and
 * nobody else is even told that there is one.
 */
import { withoutDashes } from "./entries.ts";
import { HttpError } from "./http.ts";
import type { Db } from "./supabaseAdmin.ts";
import { cleanText } from "./text.ts";

export const REASON_KINDS = ["work", "family", "travel", "early", "late", "rest", "other"] as const;
export type ReasonKind = (typeof REASON_KINDS)[number];

/** The longest line, as the table has it. */
export const MAX_REASON_LENGTH = 80;

export interface DeclineReason {
  kind: ReasonKind;
  line: string | null;
}

export interface GivenReason extends DeclineReason {
  profileId: string;
}

/** A reason as sent, or null: "other" says nothing without a line. */
export function cleanReason(raw: unknown): DeclineReason | null {
  if (!raw || typeof raw !== "object") return null;
  const r = raw as Record<string, unknown>;
  const kind = REASON_KINDS.find((k) => k === r.kind);
  if (!kind) return null;
  const text = cleanText(r.line, MAX_REASON_LENGTH);
  const line = text === null ? null : withoutDashes(text).slice(0, MAX_REASON_LENGTH).trim();
  return kind === "other" && !line ? null : { kind, line: line || null };
}

/** Keeps the reason, in place of one given before. Only after a no to one of its dates. */
export async function saveReason(
  db: Pick<Db, "from">,
  proposalId: string,
  profileId: string,
  reason: DeclineReason,
): Promise<void> {
  const { data: no, error: noError } = await db
    .from("event_responses")
    .select("date_id, event_proposal_dates!inner(proposal_id)")
    .eq("profile_id", profileId)
    .eq("response", "declined")
    .eq("event_proposal_dates.proposal_id", proposalId)
    .limit(1);
  if (noError) throw noError;
  if (no.length === 0) {
    throw new HttpError(409, "You can only say why once you've said no to a date.");
  }
  const { error } = await db.from("event_decline_reasons").upsert(
    {
      proposal_id: proposalId,
      profile_id: profileId,
      ...reason,
      updated_at: new Date().toISOString(),
    },
    { onConflict: "proposal_id,profile_id" },
  );
  // No longer asked about the event (the foreign key): as if it weren't there.
  if (error?.code === "23503") throw new HttpError(404, "That event no longer exists.");
  if (error) throw error;
}

export async function removeReason(
  db: Pick<Db, "from">,
  proposalId: string,
  profileId: string,
): Promise<void> {
  const { error } = await db
    .from("event_decline_reasons")
    .delete()
    .eq("proposal_id", proposalId)
    .eq("profile_id", profileId);
  if (error) throw error;
}

/**
 * The reasons `profileId` may read, by event: everyone's on an event they
 * suggested (`mine`), and only their own on any other.
 */
export async function readReasons(
  db: Pick<Db, "from">,
  profileId: string,
  events: readonly { id: string; mine: boolean }[],
): Promise<Map<string, GivenReason[]>> {
  const out = new Map<string, GivenReason[]>();
  if (events.length === 0) return out;
  const { data, error } = await db
    .from("event_decline_reasons")
    .select("proposal_id, profile_id, kind, line")
    .in(
      "proposal_id",
      events.map((e) => e.id),
    );
  if (error) throw error;
  const mine = new Set(events.filter((e) => e.mine).map((e) => e.id));
  for (const r of data as {
    proposal_id: string;
    profile_id: string;
    kind: ReasonKind;
    line: string | null;
  }[]) {
    if (r.profile_id !== profileId && !mine.has(r.proposal_id)) continue;
    const list = out.get(r.proposal_id) ?? [];
    list.push({ profileId: r.profile_id, kind: r.kind, line: r.line });
    out.set(r.proposal_id, list);
  }
  return out;
}
