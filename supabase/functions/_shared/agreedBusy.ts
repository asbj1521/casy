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

export interface AgreedInvite {
  profile_id: string;
  event_proposals: {
    group_id?: string;
    /** A repeating event (#94) is busy every time from its agreed date. */
    settings?: { repeat?: unknown; timeZone?: string } | null;
    event_proposal_dates: {
      id: string;
      starts_at: string;
      ends_at: string;
      declined_at: string | null;
      created_at: string;
      chosen_at: string | null;
    }[];
  };
}

/**
 * The busy blocks agreed events give each member within [from, to): `declined`
 * holds "dateId:profileId" for every no.
 */
export function agreedBusy(
  invites: AgreedInvite[],
  declined: ReadonlySet<string>,
  from: Date,
  to: Date,
  withGroup = false,
): Map<string, { start: string; end: string; groupId?: string }[]> {
  const busy = new Map<string, { start: string; end: string; groupId?: string }[]>();
  for (const invite of invites) {
    const date = currentDate(invite.event_proposals.event_proposal_dates);
    if (!date) continue;
    if (declined.has(`${date.id}:${invite.profile_id}`)) continue;
    const start = Date.parse(date.starts_at);
    const length = Date.parse(date.ends_at) - start;
    const settings = invite.event_proposals.settings;
    const rule = settings?.repeat ? ruleOf(settings.repeat) : null;
    const blocks = busy.get(invite.profile_id) ?? [];
    // Which group, only for rules (#294); never sent with the busy times.
    const group =
      withGroup && invite.event_proposals.group_id
        ? { groupId: invite.event_proposals.group_id }
        : {};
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
    if (blocks.length > 0) busy.set(invite.profile_id, blocks);
  }
  return busy;
}
