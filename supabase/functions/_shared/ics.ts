/**
 * ICS (iCalendar feed) adapter: fetch a calendar link and turn it into busy
 * intervals. Serves anything that publishes a plain .ics URL: a university
 * timetable, Outlook's "publish calendar" link, Google's secret iCal address.
 *
 * Privacy: an ICS feed inherently carries titles, descriptions, locations and
 * attendees. Before the text ever reaches the parser, stripToTimingLines()
 * keeps only an allowlist of timing/status properties and drops the rest, the
 * same way the Outlook adapter only ever $selects start/end/showAs. Nothing
 * outside that allowlist is parsed, stored, or logged. Keep the allowlist
 * tight.
 *
 * Security: the feed URL is supplied by the caller and fetched from the
 * server, so fetchFeedText() refuses anything but plain public https URLs.
 * DNS-rebinding (a public name that later resolves to a private address) is
 * not defended against here.
 */
import ICAL from "npm:ical.js@2.2.1";
import { mergeIntervals, type RawBusyInterval } from "./intervals.ts";
import { addMissingTimezones, DEFAULT_ZONE, wallClockToUtc } from "./timezones.ts";

/** A problem with the feed or URL that is safe to show to the user as-is. */
export class IcsError extends Error {}

// ---------------------------------------------------------------------------
// Privacy filter
// ---------------------------------------------------------------------------

const KEEP_COMPONENTS = new Set(["VCALENDAR", "VEVENT", "VTIMEZONE", "STANDARD", "DAYLIGHT"]);
const KEEP_PROPERTIES = new Set([
  // identity / grouping of recurrence exceptions
  "UID",
  "RECURRENCE-ID",
  // timing
  "DTSTART",
  "DTEND",
  "DURATION",
  "RRULE",
  "RDATE",
  "EXDATE",
  // does this event actually block time?
  "TRANSP",
  "STATUS",
  // time zone definitions
  "TZID",
  "TZOFFSETFROM",
  "TZOFFSETTO",
  "TZNAME",
  "X-WR-TIMEZONE",
  // the feed's own name, used only as a default label
  "X-WR-CALNAME",
  "VERSION",
]);

/**
 * Reduce a feed to timing lines only. Drops every property not in the
 * allowlist, and every component (alarms, todos, ...) other than calendar,
 * event and time zone ones.
 */
export function stripToTimingLines(raw: string): string {
  const unfolded = raw.replace(/\r?\n[ \t]/g, "");
  const out: string[] = [];
  let skipDepth = 0; // >0 while inside a component we are dropping
  for (const line of unfolded.split(/\r?\n/)) {
    const m = line.match(/^([A-Za-z0-9-]+)/);
    // A line without a colon has no value, and would stop the whole feed.
    if (!m || !line.includes(":")) continue;
    const name = m[1].toUpperCase();
    if (name === "BEGIN") {
      const component = line
        .slice(line.indexOf(":") + 1)
        .trim()
        .toUpperCase();
      if (skipDepth > 0 || !KEEP_COMPONENTS.has(component)) {
        skipDepth++;
      } else {
        out.push(line);
      }
    } else if (name === "END") {
      if (skipDepth > 0) skipDepth--;
      else out.push(line);
    } else if (skipDepth === 0 && KEEP_PROPERTIES.has(name)) {
      out.push(line);
    }
  }
  return out.join("\r\n");
}

// ---------------------------------------------------------------------------
// Parsing and recurrence expansion
// ---------------------------------------------------------------------------

// Hard stops so a hostile or odd feed can't make us loop or allocate forever.
// Occurrences before the window have a limit of their own: counted together, a
// daily event begun in 2012 used up its share before it reached today.
const MAX_OCCURRENCES_PER_EVENT = 5000;
const MAX_OCCURRENCES_BEFORE = 20_000;
// And one for the whole feed, about half a second's work: a call may use two.
const MAX_OCCURRENCES_BEFORE_IN_ALL = 100_000;
const MAX_INTERVALS = 50_000;

export interface ParsedFeed {
  /** The feed's own calendar name, if it declares one. */
  calendarName: string | null;
  /** Merged busy intervals clipped to the requested window, UTC ISO strings. */
  intervals: RawBusyInterval[];
  /** Events left out because they can't be read: no start, a bad date, a zone nobody knows. */
  skipped: number;
}

