/**
 * Weekly meetings (#94), watched after each scheduled sync, when everyone's
 * busy time is fresh: each agreed series' next weeks checked against its
 * required people, a week someone can't make flagged and the group told once,
 * and with "cancel" a week too few can make called off (_shared/series.ts
 * decides; this reads and writes). Each series at most about hourly.
 */
import { groupBusy } from "../groups/busy.ts";
import { sharesOf } from "../_shared/calendarShares.ts";
import { currentDate } from "../_shared/events.ts";
import {
  cantMake,
  judgeWeek,
  SERIES_CHECK_EVERY_MS,
  ruleOf,
  seriesTimes,
  type Block,
} from "../_shared/series.ts";
import type { Db } from "../_shared/supabaseAdmin.ts";
import { DEFAULT_ZONE } from "../_shared/timezones.ts";

/** At most this many series a run; the rest wait for the next. */
const SERIES_BATCH = 50;

interface SeriesRow {
  id: string;
  group_id: string;
  series_checked_at: string | null;
  settings: {
    repeat?: { clash?: "meet" | "cancel"; atLeast?: number };
    timeZone?: string;
    people?: { optional?: string[]; atLeast?: number };
  };
  event_proposal_dates: {
    id: string;
    starts_at: string;
    ends_at: string;
    declined_at: string | null;
    created_at: string;
    chosen_at: string | null;
  }[];
  event_invitees: { profile_id: string }[];
}

/** Check the series due; answers how many were looked at. */
export async function watchSeries(db: Db, now = Date.now()): Promise<number> {
  const due = new Date(now - SERIES_CHECK_EVERY_MS).toISOString();
  const { data, error } = await db
    .from("event_proposals")
    .select(
      "id, group_id, settings, series_checked_at, event_proposal_dates(id, starts_at, ends_at, declined_at, created_at, chosen_at), event_invitees(profile_id)",
    )
    .eq("status", "scheduled")
    .not("settings->repeat", "is", null)
    .or(`series_checked_at.is.null,series_checked_at.lt.${due}`)
    .limit(SERIES_BATCH);
  if (error) throw error;
  let looked = 0;
  for (const series of (data ?? []) as unknown as SeriesRow[]) {
    try {
      await watchOne(db, series, now);
      looked++;
    } catch (err) {
      // One series' trouble never stops the rest; it is tried again next time.
      console.error(`series ${series.id} not checked`, err);
    }
  }
  return looked;
}

async function watchOne(db: Db, series: SeriesRow, now: number): Promise<void> {
  const date = currentDate(series.event_proposal_dates);
  const clash = series.settings.repeat?.clash === "cancel" ? "cancel" : "meet";
  const optional = new Set(series.settings.people?.optional ?? []);
  const invited = series.event_invitees.map((i) => i.profile_id);
  const required = invited.filter((id) => !optional.has(id));
  const stamp = () =>
    db
      .from("event_proposals")
      .update({ series_checked_at: new Date(now).toISOString() })
      .eq("id", series.id);
  if (!date || required.length === 0) {
    await stamp();
    return;
  }

  const zone = series.settings.timeZone ?? DEFAULT_ZONE;
  const rule = ruleOf(series.settings.repeat);
  const weeks = seriesTimes(Date.parse(date.starts_at), Date.parse(date.ends_at), now, zone, rule);
  const from = new Date(weeks[0].start);
  const to = new Date(weeks[weeks.length - 1].end);
  const [{ busy }, profiles, known] = await Promise.all([
    groupBusy(db, series.group_id, required, from, to, { rules: false }),
    db.from("profiles").select("id, display_name").in("id", required),
    db
      .from("event_series_weeks")
      .select("starts_at, cancelled, told_at")
      .eq("proposal_id", series.id),
  ]);
  if (profiles.error) throw profiles.error;
  if (known.error) throw known.error;
  const nameOf = new Map(
    (profiles.data ?? []).map((p) => [p.id as string, ((p.display_name as string) ?? "").trim()]),
  );
  const knownAt = new Map(
    (known.data ?? []).map((k) => [
      Date.parse(k.starts_at as string),
      { cancelled: k.cancelled as boolean, told: k.told_at !== null },
    ]),
  );

  // The rolling weeks moved on since the last check, or a week is called off
  // below: the repeating entries in calendars are written again (#94).
  const lastWeeks = series.series_checked_at
    ? seriesTimes(
        Date.parse(date.starts_at),
        Date.parse(date.ends_at),
        Date.parse(series.series_checked_at),
        zone,
        rule,
      )
    : null;
  let rewrite = lastWeeks !== null && lastWeeks[0].start !== weeks[0].start;

  for (const week of weeks) {
    const cant = required.filter((id) =>
      cantMake(((busy as Record<string, Block[]>)[id] ?? []) as Block[], week),
    );
    const before = knownAt.get(week.start) ?? null;
    const { cancelled, news } = judgeWeek(
      cant,
      required.length,
      // The series' own "too few" (#94), else the vote's count.
      series.settings.repeat?.atLeast ?? series.settings.people?.atLeast,
      clash,
      before,
    );
    if (!before && cant.length === 0 && !cancelled) continue;
    const startsAt = new Date(week.start).toISOString();
    const { error: weekErr } = await db.from("event_series_weeks").upsert({
      proposal_id: series.id,
      starts_at: startsAt,
      ends_at: new Date(week.end).toISOString(),
      cant,
      cancelled,
      checked_at: new Date(now).toISOString(),
      ...(news ? { told_at: new Date(now).toISOString() } : {}),
    });
    if (weekErr) throw weekErr;
    if (news === "cancelled") rewrite = true;
    if (!news) continue;
    // Everyone invited hears of it; a week with a clash names who can't, but only to
    // their friends (#334). To anyone else it is someone.
    const named = async (to: string) => {
      const shares = await sharesOf(db, to);
      const seen = cant.filter((id) => id === to || shares.get(id) === "on");
      return joinNames(seen.map((id) => nameOf.get(id) || "").filter((n) => n));
    };
    const names = await Promise.all(invited.map((id) => (news === "clash" ? named(id) : null)));
    const { error: pushErr } = await db.from("push_queue").insert(
      invited.map((profileId, i) => ({
        profile_id: profileId,
        kind: "event_changed",
        topic: news === "cancelled" ? "week_cancelled" : "week_clash",
        proposal_id: series.id,
        group_id: series.group_id,
        actor_name: names[i],
        week_at: startsAt,
      })),
    );
    if (pushErr) throw pushErr;
  }

  if (rewrite) {
    const { error: writeErr } = await db
      .from("calendar_event_writes")
      .update({ refresh: true, updated_at: new Date(now).toISOString() })
      .eq("proposal_id", series.id)
      .eq("wanted", true)
      .eq("added", true);
    if (writeErr) throw writeErr;
  }

  // Weeks gone by say nothing any more.
  const { error: oldErr } = await db
    .from("event_series_weeks")
    .delete()
    .eq("proposal_id", series.id)
    .lt("ends_at", new Date(now).toISOString());
  if (oldErr) throw oldErr;
  await stamp();
}

/** "Maja", "Maja & Bo", "Maja, Bo & Ida": read the same in either language. */
function joinNames(names: string[]): string | null {
  if (names.length === 0) return null;
  if (names.length === 1) return names[0];
  return `${names.slice(0, -1).join(", ")} & ${names[names.length - 1]}`;
}
