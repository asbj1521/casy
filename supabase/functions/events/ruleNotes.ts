/**
 * A person's own rules on the dates they are asked about or going to (#293,
 * #296): "only if Anders is there" once he has said no, a question only they can
 * answer, what they wanted to be asked about first or told. The app never
 * changes anyone's answer. It tells the rule's owner, and nobody else: with the
 * date in their own list (`ruleNotes`, `ruleAsks`), and with a notification when
 * something changed after they answered (`tellRuleOwners`) or the date comes
 * closer (`checkNearDates`, once a day).
 */
import { runSkill } from "../_shared/ai.ts";
import {
  type BuiltRule,
  Days,
  dependsOnOwn,
  dependsOnPeople,
  peopleAsked,
  storedBuilt,
} from "../_shared/builtRules.ts";
import { MAX_QUESTION, questionKey, questionsOf } from "../_shared/askMe.ts";
import { HttpError } from "../_shared/http.ts";
import { NO_NAME, type Lang } from "../_shared/i18n.ts";
import { eventInfo, ownersAsking, readPlan } from "../_shared/eventReads.ts";
import { encryptionKeyFromEnv } from "../_shared/secretBox.ts";
import type { EventInfo } from "../_shared/eventAsks.ts";
import { forecastsNear } from "../_shared/forecasts.ts";
import { storedTimes } from "../_shared/namedTime.ts";
import type { OwnTime } from "../_shared/ownTime.ts";
import { winterWeekOf } from "../_shared/schoolHolidays.ts";
import { homeOf } from "../_shared/travel.ts";
import { asksWeather, type Part } from "../_shared/weather.ts";
import { checkDate, type Found, isChecked } from "../_shared/ruleChecks.ts";
import { statesById, storedStates } from "../_shared/ruleStates.ts";
import { namesIn, ruleWorld } from "../_shared/ruleWorld.ts";
import { sayRule, sayWhen } from "../_shared/saidRule.ts";
import type { Db } from "../_shared/supabaseAdmin.ts";
import { type Answer, answered } from "../_shared/whoComes.ts";
import { groupBusy } from "../groups/busy.ts";

export interface RuleNote {
  dateId: string;
  /** The rule, as Dine regler says it. */
  say: string;
  /** Who it asks for that isn't coming; none when it only counts. */
  missing: string[];
}

/** What a rule asks or tells of a date (#296); on its own, as an older app reads every `ruleNotes` as "no longer fits". */
export interface RuleAsk {
  dateId: string;
  kind: "question" | "ask" | "tell";
  /** When the rule holds: "dagen før en eksamen". */
  say: string;
  question?: string;
  answer?: boolean;
}

export interface Notes {
  ruleNotes: RuleNote[];
  ruleAsks: RuleAsk[];
}

export interface EventDate {
  id: string;
  starts_at: string;
  ends_at: string;
  chosen_at: string | null;
}

export interface Event {
  id: string;
  group_id: string;
  status: string;
  mode: string;
  created_by: string | null;
  title: string;
  place: string | null;
  note: string | null;
  settings: unknown;
  /** What it is likely to cause (#113), as stored. */
  impact?: unknown;
  event_proposal_dates: EventDate[];
}

export interface RulesRow {
  profile_id: string;
  built: unknown;
  states: unknown;
  named: unknown;
  town: string | null;
  winter_week: number | null;
  travel_by: string | null;
}

/** What is read of someone's rules, as `RulesRow` has it. */
export const RULES = "profile_id, built, states, named, town, winter_week, travel_by";

export const EVENT =
  "id, group_id, status, mode, created_by, title, place, note, settings, impact, event_proposal_dates(id, starts_at, ends_at, chosen_at), event_invitees(profile_id)";
export type EventRow = Event & { event_invitees: { profile_id: string }[] };

const checkedRules = (row: Pick<RulesRow, "built">): BuiltRule[] =>
  storedBuilt(row.built).filter(isChecked);

/**
 * What these people's rules may ask about an event itself (#295): only what
 * was read when it was planned, or read now (`run`) for one planned on the
 * website or in an older app, which say nothing while they search.
 */
