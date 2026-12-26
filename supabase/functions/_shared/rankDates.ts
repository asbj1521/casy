/**
 * Scoring a vote's dates for a group (#119): reads the facts the members'
 * phones shared (ai_day_facts) and runs dayScores.ts over them. Answers only
 * a score per date, never whose facts cost what. Dates people said they
 * prefer (#292, builtRules.ts) count too, less than an important event does.
 */
import { groupBusy } from "../groups/busy.ts";
import {
  type BuiltRule,
  type Context,
  dependsOnPeople,
  preferred,
  storedBuilt,
  type Truth,
} from "./builtRules.ts";
import { type DayFact, impactOn, matchScore, type PlannedProfile } from "./dayScores.ts";
import { EFFECTS, type Effect } from "./eventVocabulary.ts";
import { runSkill } from "./ai.ts";
import { eventInfo, ownersAsking, type Plan } from "./eventReads.ts";
import { readPages } from "./pages.ts";
import { encryptionKeyFromEnv } from "./secretBox.ts";
import { forecastsNear } from "./forecasts.ts";
import { homeOf } from "./travel.ts";
import { winterWeekOf } from "./schoolHolidays.ts";
import { storedTimes } from "./namedTime.ts";
import { statesById, storedStates } from "./ruleStates.ts";
import type { Db } from "./supabaseAdmin.ts";
import { countedFor } from "./calendarShares.ts";

/** Every member of a group, for an event that doesn't name who it is for. */
export async function groupMemberIds(db: Db, groupId: string): Promise<string[]> {
  const { data, error } = await db
    .from("group_members")
    .select("profile_id")
    .eq("group_id", groupId);
  if (error) throw error;
  return (data ?? []).map((m) => m.profile_id as string);
}

/** The facts each member has shared, one list per member in the order given (empty for none). */
export async function factsOfMembers(db: Db, memberIds: string[]): Promise<DayFact[][]> {
  if (memberIds.length === 0) return [];
  const { rows } = await readPages<{
    profile_id: string;
    starts_at: string;
    level: "high" | "critical";
    avoid: string[];
    prep_days: number;
  }>((count) =>
    db
      .from("ai_day_facts")
      .select("profile_id, starts_at, level, avoid, prep_days", count)
      .in("profile_id", memberIds)
      .order("profile_id")
      .order("starts_at")
      .order("id"),
  );
  const byMember = new Map<string, DayFact[]>();
  for (const row of rows) {
    const list = byMember.get(row.profile_id) ?? [];
    list.push({
      start: Date.parse(row.starts_at),
      level: row.level,
      avoid: EFFECTS.filter((e: Effect) => row.avoid.includes(e)),
      prepDays: row.prep_days,
    });
    byMember.set(row.profile_id, list);
  }
  return memberIds.map((id) => byMember.get(id) ?? []);
}

/** What a date someone would rather have had otherwise costs, against 1 for a critical clash. */
export const NOT_PREFERRED = 0.25;

/**
 * What each member's own preferences ("helst om lørdagen") take from each
 * date's score: only where some of the dates are as they like and others
 * aren't, as a wish none of them meets tells them apart no better than none.
 */
