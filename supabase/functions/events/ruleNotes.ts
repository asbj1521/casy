/**
 * A rule that asks who is coming (#293), checked again once people answer.
 * "Only if Anders is there": the date was found while Anders was free, and then
 * he says no. The app never changes anyone's answer. It tells the rule's owner,
 * and nobody else: a note on the date (`ruleNotes`, in their own list) and one
 * notification (`tellRuleOwners`), and they decide.
 */
import { Days, dependsOnPeople, peopleAsked, storedBuilt } from "../_shared/builtRules.ts";
import { NO_NAME, type Lang } from "../_shared/i18n.ts";
import { eventInfo, ownersAsking, readPlan } from "../_shared/eventReads.ts";
import { encryptionKeyFromEnv } from "../_shared/secretBox.ts";
import type { EventInfo } from "../_shared/eventAsks.ts";
import { storedTimes } from "../_shared/namedTime.ts";
import { statesById, storedStates } from "../_shared/ruleStates.ts";
import { namesIn, ruleWorld } from "../_shared/ruleWorld.ts";
import { sayRule } from "../_shared/saidRule.ts";
import type { Db } from "../_shared/supabaseAdmin.ts";
import { type Answer, answered, unmetRule } from "../_shared/whoComes.ts";

export interface RuleNote {
  dateId: string;
  /** The rule, as Dine regler says it. */
  say: string;
  /** Who it asks for that isn't coming; none when it only counts. */
  missing: string[];
}

interface EventDate {
  id: string;
  starts_at: string;
  ends_at: string;
  chosen_at: string | null;
}

interface Event {
  id: string;
  group_id: string;
  status: string;
  mode: string;
  created_by: string | null;
  title: string;
  place: string | null;
  note: string | null;
  settings: unknown;
  event_proposal_dates: EventDate[];
}

/** What these people's rules may ask about an event itself (#295): only what was read when it was planned. */
async function about(
  db: Db,
  event: Event,
  owners: readonly RulesRow[],
): Promise<EventInfo | undefined> {
  const asking = ownersAsking(
    owners.map((o) => ({
      id: o.profile_id,
      rules: storedBuilt(o.built).filter(dependsOnPeople),
    })),
  );
  if (asking.length === 0 || !event.created_by) return undefined;
  const plan = readPlan(event);
  return await eventInfo(db, event.created_by, plan, asking, encryptionKeyFromEnv, null);
}

interface RulesRow {
  profile_id: string;
  built: unknown;
  states: unknown;
  named: unknown;
}

/** The dates still to come that answers count for: a vote's, or the one it found. */
function openDates(event: Event, now: number): EventDate[] {
  if (event.mode !== "vote") return [];
  const coming = event.event_proposal_dates.filter((d) => Date.parse(d.starts_at) > now);
  if (event.status === "pending") return coming;
  return event.status === "scheduled" ? coming.filter((d) => d.chosen_at !== null) : [];
}

/** What one person's rules say about an event's dates now; a date they said no to is settled. */
function checkDates(
  owner: RulesRow,
  event: Event,
  groupMembers: readonly string[],
  invited: readonly string[],
  answerOf: ReadonlyMap<string, string>,
  now: number,
  info?: EventInfo,
) {
  const rules = storedBuilt(owner.built).filter(dependsOnPeople);
  const states = statesById(storedStates(owner.states));
  const named = storedTimes(owner.named);
  const asked = rules.flatMap(peopleAsked);
  const others = [...new Set([...invited, ...asked])].filter((id) => id !== owner.profile_id);
  return openDates(event, now).flatMap((date) => {
    const mine = answerOf.get(`${date.id}:${owner.profile_id}`);
    if (mine === "declined") return [];
    const span = { start: Date.parse(date.starts_at), end: Date.parse(date.ends_at) };
    const days = new Days(span.start, span.end);
    const coming = answered(
      others,
      new Set(invited),
      (id) => answerOf.get(`${date.id}:${id}`) as Answer | undefined,
      days.range,
    );
    const context = {
      groupId: event.group_id,
      memberIds: groupMembers,
      now,
      states,
      coming,
      named,
      event: info,
    };
    const unmet = unmetRule(rules, context, span, days);
    return unmet ? [{ date, mine, ...unmet }] : [];
  });
}

async function membersOf(db: Db, groupIds: string[]): Promise<Map<string, string[]>> {
  const { data, error } = await db
    .from("group_members")
    .select("group_id, profile_id")
    .in("group_id", groupIds);
  if (error) throw error;
  const out = new Map<string, string[]>();
  for (const m of data as { group_id: string; profile_id: string }[]) {
    out.set(m.group_id, [...(out.get(m.group_id) ?? []), m.profile_id]);
  }
  return out;
}

