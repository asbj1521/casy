/** The events function's list: every event the caller is in, as the page shows them (#160, split out of index.ts). */
import { type GivenReason, readReasons } from "../_shared/declineReasons.ts";
import { currentDate, type EventMode } from "../_shared/events.ts";
import { pictureLinks } from "../_shared/pictures.ts";
import { cleanProfile } from "../_shared/profileAi.ts";
import { type Db } from "../_shared/supabaseAdmin.ts";
import { type Ready, readyYes } from "./readyYes.ts";
import { ruleNotes, RULES, type RulesRow } from "./ruleNotes.ts";
import { sharesOf } from "../_shared/calendarShares.ts";
import { NO_NAME, shownName, type Lang } from "../_shared/i18n.ts";

/** How many events the list returns, newest first. Plenty for a person's groups. */
export const LIST_LIMIT = 100;

export type DateRow = {
  id: string;
  starts_at: string;
  ends_at: string;
  declined_by: string | null;
  declined_at: string | null;
  created_at: string;
  chosen_at: string | null;
  event_responses: { profile_id: string; response: string }[];
  /** How well the date suits the group by their important events, 0 to 100 (#119). */
  match_score: number | null;
  /** Members asked to it once it was set (#342), and whether they said no. */
  event_asks: { profile_id: string; declined_at: string | null }[];
};

export type ProposalRow = {
  id: string;
  group_id: string;
  created_by: string | null;
  title: string;
  /** The blind date (#311) it came from, and whether someone has written what they will do. */
  blind_id: string | null;
  blind_named: boolean;
  place: string | null;
  note: string | null;
  settings: { kind?: string; repeat?: unknown; timeZone?: string } | null;
  status: string;
  mode: EventMode;
  answer_by: string | null;
  /** When its suggester last reminded those still to answer ("Påmind"). */
  reminded_at: string | null;
  /** What the event is likely to cause (#113); null when none came with it. */
  impact: unknown;
  created_at: string;
  updated_at: string;
  friend_groups: { name: string } | null;
  event_proposal_dates: DateRow[];
  event_invitees: { profile_id: string }[];
  /** A weekly event's weeks with something to say (#94). */
  event_series_weeks: { starts_at: string; ends_at: string; cant: string[]; cancelled: boolean }[];
};

export type WriteRow = {
  wanted: boolean;
  added: boolean;
  last_error: string | null;
  gone_at: string | null;
  on_phone: boolean;
  source_id: string | null;
};

/**
 * `onPhone`: the calendar is on a phone, whose app adds it when it next runs (#105).
 * `calendarId`: which of their calendars it is in, as each event may have its own (#338);
 * null once that calendar is gone.
 */
export type MyCalendar =
  | { state: "added"; calendarId: string | null }
  | { state: "gone" }
  | { state: "adding"; error: string | null; onPhone: boolean; calendarId: string | null }
  | null;

/**
 * Every event the caller was invited to, in groups they are still in, or
 * just the one with the id `only`.
 *
 * Three round trips whatever the number of events: the events with everyone
 * invited, their dates and the answers to them embedded, what is the caller's
 * own, and the names. Embedded, as the database hands back at most 1,000 rows
 * per question and counts only the events (#317).
 */
