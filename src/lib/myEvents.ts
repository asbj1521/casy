/**
 * How the My events page sorts suggested events. Pure, so the rules (which
 * section an event belongs in, who it's waiting for) are tested rather than
 * trusted to the page.
 */
import { needsYourAnswer, type SuggestedEvent } from "@/api/events";
import { isVote, upcomingDates, voteStage, type VoteEvent } from "@/lib/vote";

/** An event with a date on offer, or, once scheduled, the date it's on. */
export type DatedEvent = SuggestedEvent & {
  currentDate: NonNullable<SuggestedEvent["currentDate"]>;
};

interface EventSections {
  /** A vote with dates you haven't answered yet (#74): the swiping to do. */
  toSwipe: VoteEvent[];
  /** A vote you've answered: waiting for the others, or for the suggester to choose. */
  voting: VoteEvent[];
  /** Everyone accepted, and the date hasn't passed. */
  scheduled: DatedEvent[];
  /** Past, or no date left. Cancelled events aren't kept anywhere. */
  closed: SuggestedEvent[];
}

const hasDate = (e: SuggestedEvent): e is DatedEvent => e.currentDate !== null;
const bySoonest = (a: DatedEvent, b: DatedEvent) =>
  Date.parse(a.currentDate.start) - Date.parse(b.currentDate.start);

export function sectionEvents(events: SuggestedEvent[], now = Date.now()): EventSections {
  const sections: EventSections = {
    toSwipe: [],
    voting: [],
    scheduled: [],
    closed: [],
  };
  const firstDate = new Map<string, number>();
  for (const e of events) {
    // A cancelled event has nothing left to act on or learn from, so it's
    // dropped rather than filed away to look at later.
    if (e.status === "cancelled") continue;
    // A vote still being answered has no date yet, only dates to come; with
    // none left, it's over.
    if (isVote(e) && e.status === "pending") {
      const dates = upcomingDates(e, now);
      if (dates.length === 0) sections.closed.push(e);
      else {
        firstDate.set(e.id, Date.parse(dates[0].start));
        (needsYourAnswer(e, now) ? sections.toSwipe : sections.voting).push(e);
      }
      continue;
    }
    if (!hasDate(e) || Date.parse(e.currentDate.end) <= now) sections.closed.push(e);
    else if (e.status === "scheduled") sections.scheduled.push(e);
    // Anything else still pending is a one-date event from before votes
    // (#159), called off by the migration: nothing to answer any more.
    else sections.closed.push(e);
  }
  // Soonest first where there's a date to act on; most recent first for the rest.
  const byFirstDate = (a: VoteEvent, b: VoteEvent) =>
    (firstDate.get(a.id) ?? 0) - (firstDate.get(b.id) ?? 0);
  sections.toSwipe.sort(byFirstDate);
  sections.voting.sort(byFirstDate);
  sections.scheduled.sort(bySoonest);
  sections.closed.sort((a, b) => Date.parse(b.updatedAt) - Date.parse(a.updatedAt));
  return sections;
}

/**
 * The next agreed event you and a friend are both in (#306, their sheet in Venner). Not one
 * either of you said no to.
 */
export function nextTogether(
  events: SuggestedEvent[],
  profileId: string,
  now = Date.now(),
): DatedEvent | null {
  const isIn = (e: DatedEvent, person: SuggestedEvent["invitees"][number]) =>
    (person.response ??
      e.candidates.find((c) => c.id === e.currentDate.id)?.answers[person.profileId]) !==
    "declined";
  return (
    sectionEvents(events, now).scheduled.find(
      (e) =>
        e.invitees.some((p) => p.profileId === profileId && isIn(e, p)) &&
        e.invitees.every((p) => !p.isYou || isIn(e, p)),
    ) ?? null
  );
}

/** Which section an event is in: what it needs from you, or that it's over. */
type EventStage = keyof EventSections;

/** The sections in the order the page shows them. */
const STAGES: readonly EventStage[] = ["toSwipe", "voting", "scheduled", "closed"];

/** Every event the page shows, section by section, each with its section. */
export type StagedEvent =
  | { stage: "toSwipe"; event: VoteEvent }
  | { stage: "voting"; event: VoteEvent }
  | { stage: "scheduled"; event: DatedEvent }
  | { stage: "closed"; event: SuggestedEvent };

export function eventsInOrder(sections: EventSections): StagedEvent[] {
  return STAGES.flatMap((stage) =>
    sections[stage].map((event) => ({ stage, event }) as StagedEvent),
  );
}

/**
 * How long a past event stays at the bottom of a phone's list, greyed out,
 * before it drops off (#103). Only the list: the event itself is kept as the
 * privacy policy says (cleanup_old_data).
 */
const PAST_KEPT_MS = 7 * 24 * 60 * 60 * 1000;

/**
 * When an event became past: its date (or a vote's last date) ended, or,
 * with no date left, when that was settled.
 */
function endedAt(e: SuggestedEvent): number {
  if (e.status !== "no_date") {
    if (e.currentDate) return Date.parse(e.currentDate.end);
    if (e.candidates.length > 0) return Math.max(...e.candidates.map((c) => Date.parse(c.end)));
  }
  return Date.parse(e.updatedAt);
}

/**
 * A phone's Aftaler in its three groups (#177): what needs you now (a vote
 * waiting for your answers, or one whose dates all have a "can't" and you
 * suggested, so you choose), what is to come (votes waiting for the others
 * and agreed events, soonest first), and what is over, most recent first,
 * for PAST_KEPT_MS after it ended. Each keeps its stage, which says how it
 * is drawn.
 */
export function phoneEventGroups(
  events: SuggestedEvent[],
  now = Date.now(),
): { answer: StagedEvent[]; coming: StagedEvent[]; past: StagedEvent[] } {
  const staged = eventsInOrder(sectionEvents(events, now));
  const yours = (s: StagedEvent) =>
    s.stage === "toSwipe" ||
    (s.stage === "voting" && s.event.createdBy.isYou && voteStage(s.event, now) === "choose");
  const answer = staged.filter(yours);
  const coming = staged
    .filter((s) => s.stage !== "closed" && !yours(s))
    .sort((a, b) => startsAt(a, now) - startsAt(b, now));
  const past = staged
    .filter((s) => s.stage === "closed" && now - endedAt(s.event) < PAST_KEPT_MS)
    .sort((a, b) => endedAt(b.event) - endedAt(a.event));
  return { answer, coming, past };
}

/** When an event still to come starts: its date, or a vote's first date to come. */
function startsAt(s: StagedEvent, now: number): number {
  if (s.stage === "scheduled") return Date.parse(s.event.currentDate.start);
  if (s.stage === "voting" || s.stage === "toSwipe") {
    const first = upcomingDates(s.event, now)[0];
    return first ? Date.parse(first.start) : Infinity;
  }
  return Infinity;
}
