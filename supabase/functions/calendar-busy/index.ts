/**
 * The signed-in person's own connected calendars plus their busy blocks
 * inside a date range: My calendar reads a month at a time, and the
 * scheduling page its whole search window (for the example groups, where
 * your own calendar takes the "you" slot).
 *
 * Only what the app actually stores comes back: block timestamps, the
 * calendar's own name, its account, provider and category, and for a phone
 * calendar its EventKit id, plus the entries the person made themselves
 * (Tell Casy, #116). There are no event
 * titles anywhere in this data by design (see the calendar_integrations
 * migration and each adapter), so none can leak from here. Never touches
 * calendar_secrets.
 */
import { requireCaller } from "../_shared/auth.ts";
import {
  duplicates,
  overrides,
  priorityFor,
  type EventPriority,
} from "../_shared/eventPriority.ts";
import { ENTRY_COLUMNS, type EntryRow, storedFrom } from "../_shared/entries.ts";
import { readRange, serve } from "../_shared/http.ts";
import { supabaseAdmin, type Db } from "../_shared/supabaseAdmin.ts";

/** A calendar_sources row joined to its connection, as selected below. */
interface SourceRow {
  id: string;
  external_calendar_id: string;
  display_name: string | null;
  custom_name: string | null;
  category_name: string | null;
  writable: boolean;
  purpose: string | null;
  purpose_source: "user" | "ai" | null;
  priority: string;
  event_priorities: EventPriority[];
  included: boolean;
  /** Every block stored for it (the embedded count below). */
  calendar_busy_cache: { count: number }[];
  calendar_connections: {
    id: string;
    provider: string;
    account_label: string | null;
  };
}

const PAGE_SIZE = 1000; // PostgREST's default row cap per request
const MAX_PAGES = 10; // stop at 10k blocks rather than build an unbounded response

serve(
  "calendar-busy",
  async (req) => {
    const params = new URL(req.url).searchParams;
    const { from, to } = readRange(params.get("from"), params.get("to"));
    const db = supabaseAdmin();
    const { id: profileId } = await requireCaller(req, db);

    const [sources, blocks, entries] = await Promise.all([
      db
        .from("calendar_sources")
        .select(
          "id, external_calendar_id, display_name, custom_name, writable, purpose, category_name, purpose_source, priority, event_priorities(start_at,end_at,priority), included, calendar_busy_cache(count), calendar_connections!inner(id, provider, account_label)",
        )
        .eq("calendar_connections.profile_id", profileId)
        .eq("calendar_connections.status", "connected"),
      fetchBlocks(db, profileId, from, to),
      // What they told Casy that is in no calendar (#116), for My calendar's
      // built-in Casy calendar. Their labels are their own words.
      db
        .from("casy_entries")
        .select(ENTRY_COLUMNS)
        .eq("profile_id", profileId)
        .lt("start_at", to.toISOString())
        .gt("end_at", from.toISOString())
        .order("start_at", { ascending: true }),
    ]);
    if (sources.error) throw sources.error;
    if (entries.error) throw entries.error;

    // `!inner` on a to-one join returns one connection, not the array the
    // untyped client assumes; hence the cast, as in the groups function.
    const calendars = ((sources.data ?? []) as unknown as SourceRow[])
      .map((s) => ({
        id: s.id,
        // The name its owner gave it wins; the provider's own name comes
        // along so the page can say which calendar it really is.
        name: s.custom_name ?? s.display_name ?? "Calendar",
        originalName: s.display_name,
        renamed: s.custom_name !== null,
        // Whether it can be made the primary calendar (Casy may add events to it).
        writable: s.writable,
        purpose: s.purpose,
        // Its owner's own name for it (#220): only ever answered to them.
        categoryName: s.category_name,
        // A category Casy's AI guessed (#118), marked as such until its owner picks one.
        purposeGuessed: s.purpose_source === "ai" && s.purpose !== null,
        priority: s.priority,
        // Unticked calendars still come back, blocks and all: the page lists
        // them unticked, and the scheduling page leaves them out itself.
        included: s.included,
        // Busy blocks stored for it over the whole synced range (a week back
        // to a year ahead), whatever range was asked for.
        total: s.calendar_busy_cache[0]?.count ?? 0,
        provider: s.calendar_connections.provider,
        account: s.calendar_connections.account_label,
        connectionId: s.calendar_connections.id,
        // A phone calendar's EventKit id, so the app on that phone can show
        // its own events' titles in place of these blocks without sending
        // them anywhere. Other providers' ids aren't needed by the page.
        externalId: s.calendar_connections.provider === "device" ? s.external_calendar_id : null,
      }))
      // By the provider's name, not the owner's: calendars without a category
      // are coloured in this order, so renaming one must not recolour the rest.
      .sort(
        (a, b) =>
          (a.account ?? "").localeCompare(b.account ?? "") ||
          (a.originalName ?? a.name).localeCompare(b.originalName ?? b.name),
      );

    const choices = new Map(
      (sources.data as unknown as SourceRow[]).map((s) => [
        s.id,
        overrides(s.event_priorities ?? []),
      ]),
    );
    const repeated = duplicates(
      blocks.blocks.map((b) => ({ source_id: b.calendarId, start_at: b.start, end_at: b.end })),
    );
    const visible = blocks.blocks.map((b) => ({
      ...b,
      eventPriority: priorityFor(b.calendarId, b.start, b.end, choices.get(b.calendarId), repeated),
    }));
    return {
      calendars,
      ...blocks,
      blocks: visible,
      entries: (entries.data as EntryRow[]).map(storedFrom),
    };
  },
  "GET",
);

/**
 * Every block of the caller's connected calendars that overlaps the range.
 * Reached through a join on the owner rather than by source id, so it can
 * run alongside the sources query. The first page also says how many there
 * are, so every other page is asked for at once rather than one after
 * another (#158), as the groups function does for a group.
 */
async function fetchBlocks(db: Db, profileId: string, from: Date, to: Date) {
  // Overlap test: a block belongs to the range if it starts before the
  // range ends and ends after the range starts.
  const fetchPage = (page: number, withCount = false) =>
    db
      .from("calendar_busy_cache")
      .select(
        "source_id, start_at, end_at, guess, calendar_sources!inner(calendar_connections!inner(profile_id, status))",
        withCount ? { count: "exact" } : undefined,
      )
      .eq("calendar_sources.calendar_connections.profile_id", profileId)
      .eq("calendar_sources.calendar_connections.status", "connected")
      .lt("start_at", to.toISOString())
      .gt("end_at", from.toISOString())
      .order("start_at", { ascending: true })
      .order("id", { ascending: true }) // stable paging when start times tie
      .range(page * PAGE_SIZE, (page + 1) * PAGE_SIZE - 1);

  const first = await fetchPage(0, true);
  if (first.error) throw first.error;
  const pagesNeeded = Math.ceil((first.count ?? first.data.length) / PAGE_SIZE);
  const extraPages = Math.max(0, Math.min(pagesNeeded, MAX_PAGES) - 1);
  const rest = await Promise.all(Array.from({ length: extraPages }, (_, i) => fetchPage(i + 1)));
  const blocks: { calendarId: string; start: string; end: string; guess?: string }[] = [];
  for (const page of [first, ...rest]) {
    if (page.error) throw page.error;
    for (const r of page.data)
      blocks.push({
        calendarId: r.source_id,
        start: r.start_at,
        end: r.end_at,
        // What the phone's AI takes an all-day event for (#310), to show and correct.
        ...(r.guess ? { guess: r.guess } : {}),
      });
  }
  return { blocks, truncated: pagesNeeded > MAX_PAGES };
}
