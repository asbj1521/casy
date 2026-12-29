/**
 * "Er du med fredag?" (#342): events whose date is set that somebody on them has asked the
 * caller to. Until they say yes they are no part of the event (the event_asks table), so
 * these are a list of their own, with what it is, when, and who is coming.
 */
import { currentDate, type EventMode } from "../_shared/events.ts";
import { NO_NAME, shownName, type Lang } from "../_shared/i18n.ts";
import { pictureLinks } from "../_shared/pictures.ts";
import { ruleOf, seriesTimes } from "../_shared/series.ts";
import type { Db } from "../_shared/supabaseAdmin.ts";

interface AskRow {
  asked_by: string | null;
  date_id: string;
  event_proposal_dates: {
    event_proposals: {
      id: string;
      title: string;
      place: string | null;
      note: string | null;
      settings: { kind?: string; repeat?: unknown; timeZone?: string };
      mode: EventMode;
      friend_groups: { id: string; name: string };
      event_invitees: { profile_id: string }[];
      event_proposal_dates: {
        id: string;
        starts_at: string;
        ends_at: string;
        declined_at: string | null;
        created_at: string;
        chosen_at: string | null;
      }[];
    };
  };
}

/** What someone is asked and hasn't said no to; what is over, called off or moved since is left out. */
export async function openAsks(db: Db, profileId: string, now = Date.now()) {
  const { data, error } = await db
    .from("event_asks")
    .select(
      "asked_by, date_id, event_proposal_dates!inner(event_proposals!inner(id, title, place, note, " +
        "settings, mode, friend_groups!inner(id, name, group_members!inner(profile_id)), " +
        "event_invitees(profile_id), " +
        "event_proposal_dates(id, starts_at, ends_at, declined_at, created_at, chosen_at)))",
    )
    .eq("profile_id", profileId)
    .is("declined_at", null)
    .eq("event_proposal_dates.event_proposals.status", "scheduled")
    .eq("event_proposal_dates.event_proposals.friend_groups.group_members.profile_id", profileId);
  if (error) throw error;

  return (data as unknown as AskRow[]).flatMap((row) => {
    const event = row.event_proposal_dates.event_proposals;
    const date = currentDate(event.event_proposal_dates, event.mode);
    // About another date than the one it is on now.
    if (date?.id !== row.date_id) return [];
    if (event.event_invitees.some((i) => i.profile_id === profileId)) return [];
    let [start, end] = [Date.parse(date.starts_at), Date.parse(date.ends_at)];
    if (event.settings.repeat) {
      // A repeating one is asked about from its next time on.
      const times = seriesTimes(
        start,
        end,
        now,
        event.settings.timeZone,
        ruleOf(event.settings.repeat),
      );
      ({ start, end } = times[0]);
    } else if (start <= now) return [];
    return [{ by: row.asked_by, event, start, end }];
  });
}

/** The same as the app shows them, soonest first. */
export async function listAsks(db: Db, profileId: string, lang: Lang, now = Date.now()) {
  const asks = await openAsks(db, profileId, now);
  if (asks.length === 0) return [];

  const people = new Set(asks.flatMap((a) => a.event.event_invitees.map((i) => i.profile_id)));
  for (const a of asks) if (a.by) people.add(a.by);
  const { data: names, error: namesErr } = await db
    .from("profiles")
    .select("id, display_name, avatar_path")
    .in("id", [...people]);
  if (namesErr) throw namesErr;
  const pictures = await pictureLinks(
    db,
    names.map((n) => n.avatar_path as string | null),
  );
  const byId = new Map(names.map((n) => [n.id as string, n]));
  const nameOf = (id: string | null) =>
    shownName((id && (byId.get(id)?.display_name as string | null)) || NO_NAME, lang);

  return asks
    .sort((a, b) => a.start - b.start)
    .map(({ by, event, start, end }) => ({
      id: event.id,
      group: { id: event.friend_groups.id, name: event.friend_groups.name },
      title: event.title,
      place: event.place,
      note: event.note,
      settings: event.settings,
      start: new Date(start).toISOString(),
      end: new Date(end).toISOString(),
      askedBy: nameOf(by),
      people: event.event_invitees
        .map(({ profile_id: id }) => ({
          profileId: id,
          name: nameOf(id),
          avatarUrl: pictures.get((byId.get(id)?.avatar_path as string | null) ?? "") ?? null,
        }))
        .sort((a, b) => a.name.localeCompare(b.name)),
    }));
}
