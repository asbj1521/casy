/**
 * "Er du med?" (#342): an event whose date is set that somebody on it asks you to. Until you
 * say yes it is no event of yours, so it comes on its own; its screen is the event's own
 * (DatedScreen), drawn from this. The app's is in CasyCore's Events.swift.
 */
import type { EventAsk, EventInvitee, SuggestedEvent } from "@/api/events";
import type { DatedEvent } from "@/lib/myEvents";

/** The event as its screen shows it: those going, with nothing said of who asked whom. */
export function askedEvent(ask: EventAsk): DatedEvent {
  return {
    id: ask.id,
    group: ask.group,
    title: ask.title,
    place: ask.place,
    note: ask.note,
    settings: ask.settings,
    status: "scheduled",
    mode: "vote",
    answerBy: null,
    createdBy: { id: null, name: ask.askedBy, isYou: false },
    createdAt: ask.start,
    updatedAt: ask.start,
    currentDate: { id: ask.id, start: ask.start, end: ask.end },
    candidates: [],
    invitees: ask.people.map((p) => ({ ...p, isYou: false, response: "accepted" })),
    declinedDates: [],
  };
}

/** Members of the group (`members`) who can still be asked: not on it, and not asked already. */
export function canBeAsked<M extends { profileId: string }>(
  event: Pick<SuggestedEvent, "invitees" | "asked">,
  members: M[],
): M[] {
  const known = new Set([...event.invitees, ...(event.asked ?? [])].map((p) => p.profileId));
  return members.filter((m) => !known.has(m.profileId));
}

/** Those asked since the date was set, as faces beside the others: a no, or nothing yet. */
export function askedPeople(
  event: Pick<SuggestedEvent, "asked">,
  members: { profileId: string; name: string; avatarUrl?: string | null }[],
): EventInvitee[] {
  return (event.asked ?? []).flatMap(({ profileId, no }) => {
    const m = members.find((x) => x.profileId === profileId);
    if (!m) return [];
    const response = no ? ("declined" as const) : null;
    return [{ profileId, name: m.name, avatarUrl: m.avatarUrl ?? null, isYou: false, response }];
  });
}