export async function listEvents(
  db: Db,
  profileId: string,
  callerName: string,
  lang: Lang,
  only?: string,
) {
  let query = db
    .from("event_proposals")
    .select(
      "id, group_id, created_by, title, blind_id, blind_named, place, note, settings, status, mode, answer_by, " +
        "reminded_at, impact, " +
        "created_at, " +
        "updated_at, friend_groups!inner(name, group_members!inner(profile_id)), " +
        "event_proposal_dates(id, starts_at, ends_at, declined_by, declined_at, created_at, " +
        "chosen_at, match_score, event_responses(profile_id, response), " +
        "event_asks(profile_id, declined_at)), " +
        "event_series_weeks(starts_at, ends_at, cant, cancelled), " +
        "mine:event_invitees!inner(profile_id), event_invitees(profile_id)",
    )
    // Only in groups they are still in.
    .eq("friend_groups.group_members.profile_id", profileId)
    // Only events this person was asked about: `mine` is their own row, and
    // everyone invited is embedded beside it.
    .eq("mine.profile_id", profileId);
  if (only) query = query.eq("id", only);
  const { data: rows, error: rowsErr } = await query
    .order("updated_at", { ascending: false })
    .limit(LIST_LIMIT);
  if (rowsErr) throw rowsErr;
  const proposals = rows as unknown as ProposalRow[];
  if (proposals.length === 0) return [];

  const proposalIds = proposals.map((p) => p.id);
  const current = new Map(
    proposals.map((p) => [p.id, currentDate(p.event_proposal_dates, p.mode)]),
  );
  // Whether Casy put each event into the caller's own calendar, and what else
  // is only theirs: none needs another, so all are asked at once. Every accept
  // and decline waits on this list.
  const [writes, reasons, own, shares, hostless, clashes] = await Promise.all([
    db
      .from("calendar_event_writes")
      .select("proposal_id, wanted, added, last_error, gone_at, on_phone, source_id")
      .eq("profile_id", profileId)
      .in("proposal_id", proposalIds),
    // Why people can't (#66): your own, and everyone's on what you suggested.
    readReasons(
      db,
      profileId,
      proposals.map((p) => ({ id: p.id, mine: p.created_by === profileId })),
    ),
    // Your own rules, for the notes and the yes that is ready below.
    db.from("personal_rules").select(RULES).eq("profile_id", profileId).maybeSingle(),
    // Who can't make a week comes from their calendar, so only friends are named (#334).
    proposals.some((p) => p.event_series_weeks.some((w) => w.cant.length > 0))
      ? sharesOf(db, profileId)
      : null,
    // Whose suggester is gone (#339): anyone left does what only they could.
    db.rpc("events_without_host", { p_ids: proposalIds }),
    // Something new in your own calendar at the same time (#343), until you have said you
    // still come.
    db
      .from("event_clashes")
      .select("date_id")
      .eq("profile_id", profileId)
      .eq("clashing", true)
      .not("told_at", "is", null)
      .is("kept_at", null),
  ]);
  if (clashes.error) throw clashes.error;
  const clashing = new Set(clashes.data.map((c) => c.date_id as string));
  if (hostless.error) throw hostless.error;
  const gone = new Set((hostless.data ?? []) as string[]);
  if (own.error) throw own.error;
  const mine = own.data as unknown as RulesRow | null;
  if (writes.error) throw writes.error;

  const writeOf = new Map(writes.data.map((w) => [w.proposal_id, w]));
  const inviteesOf = new Map(
    proposals.map((p) => [p.id, p.event_invitees.map((i) => i.profile_id)]),
  );
  const answerOf = new Map(
    proposals
      .flatMap((p) => p.event_proposal_dates)
      .flatMap((d) => d.event_responses.map((a) => [`${d.id}:${a.profile_id}`, a.response])),
  );

  const peopleIds = new Set<string>();
  for (const p of proposals) {
    for (const id of inviteesOf.get(p.id) ?? []) peopleIds.add(id);
    if (p.created_by) peopleIds.add(p.created_by);
    for (const d of p.event_proposal_dates) if (d.declined_by) peopleIds.add(d.declined_by);
  }
  const { data: names, error: namesErr } = await db
    .from("profiles")
    .select("id, display_name, avatar_path")
    .in("id", [...peopleIds]);
  if (namesErr) throw namesErr;
  // Everyone's profile picture (#187), linked in one call.
  const pictures = await pictureLinks(
    db,
    names.map((n) => n.avatar_path as string | null),
  );
  const avatarById = new Map<string, string>();
  for (const n of names) {
    const link = n.avatar_path ? pictures.get(n.avatar_path as string) : undefined;
    if (link) avatarById.set(n.id, link);
  }
  const nameById = new Map<string, string>();
  for (const n of names) if (n.display_name) nameById.set(n.id, n.display_name);
  const nameOf = (id: string | null) =>
    shownName(
      !id ? NO_NAME : (nameById.get(id) ?? (id === profileId ? callerName : NO_NAME)),
      lang,
    );
  // Your own rules on these dates (#293, #296): one that now says no, a question, what you
  // wanted to know. Yours alone.
  const [notes, ready] = await Promise.all([
    ruleNotes(db, profileId, mine, proposals, inviteesOf, answerOf, nameOf, lang),
    // The dates their yes is ready for (#299). Without it the vote is answered as any other.
    readyYes(db, profileId, mine, proposals, inviteesOf, answerOf).catch((err) => {
      console.error("events: no yes could be made ready", err);
      return new Map<string, Ready>();
    }),
  ]);

  return proposals.map((p) => {
    const date = current.get(p.id) ?? null;
    const write = writeOf.get(p.id);
    const invited = inviteesOf.get(p.id) ?? [];
    return {
      id: p.id,
      group: { id: p.group_id, name: p.friend_groups?.name ?? "A group" },
      title: p.title,
      ...(p.blind_id ? { blind: { id: p.blind_id, named: p.blind_named } } : {}),
      place: p.place,
      note: p.note,
      settings: p.settings,
      status: p.status,
      mode: p.mode,
      answerBy: p.answer_by,
      remindedAt: p.reminded_at,
      // Read through the same cleaner as when it came in, so a profile
      // stored by an older version answers in today's shape.
      impact: p.impact ? cleanProfile(p.impact) : null,
      createdBy: {
        id: p.created_by,
        name: nameOf(p.created_by),
        isYou: p.created_by === profileId,
        // Left out while they are there, as an older app expects.
        ...(gone.has(p.id) ? { gone: true } : {}),
      },
      createdAt: p.created_at,
      updatedAt: p.updated_at,
      currentDate: date ? { id: date.id, start: date.starts_at, end: date.ends_at } : null,
      invitees: invited
        .map((id) => ({
          profileId: id,
          name: nameOf(id),
          isYou: id === profileId,
          avatarUrl: avatarById.get(id) ?? null,
          response: date ? (answerOf.get(`${date.id}:${id}`) ?? null) : null,
        }))
        // You first, then everyone else by name.
        .sort((a, b) => Number(b.isYou) - Number(a.isYou) || a.name.localeCompare(b.name)),
      declinedDates: p.event_proposal_dates
        .filter((d) => d.declined_at !== null)
        .sort((a, b) => Date.parse(a.created_at) - Date.parse(b.created_at))
        .map((d) => ({ start: d.starts_at, end: d.ends_at, declinedBy: nameOf(d.declined_by) })),
      // A vote's dates, soonest first, each with the answers of everyone
      // still invited (by profile id). Empty for a single-date event.
      candidates:
        p.mode === "vote"
          ? [...p.event_proposal_dates]
              .sort((a, b) => Date.parse(a.starts_at) - Date.parse(b.starts_at))
              .map((d) => ({
                id: d.id,
                start: d.starts_at,
                end: d.ends_at,
                // How well it suits the group by their important events (#119).
                matchScore: d.match_score,
                answers: Object.fromEntries(
                  invited.flatMap((id) => {
                    const answer = answerOf.get(`${d.id}:${id}`);
                    return answer ? [[id, answer]] : [];
                  }),
                ),
              }))
          : [],
      myCalendar: myCalendarState(write),
      // Why they can't, while they still have a no among the dates.
      ...someReasons(
        (reasons.get(p.id) ?? []).filter((r) =>
          p.event_proposal_dates.some((d) => answerOf.get(`${d.id}:${r.profileId}`) === "declined"),
        ),
      ),
      ...(notes.get(p.id)?.ruleNotes.length ? { ruleNotes: notes.get(p.id)!.ruleNotes } : {}),
      ...(notes.get(p.id)?.ruleAsks.length ? { ruleAsks: notes.get(p.id)!.ruleAsks } : {}),
      ...(ready.get(p.id)?.dates.length ? { ruleYes: ready.get(p.id)!.dates } : {}),
      // Their rule has a yes, but nothing tells us whether they are free.
      ...(ready.get(p.id)?.off ? { ruleYesOff: ready.get(p.id)!.off } : {}),
      ...(p.status === "scheduled" && date ? asked(date.event_asks, invited) : {}),
      ...(p.status === "scheduled" && date && clashing.has(date.id) ? { clash: true } : {}),
      // Weekly (#94): the coming weeks someone can't make (named) or that are off.
      ...(p.event_series_weeks.length > 0
        ? {
            seriesWeeks: [...p.event_series_weeks]
              .sort((a, b) => Date.parse(a.starts_at) - Date.parse(b.starts_at))
              .map((w) => ({
                start: w.starts_at,
                end: w.ends_at,
                cant: cantNames(
                  w.cant,
                  (id) => id === profileId || shares?.get(id) === "on",
                  nameOf,
                  lang,
                ),
                cancelled: w.cancelled,
              })),
          }
        : {}),
    };
  });
}