export async function preferenceCosts(
  db: Db,
  groupId: string,
  memberIds: string[],
  dates: { start: string; end: string }[],
  made?: { by: string; plan: Plan | null },
): Promise<{ costs: number[]; counted: string[] }> {
  const costs = dates.map(() => 0);
  const counted: string[] = [];
  if (memberIds.length === 0 || dates.length === 0) return { costs, counted };
  const { data, error } = await db
    .from("personal_rules")
    .select("profile_id, built, states, named, town, winter_week, travel_by")
    .in("profile_id", memberIds);
  if (error) throw error;
  const wishes = (
    (data ?? []) as {
      profile_id: string;
      built: unknown;
      states: unknown;
      named: unknown;
      town: string | null;
      winter_week: number | null;
      travel_by: string | null;
    }[]
  )
    .map((row) => ({
      id: row.profile_id,
      rules: storedBuilt(row.built).filter((r: BuiltRule) => r.effect === "prefer"),
      states: statesById(storedStates(row.states)),
      named: storedTimes(row.named),
      town: row.town,
      winterWeek: winterWeekOf(row.winter_week),
      home: homeOf(row),
    }))
    .filter(({ rules }) => rules.length > 0);
  if (wishes.length === 0) return { costs, counted };
  // A rule can ask how big the group is: all of it, not only those invited.
  const everyone = await groupMemberIds(db, groupId);
  const spans = dates.map((d) => ({ start: Date.parse(d.start), end: Date.parse(d.end) }));
  // "Best when Anders is there" (#293): who is free on each date, asked only then.
  const free = wishes.some(({ rules }) => rules.some(dependsOnPeople))
    ? await freeOn(db, groupId, everyone, spans, made)
    : null;
  // "Best at weekends when it's a dinner" (#295).
  const asking = ownersAsking(wishes);
  const event =
    made && asking.length > 0
      ? await eventInfo(db, made.by, made.plan, asking, encryptionKeyFromEnv, runSkill)
      : undefined;
  // "Best when it's sunny" (#297).
  const forecasts = await forecastsNear(db, wishes, Math.min(...spans.map((s) => s.start)));
  for (const { id, rules, states, named, town, winterWeek, home } of wishes) {
    const context: Context = {
      groupId,
      memberIds: everyone,
      now: Date.now(),
      states,
      named,
      event,
      weather: forecasts.get(town ?? ""),
      winterWeek,
      home,
    };
    const liked = free
      ? spans.map((span, i) => {
          const coming = new Map([...free[i]].filter(([other]) => other !== id));
          return preferred(rules, { ...context, coming }, [span])[0];
        })
      : preferred(rules, context, spans);
    if (!liked.includes(true) || !liked.includes(false)) continue;
    counted.push(id);
    liked.forEach((yes, i) => (costs[i] += yes ? 0 : NOT_PREFERRED));
  }
  return { costs, counted };
}

/** Who can come to each date: free for all of it, or we don't know. */
async function freeOn(
  db: Db,
  groupId: string,
  memberIds: string[],
  dates: { start: number; end: number }[],
  made?: { by: string; plan: Plan | null },
): Promise<Map<string, Truth>[]> {
  const from = new Date(Math.min(...dates.map((d) => d.start)));
  const to = new Date(Math.max(...dates.map((d) => d.end)));
  const { busy, connected } = await groupBusy(db, groupId, memberIds, from, to, {
    ...made,
    seenBy: made?.by,
    inside: true,
  });
  return dates.map(({ start, end }) => {
    const all: [number, number][] = [[start - 86_400_000, end + 86_400_000]];
    return new Map(
      memberIds.map((id) => {
        const there = (busy[id] ?? []).filter(
          (b) => Date.parse(b.start) < end && Date.parse(b.end) > start,
        );
        return [
          id,
          {
            yes: connected[id] && there.length === 0 ? all : [],
            may: there.every((b) => b.priority === "skip") ? all : [],
          },
        ];
      }),
    );
  });
}

/**
 * One score per date, 0 to 100, for the members the event is for, and how
 * many of them have shared anything that counts (`counted`): with none, the scores are
 * all 100 and say nothing, and callers show no score.
 */
export async function scoreDates(
  db: Db,
  args: {
    groupId: string;
    members: string[];
    profile: PlannedProfile | null;
    single: boolean;
    dates: { start: string; end: string }[];
    /** Who plans and what (#295), for wishes that ask. */
    made?: { by: string; plan: Plan | null };
  },
): Promise<{ scores: number[]; counted: number }> {
  // In a plan with friends (#306), only of whoever plans and their friends.
  const members = args.made
    ? await countedFor(db, args.made.by, args.groupId, args.members)
    : args.members;
  const [facts, wishes] = await Promise.all([
    factsOfMembers(db, members),
    preferenceCosts(db, args.groupId, members, args.dates, args.made),
  ]);
  return {
    scores: args.dates.map((d, i) => {
      const date = { start: Date.parse(d.start), end: Date.parse(d.end) };
      const match = matchScore(impactOn(args.profile, date, args.single), facts);
      const wished = members.length > 0 ? (100 * wishes.costs[i]) / members.length : 0;
      return Math.max(0, Math.round(match - wished));
    }),
    counted: members.filter((id, i) => facts[i].length > 0 || wishes.counted.includes(id)).length,
  };
}

/** How many dates one ranking may ask about: a search looks at about 60. */
export const MAX_RANKED_DATES = 80;
