/**
 * Events Casy has agreed on (#172), as busy time in a group's search: each
 * member's own scheduled events at their decided date, so a new plan doesn't
 * land on top of one, whether or not it was ever put into a calendar. Only
 * the times cross over, never what the event is. A member who said no to the
 * decided date isn't going, so it isn't theirs. An event also written into a
 * calendar is then there twice, which the search's merging makes one.
 */
import { currentDate } from "./events.ts";
import { repeatAt, repeatKeeps, ruleOf } from "./series.ts";

/** At most this many times of a repeating event are counted: a daily one's two years. */
const MAX_TIMES = 800;

/** One agreed event, read once for everyone who is in it. */
export interface AgreedEvent {
  id?: string;
  group_id?: string;
  /** A repeating event (#94) is busy every time from its agreed date. */
  settings?: { repeat?: unknown; timeZone?: string } | null;
  event_invitees: { profile_id: string }[];
  dates: {
    starts_at: string;
    ends_at: string;
    declined_at: string | null;
    created_at: string;
    chosen_at: string | null;
    /** Those who said no to it. */
    event_responses: { profile_id: string }[];
  }[];
}

/** The busy blocks agreed events give each member within [from, to). */
export function agreedBusy(
  events: readonly AgreedEvent[],
  from: Date,
  to: Date,
  withGroup = false,
): Map<string, { start: string; end: string; groupId?: string }[]> {
  const busy = new Map<string, { start: string; end: string; groupId?: string }[]>();
  for (const event of events) {
    const date = currentDate(event.dates);
    if (!date) continue;
    const start = Date.parse(date.starts_at);
    const length = Date.parse(date.ends_at) - start;
    const { settings } = event;
    const rule = settings?.repeat ? ruleOf(settings.repeat) : null;
    const blocks: { start: string; end: string; groupId?: string }[] = [];
    // Which group, only for rules (#294); never sent with the busy times.
    const group = withGroup && event.group_id ? { groupId: event.group_id } : {};
    for (let k = 0; k < (rule ? MAX_TIMES : 1); k++) {
      const s = k === 0 ? start : repeatAt(start, k, rule!, settings?.timeZone);
      if (s >= to.getTime()) break;
      if (k > 0 && !repeatKeeps(start, s, rule!, settings?.timeZone)) continue;
      if (s + length <= from.getTime()) continue;
      blocks.push(
        k === 0
          ? { start: date.starts_at, end: date.ends_at, ...group }
          : { start: new Date(s).toISOString(), end: new Date(s + length).toISOString(), ...group },
      );
    }
    if (blocks.length === 0) continue;
    for (const { profile_id } of event.event_invitees) {
      if (date.event_responses.some((no) => no.profile_id === profile_id)) continue;
      busy.set(profile_id, [...(busy.get(profile_id) ?? []), ...blocks]);
    }
  }
  return busy;
}
