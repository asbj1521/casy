/**
 * Scoring a vote's dates for a group (#119): reads the facts the members'
 * phones shared (ai_day_facts) and runs dayScores.ts over them. Answers only
 * a score per date, never whose facts cost what. Dates people said they
 * prefer (#292, builtRules.ts) count too, less than an important event does.
 */
import { type BuiltRule, preferred, storedBuilt } from "./builtRules.ts";
import { type DayFact, impactOn, matchScore, type PlannedProfile } from "./dayScores.ts";
import { EFFECTS, type Effect } from "./eventVocabulary.ts";
import type { Db } from "./supabaseAdmin.ts";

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
  const { data, error } = await db
    .from("ai_day_facts")
    .select("profile_id, starts_at, level, avoid, prep_days")
    .in("profile_id", memberIds);
  if (error) throw error;
  const byMember = new Map<string, DayFact[]>();
  for (const row of (data ?? []) as {
    profile_id: string;
    starts_at: string;
    level: "high" | "critical";
    avoid: string[];
    prep_days: number;
  }[]) {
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
): Promise<{ costs: number[]; counted: string[] }> {
  const costs = dates.map(() => 0);
  const counted: string[] = [];
  if (memberIds.length === 0 || dates.length === 0) return { costs, counted };
  const { data, error } = await db
    .from("personal_rules")
    .select("profile_id, built")
    .in("profile_id", memberIds);
  if (error) throw error;
  const wishes = ((data ?? []) as { profile_id: string; built: unknown }[])
    .map((row) => ({ id: row.profile_id, rules: storedBuilt(row.built) }))
    .filter(({ rules }) => rules.some((r: BuiltRule) => r.effect === "prefer"));
  if (wishes.length === 0) return { costs, counted };
  // A rule can ask how big the group is: all of it, not only those invited.
  const everyone = await groupMemberIds(db, groupId);
  const spans = dates.map((d) => ({ start: Date.parse(d.start), end: Date.parse(d.end) }));
  for (const { id, rules } of wishes) {
    const liked = preferred(rules, { groupId, memberIds: everyone, now: Date.now() }, spans);
    if (!liked.includes(true) || !liked.includes(false)) continue;
    counted.push(id);
    liked.forEach((yes, i) => (costs[i] += yes ? 0 : NOT_PREFERRED));
  }
  return { costs, counted };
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
  },
): Promise<{ scores: number[]; counted: number }> {
  const [facts, wishes] = await Promise.all([
    factsOfMembers(db, args.members),
    preferenceCosts(db, args.groupId, args.members, args.dates),
  ]);
  return {
    scores: args.dates.map((d, i) => {
      const date = { start: Date.parse(d.start), end: Date.parse(d.end) };
      const match = matchScore(impactOn(args.profile, date, args.single), facts);
      const wished = args.members.length > 0 ? (100 * wishes.costs[i]) / args.members.length : 0;
      return Math.max(0, Math.round(match - wished));
    }),
    counted: args.members.filter((id, i) => facts[i].length > 0 || wishes.counted.includes(id))
      .length,
  };
}

/** How many dates one ranking may ask about: a search looks at about 60. */
export const MAX_RANKED_DATES = 80;
