/**
 * Sending what the push queue holds (#139), called by the push function when
 * the database says something was queued (see the push_notifications
 * migration for what queues what). Each claimed row is written in the
 * language of each phone it goes to and sent; a row Apple could not be
 * reached for is put back, twice at most.
 */
import { type ApnsKey, deliver, type PushAnswerKind } from "./apns.ts";
import { type PushFacts, composePush, type PushTopic } from "./pushText.ts";
import type { Db } from "./supabaseAdmin.ts";

/** Tries a notification gets in all: the first, and two more if Apple can't be reached. */
const MAX_ATTEMPTS = 3;
/** Rows taken at a time. */
const BATCH = 50;

/** A claimed row of push_queue. */
export interface QueueRow {
  id: number;
  profile_id: string;
  kind: string;
  topic: PushTopic;
  proposal_id: string | null;
  group_id: string | null;
  actor_name: string | null;
  /** A weekly event's week (#94), for its two topics; the day a rule found (#299). */
  week_at?: string | null;
  /** The friend who said yes to sharing calendars (#306). */
  friend_id?: string | null;
  /** The name of an event that is deleted (#320), as there is none to look it up in. */
  event_title?: string | null;
  /** The blind date (#311) it is about. */
  blind_id?: string | null;
  attempts: number;
}

interface Device {
  token: string;
  environment: "production" | "sandbox" | null;
  lang: "da" | "en";
  /** Its app has the page a blind date (#311) opens. */
  knows_blind?: boolean;
  /**
   * Its app has "Er du med?" for an event whose date is set (#342). No released app has that
   * without setting the icon's number right itself (#345), so only these get one: on an older
   * app it would never go away.
   */
  knows_asks?: boolean;
}

/** events/readyYes.ts, handed in by the push function. */
export type ReadyIn = (
  db: Db,
  me: string,
  proposalId: string,
) => Promise<{ ready: string[]; of: number }>;

/** What a notification can be answered with, and the one date it is about (#344). */
export interface ToAnswer {
  only?: PushFacts["only"];
  buttons?: { kind: PushAnswerKind; dates?: string[] };
}

/** events/pushAnswer.ts, handed in by the push function; `ready` as `ReadyIn` found them. */
export type AnswerIn = (
  db: Db,
  row: QueueRow,
  ready: readonly string[],
  now?: number,
) => Promise<ToAnswer>;

/** events/waiting.ts, handed in by the push function: the number on the icon (#345). */
export type WaitingIn = (db: Db, me: string) => Promise<number>;

/** Without it the icon's number stays as it is. */
async function badgeFor(db: Db, row: QueueRow, waitingIn: WaitingIn) {
  try {
    return await waitingIn(db, row.profile_id);
  } catch (err) {
    console.error(`push row ${row.id}: what waits could not be counted`, err);
    return undefined;
  }
}

/** Without it the notification has no buttons, and a tap opens it as always. */
async function answerFor(db: Db, row: QueueRow, answerIn: AnswerIn, ready: readonly string[]) {
  try {
    return await answerIn(db, row, ready);
  } catch (err) {
    console.error(`push row ${row.id}: no buttons could be found`, err);
    return {};
  }
}

/** Only for new dates to answer; without it the notification says what it always has. */
async function readyFor(db: Db, row: QueueRow, readyIn: ReadyIn) {
  if (!row.proposal_id || (row.topic !== "invited" && row.topic !== "new_dates")) return undefined;
  try {
    return await readyIn(db, row.profile_id, row.proposal_id);
  } catch (err) {
    console.error(`push row ${row.id}: no yes could be made ready`, err);
    return undefined;
  }
}

/** The event's name and chosen date, read once for a row. */
async function eventFacts(db: Db, proposalId: string) {
  const { data, error } = await db
    .from("event_proposals")
    .select("title, blind_id, settings, event_proposal_dates(starts_at, ends_at, chosen_at)")
    .eq("id", proposalId)
    .maybeSingle();
  if (error) throw error;
  if (!data) return null;
  const dates = (data.event_proposal_dates ?? []) as {
    starts_at: string;
    ends_at: string;
    chosen_at: string | null;
  }[];
  const settings = data.settings as { kind?: PushFacts["kind"]; timeZone?: string } | null;
  const chosen = dates.find((d) => d.chosen_at !== null);
  return {
    title: data.title as string,
    chosenAt: chosen ? Date.parse(chosen.starts_at) : null,
    chosenEnd: chosen ? Date.parse(chosen.ends_at) : null,
    kind: settings?.kind ?? null,
    zone: settings?.timeZone ?? null,
    blind: !!data.blind_id,
  };
}

async function groupName(db: Db, groupId: string): Promise<string | null> {
  const { data, error } = await db
    .from("friend_groups")
    .select("name")
    .eq("id", groupId)
    .maybeSingle();
  if (error) throw error;
  return (data?.name as string | undefined) ?? null;
}

/** Said of the date an event is on, so not once it has none. */
const ABOUT_ITS_DATE = new Set<PushTopic>(["decided", "moved", "ask_in", "clash"]);

