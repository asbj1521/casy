/** A group's busy time, as the groups function's `busy` action sends it (#160, split out of index.ts). */
import { agreedBusy, type AgreedInvite } from "../_shared/agreedBusy.ts";
import { freeByWindows, storedWindows } from "../_shared/availableWindows.ts";
import { type SentBlock, withoutRepeats } from "../_shared/busyBlocks.ts";
import { visibleTo } from "../_shared/calendarShares.ts";
import {
  daytimeOf,
  duplicates,
  levelOf,
  overrides,
  priorityFor,
  type EventPriority,
} from "../_shared/eventPriority.ts";
import {
  aboutBusy,
  builtBlocks,
  Days,
  dependsOnOwn,
  dependsOnPeople,
  storedBuilt,
} from "../_shared/builtRules.ts";
import { freeByRules } from "../_shared/freeing.ts";
import { needsPlan } from "../_shared/eventAsks.ts";
import { eventInfo, ownersAsking, type Plan } from "../_shared/eventReads.ts";
import { runSkill } from "../_shared/ai.ts";
import { encryptionKeyFromEnv } from "../_shared/secretBox.ts";
import { forecastsNear } from "../_shared/forecasts.ts";
import { winterWeekOf } from "../_shared/schoolHolidays.ts";
import { storedTimes } from "../_shared/namedTime.ts";
import type { OwnTime } from "../_shared/ownTime.ts";
import { ruleBlocks, storedRules } from "../_shared/personalRules.ts";
import { homeOf } from "../_shared/travel.ts";
import { statesById, storedStates } from "../_shared/ruleStates.ts";
import { type Db } from "../_shared/supabaseAdmin.ts";
import { type Asking, comingBlocks } from "../_shared/whoComes.ts";

export const PAGE_SIZE = 1000; // PostgREST's default row cap per request

/** How far before and after a search its rules look at your own time (#294): a month, for "a free weekend a month". */
const OWN_MARGIN_MS = 32 * 24 * 3600_000;

/**
 * The people each of these has been to a plan in the app with (#294, "only if
 * someone I know is coming"). Not the friends list: everyone in a group is on
 * that already.
 */
async function knownPeople(db: Db, ids: string[]): Promise<Map<string, Set<string>>> {
  const out = new Map<string, Set<string>>(ids.map((id) => [id, new Set()]));
  if (ids.length === 0) return out;
  const { data: mine, error } = await db
    .from("event_invitees")
    .select("profile_id, proposal_id, event_proposals!inner(status)")
    .in("profile_id", ids)
    .eq("event_proposals.status", "scheduled")
    .limit(PAGE_SIZE);
  if (error) throw error;
  const proposals = [...new Set((mine ?? []).map((m) => m.proposal_id as string))];
  if (proposals.length === 0) return out;
  const { data: all, error: allErr } = await db
    .from("event_invitees")
    .select("profile_id, proposal_id")
    .in("proposal_id", proposals)
    .limit(PAGE_SIZE * 5);
  if (allErr) throw allErr;
  const byProposal = new Map<string, string[]>();
  for (const i of all ?? []) {
    byProposal.set(i.proposal_id, [...(byProposal.get(i.proposal_id) ?? []), i.profile_id]);
  }
  for (const m of mine ?? []) {
    for (const other of byProposal.get(m.proposal_id) ?? []) {
      if (other !== m.profile_id) out.get(m.profile_id)?.add(other);
    }
  }
  return out;
}

export const MAX_PAGES = 20; // a whole group's year, bounded

/**
 * A member's calendar is called outdated once it hasn't been updated for this
 * long: a phone whose app hasn't been opened (the only way its calendars
 * reach Casy), or an account whose sync keeps failing. Their busy times still
 * count; the page only says so.
 */
export const OUTDATED_AFTER_MS = 2 * 24 * 60 * 60_000;

/**
 * Each member's busy time in [from, to). `rules: false` leaves out their
 * personal rules (#66): the repeat watcher (calendar-sync/series.ts) asks who
 * can't make an agreed time, and a rule built from agreed plans ("at most two
 * a week") would count the plan against itself. `by` is who is planning and
 * `plan` what, for the rules that ask (#295); `aboutPlan` in the answer says
 * that some rule does, so the app asks again as the plan changes. It never
 * says whose or what. `ownOf` asks for one member's own time as their rules see
 * it (#296, events/ruleNotes.ts); only for that member, never sent on.
 *
 * `seenBy` is whoever the answer is for: in a plan with friends (#306) the time of those
 * who don't share with them is never read, and the answer says nothing is known, as for
 * someone without a calendar, with their ids in `notShared`. `groupId` is null for people
 * picked one by one in the shared calendar, who are read the same way.
 *
 * `maybe`: whoever asked knows what a "maybe" is (#310), an all-day event nobody can
 * tell about. To everyone else, older apps and our own checks, it is simply taken.
 */