export async function about(
  db: Db,
  event: Event,
  owners: readonly RulesRow[],
  run: typeof runSkill | null = null,
  rulesOf: (row: RulesRow) => BuiltRule[] = checkedRules,
): Promise<EventInfo | undefined> {
  const asking = ownersAsking(
    owners.map((o) => ({ id: o.profile_id, rules: rulesOf(o), home: homeOf(o) })),
  );
  if (asking.length === 0 || !event.created_by) return undefined;
  const plan = readPlan(event);
  return await eventInfo(db, event.created_by, plan, asking, encryptionKeyFromEnv, run);
}

/** The dates still to come that answers count for: a vote's, or the one it found. */
export function openDates(event: Event, now: number): EventDate[] {
  if (event.mode !== "vote") return [];
  const coming = event.event_proposal_dates.filter((d) => Date.parse(d.starts_at) > now);
  if (event.status === "pending") return coming;
  return event.status === "scheduled" ? coming.filter((d) => d.chosen_at !== null) : [];
}

/** What one person has told us that the answer hangs on, beside the rules themselves. */
export interface OwnerTold {
  /** By date, then question. */
  answers: ReadonlyMap<string, ReadonlyMap<string, boolean>>;
  own?: OwnTime;
  /** The forecast for their town (#297). */
  weather?: readonly Part[];
}

/** Their answers about these dates, and their own time around them when a rule looks at it. */
export async function told(
  db: Db,
  owner: RulesRow,
  dates: readonly EventDate[],
  rules: readonly BuiltRule[] = checkedRules(owner),
): Promise<OwnerTold> {
  const answers = new Map<string, Map<string, boolean>>();
  if (questionsOf(rules).length > 0 && dates.length > 0) {
    const { data, error } = await db
      .from("event_rule_answers")
      .select("date_id, question, yes")
      .eq("profile_id", owner.profile_id)
      .in(
        "date_id",
        dates.map((d) => d.id),
      );
    if (error) throw error;
    for (const a of data as { date_id: string; question: string; yes: boolean }[]) {
      answers.set(a.date_id, (answers.get(a.date_id) ?? new Map()).set(a.question, a.yes));
    }
  }
  if (dates.length === 0) return { answers };
  const first = Math.min(...dates.map((d) => Date.parse(d.starts_at)));
  const near = await forecastsNear(db, [{ rules, town: owner.town }], first);
  const weather = near.get(owner.town ?? "");
  if (!rules.some(dependsOnOwn)) return { answers, weather };
  const from = new Date(first);
  const to = new Date(Math.max(...dates.map((d) => Date.parse(d.ends_at))));
  const id = owner.profile_id;
  const { own } = await groupBusy(db, "", [id], from, to, { rules: false, ownOf: id });
  return { answers, own, weather };
}

/** Their time without this date itself: a plan is not "another plan the same day" as itself. */
function without(own: OwnTime | undefined, span: { start: number; end: number }) {
  const other = (s: { start: number; end: number }) => s.start !== span.start || s.end !== span.end;
  return own && { ...own, busy: own.busy.filter(other), plans: own.plans.filter(other) };
}

/** Everything one person's rules can ask about one date, as it is now. */
export function contextOn(
  owner: RulesRow,
  event: Event,
  groupMembers: readonly string[],
  invited: readonly string[],
  answerOf: ReadonlyMap<string, string>,
  now: number,
  { answers, own, weather }: OwnerTold,
  info: EventInfo | undefined,
  date: EventDate,
  days: Days,
  rules: readonly BuiltRule[],
) {
  const others = [...new Set([...invited, ...rules.flatMap(peopleAsked)])];
  return {
    groupId: event.group_id,
    memberIds: groupMembers,
    now,
    states: statesById(storedStates(owner.states)),
    coming: answered(
      others.filter((id) => id !== owner.profile_id),
      new Set(invited),
      (id) => answerOf.get(`${date.id}:${id}`) as Answer | undefined,
      days.range,
    ),
    named: storedTimes(owner.named),
    own: without(own, { start: Date.parse(date.starts_at), end: Date.parse(date.ends_at) }),
    event: info,
    answers: answers.get(date.id),
    weather,
    winterWeek: winterWeekOf(owner.winter_week),
    home: homeOf(owner),
  };
}

