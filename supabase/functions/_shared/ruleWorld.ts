/**
 * What a person's built rules (#292) can be about: their groups, the people in
 * them and their own states (#293), by name. For saying a rule in words, and for finding which group or
 * person someone meant. The names never leave for the AI (builtRulesAi.ts).
 */
import type { Context } from "./builtRules.ts";
import { type NamedTimes, storedTimes } from "./namedTime.ts";
import { type RuleState, statesById, storedStates } from "./ruleStates.ts";
import type { Names } from "./saidRule.ts";
import { forecastsFor } from "./forecasts.ts";
import { townOf } from "./towns.ts";
import { type Home, homeOf } from "./travel.ts";
import { type WinterWeek, winterWeekOf } from "./schoolHolidays.ts";
import type { Part } from "./weather.ts";
import type { Db } from "./supabaseAdmin.ts";

export interface RuleWorld {
  /** The person themself. */
  me: string;
  groups: { id: string; name: string; memberIds: string[] }[];
  /** Everyone else in those groups. */
  people: { id: string; name: string }[];
  states: RuleState[];
  /** When the named things their rules ask about are, as the phone last said (#301). */
  named?: NamedTimes;
  /** The town they picked for the weather (#297), by id, and its forecast. */
  town?: string;
  weather?: readonly Part[];
  /** The week they picked for the winter holiday (#298). */
  winterWeek?: WinterWeek | null;
  /** Where they set out from, and how (#305): the same town as for the weather. */
  home?: Home;
}

export async function ruleWorld(db: Db, me: string): Promise<RuleWorld> {
  const [{ data, error }, kept] = await Promise.all([
    db
      .from("group_members")
      .select("friend_groups(id, name, hidden, created_at, group_members(profile_id))")
      .eq("profile_id", me),
    db
      .from("personal_rules")
      .select("states, named, town, winter_week, travel_by")
      .eq("profile_id", me)
      .maybeSingle(),
  ]);
  if (error) throw error;
  if (kept.error) throw kept.error;
  const states = storedStates(kept.data?.states);
  const named = storedTimes(kept.data?.named);
  const town = townOf(kept.data?.town)?.id;
  const weather = town ? (await forecastsFor(db, [town])).get(town) : undefined;
  const winterWeek = winterWeekOf(kept.data?.winter_week);
  const home = homeOf(kept.data);
  const own = { states, named, town, weather, winterWeek, home };
  type Row = {
    friend_groups: {
      id: string;
      name: string;
      hidden: boolean;
      created_at: string;
      group_members: { profile_id: string }[];
    } | null;
  };
  const groups = (data as unknown as Row[])
    .flatMap((r) => r.friend_groups ?? [])
    // Plans with picked friends run in a hidden group (#285): not one anybody knows of.
    .filter((g) => !g.hidden)
    .sort((a, b) => Date.parse(a.created_at) - Date.parse(b.created_at))
    .map((g) => ({
      id: g.id,
      name: g.name,
      memberIds: g.group_members.map((m) => m.profile_id),
    }));
  const others = [...new Set(groups.flatMap((g) => g.memberIds))].filter((id) => id !== me);
  if (others.length === 0) return { me, groups, people: [], ...own };
  const { data: profiles, error: namesErr } = await db
    .from("profiles")
    .select("id, display_name")
    .in("id", others);
  if (namesErr) throw namesErr;
  return {
    me,
    groups,
    people: (profiles as { id: string; display_name: string | null }[]).flatMap((p) =>
      p.display_name ? [{ id: p.id, name: p.display_name }] : [],
    ),
    ...own,
  };
}

export const namesIn = (world: RuleWorld): Names => ({
  groups: new Map(world.groups.map((g) => [g.id, g.name])),
  people: new Map(world.people.map((p) => [p.id, p.name])),
  states: new Map(world.states.map((s) => [s.id, s.name])),
  town: world.town,
  winterWeek: world.winterWeek,
  travelBy: world.home?.by,
});

/** Every plan a rule could meet: with each group, and with friends outside one. */
export function contextsIn(world: RuleWorld, now: number): Context[] {
  const states = statesById(world.states);
  const { named, weather, winterWeek, home } = world;
  return [
    ...world.groups.map((g) => ({
      groupId: g.id,
      memberIds: g.memberIds,
      now,
      states,
      named,
      weather,
      winterWeek,
      home,
    })),
    { groupId: null, memberIds: [world.me], now, states, named, weather, winterWeek, home },
  ];
}