/** Who can't make a week: friends by name, and one "someone" for however many others there are. */
export function cantNames(
  cant: string[],
  isShown: (id: string) => boolean,
  nameOf: (id: string) => string,
  lang: Lang,
): string[] {
  const named = cant.filter(isShown).map(nameOf);
  return named.length === cant.length ? named : [...named, shownName(NO_NAME, lang)];
}

/**
 * The event in the caller's own calendar: "added", "adding" (wanted, not
 * there yet, with the last failure if any), "gone" (added, then deleted by
 * hand), or null when Casy hasn't been asked.
 */
export function myCalendarState(write: WriteRow | undefined): MyCalendar {
  if (!write) return null;
  if (!write.wanted) return write.gone_at && !write.added ? { state: "gone" } : null;
  return write.added
    ? { state: "added", calendarId: write.source_id }
    : {
        state: "adding",
        error: write.last_error,
        onPhone: write.on_phone,
        calendarId: write.source_id,
      };
}

/** Who has been asked to it since its date was set (#342) and isn't on it; left out when nobody. */
function asked(asks: DateRow["event_asks"], invited: string[]) {
  const open = asks.filter((a) => !invited.includes(a.profile_id));
  if (open.length === 0) return {};
  return { asked: open.map((a) => ({ profileId: a.profile_id, no: a.declined_at !== null })) };
}

/** Left out when there are none, as an older app expects. */
const someReasons = (reasons: GivenReason[]) => (reasons.length > 0 ? { reasons } : {});
