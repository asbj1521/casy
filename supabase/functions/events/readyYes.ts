/**
 * Which dates of the votes someone is asked about their yes is ready for
 * (#299, _shared/readyYes.ts): one they haven't answered, that their rule is
 * about, that they are free on as far as their calendars know, and that is not
 * near something important of theirs. What they would skip gives way, as when we
 * look for dates. Without a calendar, or with one that is outdated, nothing is
 * ready, and `off` says why. Theirs alone, and nothing is answered here: it goes
 * when they send it, as any other answer.
 */
import { Days, storedBuilt } from "../_shared/builtRules.ts";
import { impactOn, strongestClash } from "../_shared/dayScores.ts";
import { cleanProfile } from "../_shared/profileAi.ts";
import { factsOfMembers } from "../_shared/rankDates.ts";
import { answering, isReady } from "../_shared/readyYes.ts";
import type { Db } from "../_shared/supabaseAdmin.ts";
import { groupBusy } from "../groups/busy.ts";
import {
  about,
  around,
  contextOn,
  EVENT,
  type Event,
  type EventRow,
  membersOf,
  openDates,
  RULES,
  type RulesRow,
  told,
} from "./ruleNotes.ts";

const spanOf = (d: { starts_at: string; ends_at: string }) => ({
  start: Date.parse(d.starts_at),
  end: Date.parse(d.ends_at),
});

export interface Ready {
  /** The dates a yes is ready for. */
  dates: string[];
  /** Why none is, though their rule has one: nothing tells us whether they are free. */
  off?: "outdated" | "noCalendar";
}

/** By event; nothing more is read when no rule of theirs answers. */
export async function readyYes(
  db: Db,
  me: string,
  events: readonly Event[],
  invitedTo: ReadonlyMap<string, string[]>,
  answerOf: ReadonlyMap<string, string>,
  now = Date.now(),
): Promise<Map<string, Ready>> {
  const out = new Map<string, Ready>();
  const unanswered = (e: Event) =>
    e.status === "pending" ? openDates(e, now).filter((d) => !answerOf.has(`${d.id}:${me}`)) : [];
  const open = events.filter((e) => unanswered(e).length > 0);
  if (open.length === 0) return out;
  const { data, error } = await db
    .from("personal_rules")
    .select(RULES)
    .eq("profile_id", me)
    .maybeSingle();
  if (error) throw error;
  const mine = data as unknown as RulesRow | null;
  const rules = answering(storedBuilt(mine?.built));
  if (!mine || rules.length === 0) return out;
  const [members, mineTold, [facts]] = await Promise.all([
    membersOf(db, [...new Set(open.map((e) => e.group_id))]),
    told(db, mine, open.flatMap(unanswered), rules),
    factsOfMembers(db, [me]),
  ]);
  await Promise.all(
    open.map(async (event) => {
      const invited = invitedTo.get(event.id) ?? [];
      const group = members.get(event.group_id) ?? invited;
      const info = await about(db, event, [mine], null, () => rules);
      const profile = event.impact ? cleanProfile(event.impact) : null;
      const single = (event.settings as { kind?: string } | null)?.kind === "single";
      const dates = unanswered(event).filter((date) => {
        const span = spanOf(date);
        // Near something important they look for themselves, as in the app.
        if (strongestClash(impactOn(profile, span, single), facts)) return false;
        const days = new Days(span.start, span.end);
        const context = contextOn(
          mine,
          event,
          group,
          invited,
          answerOf,
          now,
          mineTold,
          info,
          date,
          days,
          rules,
        );
        return isReady(rules, context, span, days);
      });
      if (dates.length === 0) return;
      const spans = dates.map(spanOf);
      const { outdated, truncated, ownKnown, ownTaken } = await groupBusy(
        db,
        event.group_id,
        [...new Set([...group, me])],
        new Date(Math.min(...spans.map((s) => s.start))),
        new Date(Math.max(...spans.map((s) => s.end))),
        { ownOf: me },
      );
      if (truncated) return;
      const taken = (ownTaken ?? []).map((b) => [Date.parse(b.start), Date.parse(b.end)]);
      const free = dates.filter((d, i) => {
        const { start, end } = spans[i];
        return !taken.some(([s, e]) => s < end && e > start);
      });
      if (free.length === 0) return;
      const off = !ownKnown ? "noCalendar" : outdated[me] ? "outdated" : undefined;
      out.set(event.id, off ? { dates: [], off } : { dates: free.map((d) => d.id) });
    }),
  );
  return out;
}

/** For the notification that someone has suggested dates: how many a yes is ready for, and of how many. */
export async function readyIn(
  db: Db,
  me: string,
  proposalId: string,
  now = Date.now(),
): Promise<{ ready: number; of: number }> {
  const none = { ready: 0, of: 0 };
  // Most have no such rule, and then the event isn't read at all.
  const { data: row, error: rulesErr } = await db
    .from("personal_rules")
    .select("built")
    .eq("profile_id", me)
    .maybeSingle();
  if (rulesErr) throw rulesErr;
  if (answering(storedBuilt(row?.built)).length === 0) return none;
  const { data, error } = await db
    .from("event_proposals")
    .select(EVENT)
    .eq("id", proposalId)
    .maybeSingle();
  if (error) throw error;
  const event = data as unknown as EventRow | null;
  if (!event) return none;
  const { invited, answerOf } = await around(db, event);
  const ready = await readyYes(db, me, [event], new Map([[event.id, invited]]), answerOf, now);
  return { ready: ready.get(event.id)?.dates.length ?? 0, of: openDates(event, now).length };
}