/** The whole components of one kind in an ICS text, as written. */
export function blocksOf(text: string, component: "VEVENT" | "VTIMEZONE"): string[] {
  const block = `^BEGIN:${component}[ \\t]*\\r?\\n[\\s\\S]*?^END:${component}`;
  return text.match(new RegExp(block, "gim")) ?? [];
}

function canParse(event: string): boolean {
  try {
    ICAL.parse(["BEGIN:VCALENDAR", event, "END:VCALENDAR"].join("\r\n"));
    return true;
  } catch {
    return false;
  }
}

/**
 * Busy intervals in [windowStart, windowEnd) from raw ICS text. Every event
 * blocks time unless it is TRANSPARENT (shown as free) or CANCELLED. An event
 * that can't be read, or that names a time zone we can't resolve, is left out
 * and counted, rather than placed at the wrong hour or stopping the rest
 * (#319). Throws IcsError for feeds that aren't calendars, and when not one
 * event could be read: that is a feed we don't understand, not an empty one.
 */
export function parseBusyIntervals(raw: string, windowStart: Date, windowEnd: Date): ParsedFeed {
  if (!/BEGIN:VCALENDAR/i.test(raw)) {
    throw new IcsError("That link doesn't look like a calendar feed (no VCALENDAR found).");
  }

  let root: InstanceType<typeof ICAL.Component>;
  let skipped = 0;
  try {
    // Zones named but not defined are filled in, as iCloud's never are defined.
    const lines = addMissingTimezones(stripToTimingLines(raw), windowStart, windowEnd);
    try {
      root = new ICAL.Component(ICAL.parse(lines));
    } catch (err) {
      // One bad value (a repeat rule that isn't one) stops the library altogether:
      // the events it can't read are found one at a time and left out.
      const events = blocksOf(lines, "VEVENT");
      const good = events.filter(canParse);
      if (good.length === 0) throw err;
      skipped = events.length - good.length;
      const zones = blocksOf(lines, "VTIMEZONE");
      const own = lines
        .slice(0, lines.search(/^BEGIN:(VEVENT|VTIMEZONE)/im))
        .split("\r\n")
        .filter(Boolean);
      root = new ICAL.Component(
        ICAL.parse([...own, ...zones, ...good, "END:VCALENDAR"].join("\r\n")),
      );
    }
  } catch (err) {
    console.error("ICS parse failed", err);
    throw new IcsError("Couldn't read that calendar feed. Is it a valid .ics link?");
  }

  // Time zones are defined inside the feed itself (VTIMEZONE). ical.js keeps a
  // global registry, so start from a clean one for every feed.
  ICAL.TimezoneService.reset();
  const knownZones = new Set<string>();
  for (const vtz of root.getAllSubcomponents("vtimezone")) {
    const tz = new ICAL.Timezone(vtz);
    ICAL.TimezoneService.register(tz);
    knownZones.add(tz.tzid);
  }
  const feedZoneName = root.getFirstPropertyValue("x-wr-timezone") as string | null;
  const feedZone =
    feedZoneName && knownZones.has(feedZoneName) ? ICAL.TimezoneService.get(feedZoneName) : null;

  const calendarName = (root.getFirstPropertyValue("x-wr-calname") as string | null) || null;

  // Exceptions (RECURRENCE-ID) override single occurrences of a recurring
  // event with the same UID.
  const events: InstanceType<typeof ICAL.Event>[] = [];
  const exceptions: InstanceType<typeof ICAL.Event>[] = [];
  let unread: unknown;
  /** Do something with one event; one that can't be read is counted, and the rest go on. */
  const each = (read: () => void) => {
    try {
      read();
    } catch (err) {
      if (err instanceof IcsError) throw err;
      skipped++;
      unread = err;
    }
  };
  const vevents = root.getAllSubcomponents("vevent");
  const total = vevents.length + skipped;
  for (const vevent of vevents) {
    each(() => {
      const start = vevent.getFirstProperty("dtstart");
      if (!start?.getFirstValue()) throw new Error("no start");
      // TZID is single-valued; the library types it as string | string[].
      const tzid = start.getParameter("tzid") as string | undefined;
      if (tzid && !knownZones.has(tzid)) throw new Error(`unknown time zone "${tzid}"`);
      // `exceptions: []`: left to itself, the library ties every moved meeting in
      // the feed to every series, and other meetings at that time are lost.
      const ev = new ICAL.Event(vevent, { exceptions: [] });
      (vevent.hasProperty("recurrence-id") ? exceptions : events).push(ev);
    });
  }
  const byUid = new Map(events.map((e) => [e.uid, e]));
  const standalone = [...events];
  for (const ex of exceptions) {
    const master = byUid.get(ex.uid);
    each(() => {
      if (master && master.isRecurring()) master.relateException(ex);
      else standalone.push(ex); // orphan exception: treat as a normal event
    });
  }

  const toDate = (t: InstanceType<typeof ICAL.Time>): Date => {
    const floating = t.isDate || t.zone === ICAL.Timezone.localTimezone;
    if (!floating) return t.toJSDate();
    // An all-day date means midnight, and a floating time (no zone, no Z) the
    // clock time, in the feed's own zone. A feed that declares none (iCloud's
    // never do) is read in Danish time, not UTC, which put all-day events
    // an hour or two late.
    const hour = t.isDate ? 0 : t.hour;
    const minute = t.isDate ? 0 : t.minute;
    const second = t.isDate ? 0 : t.second;
    if (feedZone) {
      return new ICAL.Time(
        { year: t.year, month: t.month, day: t.day, hour, minute, second, isDate: false },
        feedZone,
      ).toJSDate();
    }
    return wallClockToUtc(DEFAULT_ZONE, t.year, t.month, t.day, hour, minute, second);
  };

  // All-day events block even when shown as free: Apple Calendar makes every
  // all-day event "free" unless changed, so a vacation would otherwise not
  // count. A calendar of reminders (birthdays, holidays) is set to skip instead.
  const blocks = (ev: InstanceType<typeof ICAL.Event>, allDay: boolean): boolean => {
    const status = String(ev.component.getFirstPropertyValue("status") ?? "").toUpperCase();
    const transp = String(ev.component.getFirstPropertyValue("transp") ?? "").toUpperCase();
    return status !== "CANCELLED" && (allDay || transp !== "TRANSPARENT");
  };

  const collected: RawBusyInterval[] = [];
  const add = (start: Date, end: Date) => {
    const s = new Date(Math.max(start.getTime(), windowStart.getTime()));
    const e = new Date(Math.min(end.getTime(), windowEnd.getTime()));
    if (e > s) collected.push({ start: s.toISOString(), end: e.toISOString() });
  };

  let beforeInAll = 0;
  for (const ev of standalone) {
    each(() => {
      if (!ev.isRecurring()) {
        if (blocks(ev, ev.startDate.isDate)) add(toDate(ev.startDate), toDate(ev.endDate));
        return;
      }
      const it = ev.iterator();
      let before = 0;
      let within = 0;
      for (let next = it.next(); next; next = it.next()) {
        // By when each was meant to be, which comes in ascending order: one
        // moved past the window must not end the series.
        const planned = toDate(next);
        if (planned >= windowEnd) break;
        if (planned >= windowStart) {
          if (++within > MAX_OCCURRENCES_PER_EVENT) break;
        } else {
          if (++before > MAX_OCCURRENCES_BEFORE) throw new Error("begun too long ago");
          if (++beforeInAll > MAX_OCCURRENCES_BEFORE_IN_ALL) {
            throw new IcsError("That feed has too many events to import.");
          }
        }
        const d = ev.getOccurrenceDetails(next);
        if (blocks(d.item, d.startDate.isDate)) add(toDate(d.startDate), toDate(d.endDate));
      }
    });
    if (collected.length > MAX_INTERVALS) {
      throw new IcsError("That feed has too many events to import.");
    }
  }

  if (skipped > 0) {
    // What the library says can quote the feed; how many is enough for the logs.
    console.error(`ICS: ${skipped} of ${total} events couldn't be read`);
    if (skipped >= total) {
      const zone = /unknown time zone "(.*)"/.exec(String(unread))?.[1];
      throw new IcsError(
        zone
          ? `This feed uses the time zone "${zone}" without defining it, so event times can't be placed reliably.`
          : "Couldn't read that calendar feed. Is it a valid .ics link?",
      );
    }
  }
  return { calendarName, intervals: mergeIntervals(collected), skipped };
}