/** Whether the thing a notification is about still exists and still says it. */
function stillTrue(row: QueueRow, event: { chosenAt: number | null } | null): boolean {
  if (row.proposal_id && !event) return false;
  // "The date is set" with no date chosen any more (it was reopened since).
  if (ABOUT_ITS_DATE.has(row.topic) && event?.chosenAt == null) return false;
  return true;
}

/**
 * Send what is waiting. Answers how many notifications went to how many
 * phones, and how many were dropped (nothing to say any more, or no phone).
 */
export async function drainQueue(
  db: Db,
  key: ApnsKey,
  /** How many of a vote's dates someone's own yes is ready for (#299). */
  readyIn: ReadyIn = () => Promise.resolve({ ready: [], of: 0 }),
  /** Which buttons it gets (#344). */
  answerIn: AnswerIn = () => Promise.resolve({}),
  /** How much waits for their answer (#345). */
  waitingIn?: WaitingIn,
): Promise<{ claimed: number; sent: number; dropped: number }> {
  let claimed = 0;
  let sent = 0;
  let dropped = 0;

  for (;;) {
    const { data, error } = await db.rpc("push_claim", { p_limit: BATCH });
    if (error) throw error;
    const rows = (data ?? []) as QueueRow[];
    if (rows.length === 0) break;
    claimed += rows.length;

    for (const row of rows) {
      try {
        const [event, group, devices] = await Promise.all([
          row.proposal_id ? eventFacts(db, row.proposal_id) : null,
          row.group_id ? groupName(db, row.group_id) : null,
          db
            .from("push_devices")
            .select("token, environment, lang, knows_blind, knows_asks")
            .eq("profile_id", row.profile_id),
        ]);
        if (devices.error) throw devices.error;
        const phones = ((devices.data ?? []) as Device[]).filter(
          (phone) =>
            (!row.blind_id || phone.knows_blind) && (row.topic !== "ask_in" || phone.knows_asks),
        );
        if (phones.length === 0 || !stillTrue(row, event)) {
          dropped++;
          continue;
        }
        const yes = await readyFor(db, row, readyIn);
        const [{ only, buttons }, badge] = await Promise.all([
          answerFor(db, row, answerIn, yes?.ready ?? []),
          waitingIn && phones.some((p) => p.knows_asks) ? badgeFor(db, row, waitingIn) : undefined,
        ]);
        const facts: PushFacts = {
          topic: row.topic,
          proposalId: row.proposal_id,
          actorName: row.actor_name,
          eventTitle: event?.title ?? row.event_title ?? null,
          groupName: group,
          groupId: row.group_id,
          friendId: row.friend_id ?? null,
          chosenAt: event?.chosenAt ?? null,
          chosenEnd: event?.chosenEnd ?? null,
          kind: event?.kind ?? null,
          zone: event?.zone ?? null,
          weekAt: row.week_at ? Date.parse(row.week_at) : null,
          blindId: row.blind_id ?? null,
          blind: event?.blind ?? false,
          yes: yes && { ready: yes.ready.length, of: yes.of },
          only,
          answer: buttons && { ...buttons, who: row.profile_id },
        };
        let reached = false;
        let unreachable = false;
        for (const phone of phones) {
          const outcome = await deliver(
            phone.token,
            phone.environment,
            { ...composePush(facts, phone.lang), badge: phone.knows_asks ? badge : undefined },
            key,
          );
          if (outcome.result === "sent") {
            reached = true;
            if (outcome.environment !== phone.environment) {
              await db
                .from("push_devices")
                .update({ environment: outcome.environment })
                .eq("token", phone.token);
            }
          } else if (outcome.result === "gone") {
            await db.from("push_devices").delete().eq("token", phone.token);
          } else {
            unreachable = true;
            console.warn(`push ${row.topic} to ${row.profile_id} failed: ${outcome.reason}`);
          }
        }
        if (reached) sent++;
        else if (unreachable && row.attempts + 1 < MAX_ATTEMPTS) {
          await db.from("push_queue").insert({
            profile_id: row.profile_id,
            kind: row.kind,
            topic: row.topic,
            proposal_id: row.proposal_id,
            group_id: row.group_id,
            actor_name: row.actor_name,
            week_at: row.week_at ?? null,
            friend_id: row.friend_id ?? null,
            event_title: row.event_title ?? null,
            blind_id: row.blind_id ?? null,
            attempts: row.attempts + 1,
          });
        } else dropped++;
      } catch (err) {
        // One row's trouble never stops the rest; it is not sent again.
        dropped++;
        console.error(`push row ${row.id} (${row.topic}) failed`, err);
      }
    }
    if (rows.length < BATCH) break;
  }
  return { claimed, sent, dropped };
}

/** Whether two secrets are equal, in time that doesn't depend on where they differ. */
export function sameSecret(a: string, b: string): boolean {
  const x = new TextEncoder().encode(a);
  const y = new TextEncoder().encode(b);
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  return diff === 0;
}
