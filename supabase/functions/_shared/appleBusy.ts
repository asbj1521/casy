/**
 * Every event calendar in an iCloud account, reduced to busy intervals.
 *
 * Shared by calendar-add-apple (the first fetch, when the account is
 * connected) and the scheduled sync, so both read an account the same way.
 * Throws CalDavError (CalDavLoginError for a refused password) for anything
 * wrong with the account or iCloud.
 *
 * It also reports the UID of every event it saw, across all the account's
 * calendars: that is how the sync notices an entry Casy added being deleted
 * by hand (calendarWrites.ts). The UIDs are only compared, never stored.
 */
import {
  discoverCalendars,
  fetchEventDocuments,
  mapPool,
  type CalDavCredentials,
} from "./caldav.ts";
import { blocksOf, fetchFeedText, parseBusyIntervals } from "./ics.ts";
import { mergeIntervals, type RawBusyInterval } from "./intervals.ts";

// Calendars fetched at once: fast enough, gentle enough not to trip rate limits.
const CALENDAR_CONCURRENCY = 4;

export interface AppleCalendarBusy {
  /** The calendar's CalDAV id: calendar_sources.external_calendar_id. */
  id: string;
  name: string | null;
  /** Casy may add events to it (see CalDavCalendar). */
  writable: boolean;
  intervals: RawBusyInterval[];
}

/**
 * The UIDs in one event document. Read from the raw text before any parsing,
 * so an event Casy can't otherwise read still counts as there. Folded lines
 * (RFC 5545 3.1) are joined first.
 */
export function eventUids(doc: string): string[] {
  const unfolded = doc.replace(/\r?\n[ \t]/g, "");
  return [...unfolded.matchAll(/^UID(?:;[^:\r\n]*)?:(.*)$/gm)]
    .map((m) => m[1].trim())
    .filter(Boolean);
}

/**
 * A subscription's events, read from its feed like an ICS link (public https
 * only; the iCloud password is never sent there). Null if the feed can't be
 * fetched or read: that is the feed's problem, not the account's, so it must
 * not fail the other calendars.
 */
async function fetchSubscribedFeed(
  feedUrl: string,
  windowStart: Date,
  windowEnd: Date,
): Promise<RawBusyInterval[] | null> {
  try {
    return parseBusyIntervals(await fetchFeedText(feedUrl), windowStart, windowEnd).intervals;
  } catch (err) {
    console.error("iCloud subscription feed failed", err instanceof Error ? err.message : err);
    return null;
  }
}

/**
 * One calendar's event documents, read as one text: half the time of one at a
 * time (#322). Documents that define time zones of their own are read together
 * only with those that define them alike, as two may mean different things by
 * one name. A text that can't be read is read document by document, so one odd
 * event never sinks the others.
 */
export function readDocuments(
  documents: string[],
  windowStart: Date,
  windowEnd: Date,
): { intervals: RawBusyInterval[]; skipped: number } {
  const byZones = new Map<string, string[]>();
  for (const doc of documents) {
    const zones = blocksOf(doc, "VTIMEZONE").join("\r\n");
    byZones.set(zones, [...(byZones.get(zones) ?? []), doc]);
  }
  const intervals: RawBusyInterval[] = [];
  let skipped = 0;
  const read = (text: string) => {
    const parsed = parseBusyIntervals(text, windowStart, windowEnd);
    intervals.push(...parsed.intervals);
    skipped += parsed.skipped;
  };
  for (const [zones, docs] of byZones) {
    const events = docs.flatMap((doc) => blocksOf(doc, "VEVENT"));
    try {
      read(["BEGIN:VCALENDAR", zones, ...events, "END:VCALENDAR"].filter(Boolean).join("\r\n"));
    } catch {
      for (const doc of docs) {
        try {
          read(doc);
        } catch {
          skipped++;
        }
      }
    }
  }
  return { intervals: mergeIntervals(intervals), skipped };
}

export async function fetchAppleBusy(
  creds: CalDavCredentials,
  windowStart: Date,
  windowEnd: Date,
): Promise<{
  calendars: AppleCalendarBusy[];
  skippedEvents: number;
  uids: Set<string>;
  /** Ids of subscriptions whose feed couldn't be read this time; their intervals are empty. */
  failedFeeds: string[];
}> {
  let skippedEvents = 0;
  const uids = new Set<string>();
  const failedFeeds: string[] = [];
  const calendars = await discoverCalendars(creds);
  const fetched = await mapPool(calendars, CALENDAR_CONCURRENCY, async (cal) => {
    if (cal.feedUrl) {
      const intervals = await fetchSubscribedFeed(cal.feedUrl, windowStart, windowEnd);
      if (!intervals) failedFeeds.push(cal.id);
      return { id: cal.id, name: cal.name, writable: cal.writable, intervals: intervals ?? [] };
    }
    const documents = await fetchEventDocuments(creds, cal.url, windowStart, windowEnd);
    for (const doc of documents) for (const uid of eventUids(doc)) uids.add(uid);
    const { intervals, skipped } = readDocuments(documents, windowStart, windowEnd);
    // Counted so the user is told, not hidden.
    skippedEvents += skipped;
    return {
      id: cal.id,
      name: cal.name,
      writable: cal.writable,
      intervals,
    };
  });
  return { calendars: fetched, skippedEvents, uids, failedFeeds };
}