// ---------------------------------------------------------------------------
// Safe fetching
// ---------------------------------------------------------------------------

const MAX_FEED_BYTES = 5 * 1024 * 1024;
const FETCH_TIMEOUT_MS = 10_000;
const MAX_REDIRECTS = 3;

function isPrivateIPv4(host: string): boolean {
  const p = host.split(".").map(Number);
  const [a, b] = p;
  return (
    a === 0 ||
    a === 10 ||
    a === 127 ||
    a >= 224 || // multicast + reserved
    (a === 100 && b >= 64 && b <= 127) || // carrier-grade NAT
    (a === 169 && b === 254) || // link-local (cloud metadata lives here)
    (a === 172 && b >= 16 && b <= 31) ||
    (a === 192 && b === 168) ||
    (a === 192 && b === 0 && p[2] === 0) ||
    (a === 198 && (b === 18 || b === 19))
  );
}

/**
 * Accept only plain, public https URLs. webcal:// (what calendar apps show)
 * is treated as https://. Returns the normalised URL or throws IcsError.
 */
export function assertSafeFeedUrl(raw: string): URL {
  let url: URL;
  try {
    url = new URL(raw.trim().replace(/^webcal:\/\//i, "https://"));
  } catch {
    throw new IcsError("That doesn't look like a valid link.");
  }
  if (url.protocol !== "https:")
    throw new IcsError("Only https:// (or webcal://) links are supported.");
  if (url.username || url.password)
    throw new IcsError("Links with a username or password in them aren't supported.");
  if (url.port && url.port !== "443")
    throw new IcsError("Links on non-standard ports aren't supported.");

  const host = url.hostname.toLowerCase().replace(/\.$/, "");
  const looksInternal =
    host.includes(":") || // IPv6 literal
    !host.includes(".") ||
    /\.(local|localhost|internal|localdomain|lan|home\.arpa)$/.test(host) ||
    (/^\d{1,3}(\.\d{1,3}){3}$/.test(host) && isPrivateIPv4(host));
  if (looksInternal) throw new IcsError("That link points at a private or internal address.");
  return url;
}

/** Fetch a feed's text with a size cap, a timeout, and re-validated redirects. */
export async function fetchFeedText(rawUrl: string): Promise<string> {
  let url = assertSafeFeedUrl(rawUrl);
  for (let hop = 0; ; hop++) {
    let res: Response;
    try {
      res = await fetch(url, {
        redirect: "manual",
        signal: AbortSignal.timeout(FETCH_TIMEOUT_MS),
        headers: { Accept: "text/calendar, text/plain, */*", "User-Agent": "Casy/1.0" },
      });
    } catch (err) {
      console.error("ICS fetch failed", url.hostname, err);
      throw new IcsError("Couldn't reach that link (network error or timeout).");
    }

    if (res.status >= 300 && res.status < 400 && res.headers.get("location")) {
      if (hop >= MAX_REDIRECTS) throw new IcsError("That link redirects too many times.");
      await res.body?.cancel();
      url = assertSafeFeedUrl(new URL(res.headers.get("location")!, url).toString());
      continue;
    }
    if (!res.ok) {
      await res.body?.cancel();
      throw new IcsError(`That link responded with HTTP ${res.status}.`);
    }

    const declared = Number(res.headers.get("content-length"));
    if (declared > MAX_FEED_BYTES) throw new IcsError("That feed is larger than 5 MB.");

    const reader = res.body!.getReader();
    const chunks: Uint8Array[] = [];
    let total = 0;
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.length;
      if (total > MAX_FEED_BYTES) {
        await reader.cancel();
        throw new IcsError("That feed is larger than 5 MB.");
      }
      chunks.push(value);
    }
    const all = new Uint8Array(total);
    let offset = 0;
    for (const c of chunks) {
      all.set(c, offset);
      offset += c.length;
    }
    return new TextDecoder("utf-8").decode(all);
  }
}