export async function groupBusy(
  db: Db,
  groupId: string | null,
  everyone: string[],
  from: Date,
  to: Date,
  {
    rules = true,
    by,
    plan: made,
    ownOf,
    seenBy,
    maybe = false,
  }: {
    rules?: boolean;
    by?: string;
    plan?: Plan | null;
    ownOf?: string;
    seenBy?: string;
    maybe?: boolean;
  } = {},
) {
  const memberIds = seenBy ? await visibleTo(db, seenBy, groupId, everyone) : everyone;
  const notShared = everyone.filter((id) => !memberIds.includes(id));
  const { data: sources, error: sourcesErr } = await db
    .from("calendar_sources")
    .select(
      "id, purpose, priority, event_priorities(start_at,end_at,priority), calendar_connections!inner(profile_id, provider, status, last_synced_at)",
    )
    .in("calendar_connections.profile_id", memberIds)
    .eq("calendar_connections.status", "connected")
    // A calendar its owner unticked on My calendar doesn't count at all.
    .eq("included", true);
  if (sourcesErr) throw sourcesErr;

  type SourceRow = {
    id: string;
    purpose: string | null;
    priority: string;
    event_priorities: EventPriority[];
    calendar_connections: { profile_id: string; provider: string; last_synced_at: string | null };
  };
  // What each block carries besides its times, from its calendar. Work and
  // school are the "soft" kinds the multi-day rules treat as time you could
  // take off, and a priority says whether its owner would skip it ("skip")
  // or never would ("never"); both are left out when they don't apply. Like
  // this, a block says how much it matters, never what it is.
  const sourceById = new Map(
    // `!inner` on a to-one join makes the connection a single row, which
    // only a cast can say.
    (sources as unknown as SourceRow[]).map((s) => [
      s.id,
      {
        owner: s.calendar_connections.profile_id,
        phone: s.calendar_connections.provider === "device",
        choices: overrides(s.event_priorities ?? []),
        priority: s.priority,
        tags: {
          ...(s.purpose === "work" || s.purpose === "school" ? { category: s.purpose } : {}),
        },
      },
    ]),
  );

  const busyByMember = new Map<string, SentBlock[]>(memberIds.map((id) => [id, []]));
  // Away entries: never freed by an available window (#66), however it is set.
  const away = new WeakSet<SentBlock>();
  // From the phone's own calendars, the only ones it can tell a thing's times in (#299).
  const onPhone = new WeakSet<SentBlock>();
  // A shift tomorrow can protect tonight. Keep lookahead private to the engine.
  const lookahead = new Map<string, SentBlock[]>();
  const wide = rules || ownOf !== undefined;
  const horizon = wide ? new Date(to.getTime() + 26 * 3600_000) : to;
  // The week before, for rules about your own time (#294): plans already that
  // week, a late night before. Kept apart, as the lookahead is.
  const lookback = new Map<string, SentBlock[]>();
  const since = wide ? new Date(from.getTime() - OWN_MARGIN_MS) : from;
  function collect(member: string, block: SentBlock) {
    if (Date.parse(block.end) <= from.getTime()) {
      lookback.set(member, [...(lookback.get(member) ?? []), block]);
    } else if (Date.parse(block.start) < to.getTime()) {
      busyByMember.get(member)?.push(block);
    } else if (block.category) {
      const extra = lookahead.get(member) ?? [];
      extra.push(block);
      lookahead.set(member, extra);
    }
  }
  const sourceIds = [...sourceById.keys()];
  let truncated = false;
  if (sourceIds.length > 0) {
    // Overlap test: a block is in range if it starts before the range ends
    // and ends after the range starts.
    const fetchPage = (page: number, withCount = false) =>
      db
        .from("calendar_busy_cache")
        .select("source_id, start_at, end_at, guess", withCount ? { count: "exact" } : undefined)
        .in("source_id", sourceIds)
        .lt("start_at", horizon.toISOString())
        .gt("end_at", since.toISOString())
        .order("start_at", { ascending: true })
        .order("id", { ascending: true }) // stable paging when start times tie
        .range(page * PAGE_SIZE, (page + 1) * PAGE_SIZE - 1);

    // The first page also says how many blocks there are in total, so every
    // other page can be asked for at once instead of one after another.
    const first = await fetchPage(0, true);
    if (first.error) throw first.error;
    const pagesNeeded = Math.ceil((first.count ?? first.data.length) / PAGE_SIZE);
    truncated = pagesNeeded > MAX_PAGES;
    const extraPages = Math.max(0, Math.min(pagesNeeded, MAX_PAGES) - 1);
    const rest = await Promise.all(Array.from({ length: extraPages }, (_, i) => fetchPage(i + 1)));
    const repeated = duplicates([first, ...rest].flatMap((page) => page.data ?? []));
    for (const page of [first, ...rest]) {
      if (page.error) throw page.error;
      for (const r of page.data) {
        const source = sourceById.get(r.source_id);
        if (!source) continue;
        const level = levelOf(
          priorityFor(r.source_id, r.start_at, r.end_at, source.choices, repeated),
          // A yes on someone's behalf (`ownOf`) never rests on a guess.
          ownOf ? null : r.guess,
          source.priority,
        );
        if (level === "free") continue;
        const span = { start: r.start_at, end: r.end_at };
        const told = level === "skip" || level === "never" || (level === "maybe" && maybe);
        // Working hours are something to take time off from for a trip, as work is.
        const blocks: SentBlock[] =
          level === "day"
            ? daytimeOf(r.start_at, r.end_at).map((b) => ({
                ...b,
                category: "work",
                ...source.tags,
              }))
            : [{ ...(told ? { priority: level } : {}), ...span, ...source.tags }];
        for (const block of blocks) {
          if (source.phone) onPhone.add(block);
          if (Date.parse(block.end) > since.getTime()) collect(source.owner, block);
        }
      }
    }
  }

  // What members told Casy that is in no calendar (#116): their own busy
  // time, tagged as a calendar's blocks are (#283): its category when work
  // or school, its priority when it has one. Without one, a stretch away is
  // never skipped, trips included, like a calendar set to "never"; busy time
  // at set hours is an ordinary block. Like a calendar's blocks, only the
  // times cross over, never the label.
  const entryOwners = new Set<string>();
  const { data: entries, error: entriesErr } = await db
    .from("casy_entries")
    .select("profile_id, kind, start_at, end_at, purpose, priority")
    .in("profile_id", memberIds)
    .lt("start_at", horizon.toISOString())
    .gt("end_at", since.toISOString())
    .limit(PAGE_SIZE);
  if (entriesErr) throw entriesErr;
  for (const e of entries) {
    const inRange = Date.parse(e.start_at) < to.getTime() && Date.parse(e.end_at) > from.getTime();
    if (inRange) entryOwners.add(e.profile_id);
    const priority = e.priority ?? (e.kind === "away" ? "never" : "normal");
    const block: SentBlock = {
      start: e.start_at,
      end: e.end_at,
      ...(e.purpose === "work" || e.purpose === "school" ? { category: e.purpose } : {}),
      ...(priority === "skip" || priority === "never" ? { priority } : {}),
    };
    if (e.kind === "away") away.add(block);
    collect(e.profile_id, block);
  }

  // Each member's personal rules and available windows (#66), one row each.
  const { data: ruleRows, error: rulesErr } = await db
    .from("personal_rules")
    .select("profile_id, rules, available, built, states, named, town, winter_week, travel_by")
    .in("profile_id", memberIds);
  if (rulesErr) throw rulesErr;

  // Available windows: what a member says they can do despite their calendar
  // is cut out of their calendars and own busy time, before plans Casy agreed
  // and their rules are added, so neither is ever freed (a rule still wins).
  // Also for the repeat watcher: a time they said they can do is one they can.
  for (const row of ruleRows ?? []) {
    const windows = storedWindows(row.available);
    if (windows.length === 0) continue;
    const pinned = (b: SentBlock) => away.has(b);
    const own = busyByMember.get(row.profile_id);
    if (own) busyByMember.set(row.profile_id, freeByWindows(own, windows, pinned));
    const ahead = lookahead.get(row.profile_id);
    if (ahead) lookahead.set(row.profile_id, freeByWindows(ahead, windows, pinned));
  }

  // Rules built from tests (#292) ask about the plan itself: which group, how many.
  const about = ownersAsking(
    (rules ? (ruleRows ?? []) : []).map((row) => ({
      id: row.profile_id as string,
      // What someone likes is asked when the dates are ranked (rankDates.ts).
      rules: aboutBusy(storedBuilt(row.built)).filter((r) => r.effect !== "prefer"),
      home: homeOf(row),
    })),
  );
  const aboutPlan = about.some((o) => o.rules.some(needsPlan));
  const event =
    by && about.length > 0
      ? await eventInfo(db, by, made ?? null, about, encryptionKeyFromEnv, runSkill)
      : undefined;
  const plan = { groupId, memberIds: everyone, now: Date.now(), event };
  // Each member's own town's weather (#297), for those whose rules ask.
  const forecasts = await forecastsNear(
    db,
    (ruleRows ?? []).map((row) => ({
      rules: aboutBusy(storedBuilt(row.built)).filter((r) => rules || r.effect === "can"),
      town: row.town,
    })),
    from.getTime(),
  );
  // One calendar for everyone's rules: they ask the same few things of the same days.
  let days: Days | undefined;
  const toldBy = (row: NonNullable<typeof ruleRows>[number]) => ({
    states: statesById(storedStates(row.states)),
    named: storedTimes(row.named),
    weather: forecasts.get(row.town),
    winterWeek: winterWeekOf(row.winter_week),
    home: homeOf(row),
  });

  // Rules that say "I can, whatever my calendar says" (#299), where the windows are for
  // the same reasons, and for the repeat watcher too.
  for (const row of ruleRows ?? []) {
    const own = busyByMember.get(row.profile_id);
    const can = storedBuilt(row.built).filter((r) => r.effect === "can");
    if (!own || can.length === 0) continue;
    days ??= new Days(from.getTime(), to.getTime());
    const context = { ...plan, ...toldBy(row) };
    busyByMember.set(
      row.profile_id,
      freeByRules(own, can, context, days, {
        pinned: (b) => away.has(b),
        phone: (b) => onPhone.has(b),
      }),
    );
  }

  // Each member's calendars and entries as they are now, before plans and
  // rules are added: what rules about their own time look at (#294).
  const calendarTime = new Map(
    memberIds.map((id) => [
      id,
      [...(lookback.get(id) ?? []), ...(busyByMember.get(id) ?? []), ...(lookahead.get(id) ?? [])],
    ]),
  );

  // Events Casy agreed on (#172): busy for those going, even if they were
  // never put into a calendar, so a new plan doesn't land on one. Only the
  // times, as with a calendar; a no to the decided date means not going.
  const { data: agreed, error: agreedErr } = await db
    .from("event_invitees")
    .select(
      "profile_id, event_proposals!inner(group_id, status, settings, event_proposal_dates(id, starts_at, ends_at, declined_at, created_at, chosen_at))",
    )
    .in("profile_id", memberIds)
    .eq("event_proposals.status", "scheduled")
    .limit(PAGE_SIZE);
  if (agreedErr) throw agreedErr;
  const invites = (agreed ?? []) as unknown as AgreedInvite[];
  const dateIds = invites.flatMap((i) => i.event_proposals.event_proposal_dates.map((d) => d.id));
  const { data: noes, error: noesErr } =
    dateIds.length > 0
      ? await db
          .from("event_responses")
          .select("date_id, profile_id")
          .in("date_id", dateIds)
          .in("profile_id", memberIds)
          .eq("response", "declined")
      : { data: [], error: null };
  if (noesErr) throw noesErr;
  const declined = new Set(
    (noes ?? []).map(
      (n: { date_id: string; profile_id: string }) => `${n.date_id}:${n.profile_id}`,
    ),
  );
  const agreedByMember = agreedBusy(invites, declined, from, to);
  for (const [member, blocks] of agreedByMember) {
    busyByMember.get(member)?.push(...blocks);
  }

  // Personal rules (#66): busy time each member's own rules make, built from
  // the rest of their time (a buffer goes around it, an early start comes from
  // it, plans agreed are counted). Last, so it sees everything above.
  const ruleOwners = new Set<string>();
  const hasTimes = new Set([...[...sourceById.values()].map((s) => s.owner), ...entryOwners]);
  // Include the complete weeks (and months) at both boundaries and the previous night.
  const context: ReturnType<typeof agreedBusy> = agreedBusy(
    invites,
    declined,
    new Date(from.getTime() - OWN_MARGIN_MS),
    new Date(to.getTime() + OWN_MARGIN_MS),
    true,
  );
  const plansOf = (id: string) =>
    (context.get(id) ?? []).map((p) => ({
      start: Date.parse(p.start),
      end: Date.parse(p.end),
      groupId: p.groupId ?? null,
    }));
  const asksOwn = (ruleRows ?? [])
    .filter((row) => rules && storedBuilt(row.built).some(dependsOnOwn))
    .map((row) => row.profile_id as string);
  const knownBy = await knownPeople(db, ownOf ? [ownOf] : asksOwn);
  const ownTime = (id: string): OwnTime => {
    const blocks = calendarTime.get(id) ?? [];
    const span = (b: SentBlock) => ({ start: Date.parse(b.start), end: Date.parse(b.end) });
    return {
      busy: blocks
        .filter((b) => !away.has(b))
        .map((b) => ({
          ...span(b),
          ...(b.category === "work" || b.category === "school" ? { work: b.category } : {}),
        })),
      plans: plansOf(id),
      away: blocks.filter((b) => away.has(b)).map(span),
      known: knownBy.get(id) ?? new Set(),
    };
  };
  // For a yes that is ready (#299): what they would skip gives way, as it may when we
  // look for dates, but never a rule of their own.
  const mine = ownOf ? (busyByMember.get(ownOf) ?? []) : [];
  const beforeRules = mine.length;
  if (rules) {
    // Those that ask who is coming (#293) wait until everyone's time is known.
    const asking: Asking[] = [];
    for (const row of ruleRows ?? []) {
      const own = busyByMember.get(row.profile_id);
      const theirs = storedRules(row.rules);
      const built = aboutBusy(storedBuilt(row.built));
      if (!own || theirs.length + built.length === 0) continue;
      ruleOwners.add(row.profile_id);
      const inputs = [...own, ...(lookahead.get(row.profile_id) ?? [])];
      own.push(...ruleBlocks(theirs, inputs, context.get(row.profile_id) ?? [], from, to));
      if (built.length === 0) continue;
      days ??= new Days(from.getTime(), to.getTime());
      const time = built.some(dependsOnOwn) ? ownTime(row.profile_id) : undefined;
      const waiting = built.filter(dependsOnPeople);
      const now = built.filter((r) => !waiting.includes(r));
      const told = { ...toldBy(row), own: time };
      own.push(...builtBlocks(now, { ...plan, ...told }, from, to, days));
      if (waiting.length > 0) asking.push({ id: row.profile_id, rules: waiting, ...told });
    }
    if (days && asking.length > 0) {
      const known = (id: string) => hasTimes.has(id);
      const blocks = comingBlocks(asking, busyByMember, known, plan, from, to, days);
      for (const [id, theirs] of blocks) busyByMember.get(id)?.push(...theirs);
    }
  }

  // Who has actually linked something: a member with no calendar reads as
  // free all year, which the page must be able to say out loud rather than
  // quietly counting them as available. Someone who has told Casy their own
  // time, or set rules for it (#66), has told it what it knows, so they are
  // searched too.
  const hasCalendar = new Set([...hasTimes, ...ruleOwners]);

  // Whose calendars are outdated, and since when: each member's least
  // recently updated account among the calendars that count. Only for those
  // past OUTDATED_AFTER_MS, so how often others open their app isn't shown.
  const oldest = new Map<string, number>();
  for (const s of sources as unknown as SourceRow[]) {
    const at = Date.parse(s.calendar_connections.last_synced_at ?? "") || 0;
    const owner = s.calendar_connections.profile_id;
    oldest.set(owner, Math.min(oldest.get(owner) ?? Infinity, at));
  }
  const outdatedBefore = Date.now() - OUTDATED_AFTER_MS;
  const outdated = Object.fromEntries(
    [...oldest]
      .filter(([, at]) => at > 0 && at < outdatedBefore)
      .map(([id, at]) => [id, new Date(at).toISOString()]),
  );
  return {
    // An event in two of a member's calendars is sent once (#158).
    busy: Object.fromEntries(
      everyone.map((id) => [id, withoutRepeats(busyByMember.get(id) ?? [])]),
    ),
    connected: Object.fromEntries(
      everyone.map((id) => [id, hasCalendar.has(id) && !notShared.includes(id)]),
    ),
    ...(notShared.length > 0 ? { notShared } : {}),
    outdated,
    truncated,
    ...(aboutPlan ? { aboutPlan } : {}),
    // Whether their time is known at all: a rule alone says nothing of what is in a calendar.
    ...(ownOf
      ? {
          own: ownTime(ownOf),
          ownKnown: hasTimes.has(ownOf),
          ownTaken: mine.filter((b, i) => i >= beforeRules || b.priority !== "skip"),
        }
      : {}),
  };
}