/** The caller's own notes, by event. Nothing more is read when no rule of theirs asks who comes. */
export async function ruleNotes(
  db: Db,
  me: string,
  events: readonly Event[],
  invitedTo: ReadonlyMap<string, string[]>,
  answerOf: ReadonlyMap<string, string>,
  nameOf: (id: string) => string,
  lang: Lang,
  now = Date.now(),
): Promise<Map<string, RuleNote[]>> {
  const out = new Map<string, RuleNote[]>();
  const open = events.filter((e) => openDates(e, now).length > 0);
  if (open.length === 0) return out;
  const { data, error } = await db
    .from("personal_rules")
    .select("profile_id, built, states, named")
    .eq("profile_id", me)
    .maybeSingle();
  if (error) throw error;
  if (!data || !storedBuilt(data.built).some(dependsOnPeople)) return out;
  const [members, world] = await Promise.all([
    membersOf(db, [...new Set(open.map((e) => e.group_id))]),
    ruleWorld(db, me),
  ]);
  const names = namesIn(world);
  for (const event of open) {
    const invited = invitedTo.get(event.id) ?? [];
    const found = checkDates(
      data as RulesRow,
      event,
      members.get(event.group_id) ?? invited,
      invited,
      answerOf,
      now,
      await about(db, event, [data as RulesRow]),
    );
    if (found.length === 0) continue;
    out.set(
      event.id,
      found.map(({ date, rule, missing }) => ({
        dateId: date.id,
        say: sayRule(rule, names, lang),
        missing: missing.map(nameOf),
      })),
    );
  }
  return out;
}

/**
 * After someone answered or left: a notification to everyone else who has said
 * yes to a date that their own rule now says no to. Once while the vote is
 * open and once when its date is found (`tell_rule_owner` keeps count).
 */
export async function tellRuleOwners(
  db: Db,
  proposalId: string,
  by: string,
  now = Date.now(),
): Promise<void> {
  const { data: event, error } = await db
    .from("event_proposals")
    .select(
      "id, group_id, status, mode, created_by, title, place, note, settings, event_proposal_dates(id, starts_at, ends_at, chosen_at), event_invitees(profile_id)",
    )
    .eq("id", proposalId)
    .maybeSingle();
  if (error) throw error;
  if (!event || openDates(event as unknown as Event, now).length === 0) return;
  const invited = (event.event_invitees as { profile_id: string }[]).map((i) => i.profile_id);
  const { data: rows, error: rulesErr } = await db
    .from("personal_rules")
    .select("profile_id, built, states, named")
    .in(
      "profile_id",
      invited.filter((id) => id !== by),
    );
  if (rulesErr) throw rulesErr;
  const owners = (rows as RulesRow[]).filter((r) => storedBuilt(r.built).some(dependsOnPeople));
  if (owners.length === 0) return;

  const dates = event.event_proposal_dates as EventDate[];
  const [members, answers, people] = await Promise.all([
    membersOf(db, [event.group_id as string]),
    db
      .from("event_responses")
      .select("date_id, profile_id, response")
      .in(
        "date_id",
        dates.map((d) => d.id),
      ),
    db.from("profiles").select("id, display_name").in("id", invited),
  ]);
  if (answers.error) throw answers.error;
  if (people.error) throw people.error;
  const answerOf = new Map<string, string>(
    answers.data.map((a) => [`${a.date_id}:${a.profile_id}`, a.response]),
  );
  const nameOf = new Map(people.data.map((p) => [p.id as string, p.display_name as string | null]));
  const info = await about(db, event as unknown as Event, owners);
  for (const owner of owners) {
    // Only where they have said yes: until then they see the note as they vote.
    const found = checkDates(
      owner,
      event as unknown as Event,
      members.get(event.group_id as string) ?? invited,
      invited,
      answerOf,
      now,
      info,
    ).find((f) => f.mine === "accepted" || f.mine === "maybe");
    if (!found) continue;
    const missing = found.missing.map((id) => nameOf.get(id)?.trim() || NO_NAME);
    const { error: told } = await db.rpc("tell_rule_owner", {
      p_proposal_id: proposalId,
      p_profile_id: owner.profile_id,
      p_stage: event.status === "scheduled" ? "agreed" : "vote",
      p_missing: missing.length > 0 && !missing.includes(NO_NAME) ? missing.join(" & ") : null,
    });
    if (told) throw told;
  }
}