/** What one person's rules say about an event's dates now; a date they said no to is settled. */
function checkDates(
  owner: RulesRow,
  event: Event,
  groupMembers: readonly string[],
  invited: readonly string[],
  answerOf: ReadonlyMap<string, string>,
  now: number,
  theirs: OwnerTold,
  info?: EventInfo,
): (Found & { date: EventDate; mine: string | undefined })[] {
  const rules = checkedRules(owner);
  return openDates(event, now).flatMap((date) => {
    const mine = answerOf.get(`${date.id}:${owner.profile_id}`);
    if (mine === "declined") return [];
    const span = { start: Date.parse(date.starts_at), end: Date.parse(date.ends_at) };
    const days = new Days(span.start, span.end);
    const context = contextOn(
      owner,
      event,
      groupMembers,
      invited,
      answerOf,
      now,
      theirs,
      info,
      date,
      days,
      rules,
    );
    return checkDate(rules, context, span, days).map((found) => ({ ...found, date, mine }));
  });
}

export async function membersOf(db: Db, groupIds: string[]): Promise<Map<string, string[]>> {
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

/** The caller's own notes, by event. Nothing more is read when no rule of theirs has any to give. */
export async function ruleNotes(
  db: Db,
  me: string,
  events: readonly Event[],
  invitedTo: ReadonlyMap<string, string[]>,
  answerOf: ReadonlyMap<string, string>,
  nameOf: (id: string) => string,
  lang: Lang,
  now = Date.now(),
): Promise<Map<string, Notes>> {
  const out = new Map<string, Notes>();
  const open = events.filter((e) => openDates(e, now).length > 0);
  if (open.length === 0) return out;
  const { data, error } = await db
    .from("personal_rules")
    .select(RULES)
    .eq("profile_id", me)
    .maybeSingle();
  if (error) throw error;
  if (!data || checkedRules(data).length === 0) return out;
  const mine = data as RulesRow;
  const [members, world, mineTold] = await Promise.all([
    membersOf(db, [...new Set(open.map((e) => e.group_id))]),
    ruleWorld(db, me),
    told(
      db,
      mine,
      open.flatMap((e) => openDates(e, now)),
    ),
  ]);
  const names = namesIn(world);
  for (const event of open) {
    const invited = invitedTo.get(event.id) ?? [];
    const found = checkDates(
      mine,
      event,
      members.get(event.group_id) ?? invited,
      invited,
      answerOf,
      now,
      mineTold,
      await about(db, event, [mine]),
    );
    if (found.length === 0) continue;
    // One "no longer fits" for a date is enough.
    const unmet = found.filter(
      (f, i) =>
        f.kind === "unmet" && found.findIndex((x) => x.kind === "unmet" && x.date === f.date) === i,
    );
    out.set(event.id, {
      ruleNotes: unmet.map(({ date, rule, missing }) => ({
        dateId: date.id,
        say: sayRule(rule, names, lang),
        missing: missing.map(nameOf),
      })),
      ruleAsks: found.flatMap(({ kind, date, rule, question, answer }) =>
        kind === "unmet"
          ? []
          : [
              {
                dateId: date.id,
                kind,
                say: sayWhen(rule, names, lang),
                ...(question ? { question } : {}),
                ...(answer === undefined ? {} : { answer }),
              },
            ],
      ),
    });
  }
  return out;
}

/** Yes or no to a question of the caller's own about one date, or taken back (`yes` null). */
export async function answerRule(
  db: Db,
  me: string,
  dateId: string,
  asked: string,
  yes: boolean | null,
): Promise<void> {
  const question = questionKey(asked);
  if (question === "" || question.length > MAX_QUESTION + 20) {
    throw new HttpError(400, "That question is no longer asked.");
  }
  const { data, error } = await db
    .from("event_proposal_dates")
    .select("id, proposal_id, event_proposals!inner(event_invitees!inner(profile_id))")
    .eq("id", dateId)
    .eq("event_proposals.event_invitees.profile_id", me)
    .maybeSingle();
  if (error) throw error;
  if (!data) throw new HttpError(404, "That event no longer exists.");
  if (yes === null) {
    const { error: gone } = await db
      .from("event_rule_answers")
      .delete()
      .eq("profile_id", me)
      .eq("date_id", dateId)
      .eq("question", question);
    if (gone) throw gone;
    return;
  }
  // Only what a rule of theirs asks is kept.
  const { data: row, error: rulesErr } = await db
    .from("personal_rules")
    .select("built")
    .eq("profile_id", me)
    .maybeSingle();
  if (rulesErr) throw rulesErr;
  if (!questionsOf(storedBuilt(row?.built)).some((q) => questionKey(q) === question)) {
    throw new HttpError(400, "That question is no longer asked.");
  }
  const { error: failed } = await db.from("event_rule_answers").upsert(
    {
      profile_id: me,
      date_id: dateId,
      question,
      yes,
      answered_at: new Date().toISOString(),
    },
    { onConflict: "profile_id,date_id,question" },
  );
  if (failed) throw failed;
}

/** Everything needed to check one event for several people: who is in it, what they answered, their names. */
export async function around(db: Db, event: EventRow) {
  const invited = event.event_invitees.map((i) => i.profile_id);
  const [members, answers, people] = await Promise.all([
    membersOf(db, [event.group_id]),
    db
      .from("event_responses")
      .select("date_id, profile_id, response")
      .in(
        "date_id",
        event.event_proposal_dates.map((d) => d.id),
      ),
    db.from("profiles").select("id, display_name").in("id", invited),
  ]);
  if (answers.error) throw answers.error;
  if (people.error) throw people.error;
  const nameOf = new Map(people.data.map((p) => [p.id as string, p.display_name as string | null]));
  return {
    invited,
    members: members.get(event.group_id) ?? invited,
    answerOf: new Map<string, string>(
      answers.data.map((a) => [`${a.date_id}:${a.profile_id}`, a.response]),
    ),
    /** Who isn't coming, for the notification; null when one of them has no name. */
    said: (missing: readonly string[]) => {
      const names = missing.map((id) => nameOf.get(id)?.trim() || NO_NAME);
      return names.length > 0 && !names.includes(NO_NAME) ? names.join(" & ") : null;
    },
  };
}

/** Only where they have said yes: until then they see it as they vote. */
const saidYes = (f: { mine: string | undefined }) => f.mine === "accepted" || f.mine === "maybe";

/**
 * After someone answered or left: a notification to everyone else who has said
 * yes to a date that their own rule now says no to, or wanted to be asked or
 * told about because of who is coming. Once while the vote is open and once
 * when its date is found (`tell_rule_owner` keeps count).
 */
export async function tellRuleOwners(
  db: Db,
  proposalId: string,
  by: string,
  now = Date.now(),
): Promise<void> {
  const { data, error } = await db
    .from("event_proposals")
    .select(EVENT)
    .eq("id", proposalId)
    .maybeSingle();
  if (error) throw error;
  const event = data as unknown as EventRow | null;
  if (!event || openDates(event, now).length === 0) return;
  const { data: rows, error: rulesErr } = await db
    .from("personal_rules")
    .select(RULES)
    .in(
      "profile_id",
      event.event_invitees.map((i) => i.profile_id).filter((id) => id !== by),
    );
  if (rulesErr) throw rulesErr;
  const owners = (rows as RulesRow[]).filter((r) => checkedRules(r).some(dependsOnPeople));
  if (owners.length === 0) return;
  const [{ invited, members, answerOf, said }, info] = await Promise.all([
    around(db, event),
    about(db, event, owners),
  ]);
  for (const owner of owners) {
    const theirs = await told(db, owner, openDates(event, now));
    const found = checkDates(owner, event, members, invited, answerOf, now, theirs, info).find(
      (f) => saidYes(f) && f.kind !== "question" && dependsOnPeople(f.rule),
    );
    if (!found) continue;
    const { error: failed } = await db.rpc("tell_rule_owner", {
      p_proposal_id: proposalId,
      p_profile_id: owner.profile_id,
      p_stage: event.status === "scheduled" ? "agreed" : "vote",
      p_missing: said(found.missing),
    });
    if (failed) throw failed;
  }
}

/** How long before an agreed date a question of your own is asked again, and how far ahead the rest is looked at. */
const ASK_BEFORE_MS = 3 * 86_400_000;
const NEAR_MS = 10 * 86_400_000;

/**
 * Once a day (the rules-check function): the agreed dates of the next ten days
 * against the rules of those going. A question still open three days before is
 * sent, and so is what someone wanted to know, and a rule that has turned
 * against the date; each once for an event. Answers how many were told.
 */
export async function checkNearDates(db: Db, now = Date.now()): Promise<number> {
  const { data, error } = await db
    .from("event_proposals")
    .select(EVENT.replace("event_proposal_dates(", "event_proposal_dates!inner("))
    .eq("status", "scheduled")
    .eq("mode", "vote")
    .not("event_proposal_dates.chosen_at", "is", null)
    .gt("event_proposal_dates.starts_at", new Date(now).toISOString())
    .lt("event_proposal_dates.starts_at", new Date(now + NEAR_MS).toISOString())
    .limit(1000);
  if (error) throw error;
  const events = data as unknown as EventRow[];
  const everyone = [...new Set(events.flatMap((e) => e.event_invitees.map((i) => i.profile_id)))];
  const rows: RulesRow[] = [];
  for (let i = 0; i < everyone.length; i += 200) {
    const { data: some, error: rulesErr } = await db
      .from("personal_rules")
      .select(RULES)
      .in("profile_id", everyone.slice(i, i + 200));
    if (rulesErr) throw rulesErr;
    rows.push(...(some as RulesRow[]).filter((r) => checkedRules(r).length > 0));
  }
  let sent = 0;
  for (const event of events) {
    const owners = rows.filter((r) =>
      event.event_invitees.some((i) => i.profile_id === r.profile_id),
    );
    if (owners.length === 0) continue;
    try {
      const [{ invited, members, answerOf }, info, before] = await Promise.all([
        around(db, event),
        about(db, event, owners, runSkill),
        db
          .from("event_rule_alerts")
          .select("profile_id")
          .eq("proposal_id", event.id)
          .eq("stage", "agreed"),
      ]);
      if (before.error) throw before.error;
      // Told when somebody answered: who comes isn't news to them.
      const knows = new Set(before.data.map((a) => a.profile_id as string));
      for (const owner of owners) {
        const theirs = await told(db, owner, openDates(event, now));
        const found = checkDates(owner, event, members, invited, answerOf, now, theirs, info);
        for (const [stage, topic, is] of NEAR) {
          const news = (f: Near) => !(knows.has(owner.profile_id) && dependsOnPeople(f.rule));
          if (!found.some((f) => saidYes(f) && is(f, now) && news(f))) continue;
          const { data: first, error: failed } = await db.rpc("tell_rule_owner", {
            p_proposal_id: event.id,
            p_profile_id: owner.profile_id,
            p_stage: stage,
            p_missing: null,
            p_topic: topic,
          });
          if (failed) throw failed;
          if (first) sent++;
        }
      }
    } catch (err) {
      // One event's trouble never stops the rest.
      console.error(`rules-check: event ${event.id} failed`, err);
    }
  }
  return sent;
}

/** A forecast further ahead than this turns too often to send anybody a notification about. */
const WEATHER_MS = 4 * 86_400_000;
const settledWeather = (f: Near, now: number) =>
  !asksWeather(f.rule) || Date.parse(f.date.starts_at) - now < WEATHER_MS;

type Near = Found & { date: EventDate };
/** What is told as a date comes closer. */
const NEAR: [stage: string, topic: string, is: (f: Near, now: number) => boolean][] = [
  [
    "ask",
    "rule_ask",
    (f, now) =>
      f.kind === "question" &&
      f.answer === undefined &&
      Date.parse(f.date.starts_at) - now < ASK_BEFORE_MS,
  ],
  ["tell", "rule_tell", (f, now) => f.kind === "tell" && settledWeather(f, now)],
  ["turned", "rule_turned", (f) => f.kind === "unmet" && !asksWeather(f.rule)],
  [
    "weather",
    "rule_weather",
    (f, now) => f.kind === "unmet" && asksWeather(f.rule) && settledWeather(f, now),
  ],
];
