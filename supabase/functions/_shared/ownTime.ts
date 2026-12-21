/**
 * Your own time (#294, docs/rules-plan.md step 3): tests a rule can ask about
 * what is already in your calendar. "Not on days I work", "an hour's air after
 * work", "at most two plans a week", "one free weekend a month", "not the day
 * I come home".
 *
 * Worked out on the server from what it already has for a group search: your
 * busy times and which calendars are for work or school, your away entries,
 * and the plans agreed in the app (groups/busy.ts gathers them, `OwnTime`).
 * Nothing new is stored or sent, and the group sees only the times, as for
 * every rule. Without your time (a screen saying the rule in words, the AI's
 * comparison of readings) a test is "don't know yet" and takes nothing.
 *
 * A day runs from 05:00 to 05:00, as everywhere in the rules: a plan that ends
 * at 01:00 on Saturday is Friday's.
 */
import type { Day } from "./personalRules.ts";
import { addDays, at, clock, localAt } from "./personalRules.ts";

/** A stretch of time, in epoch ms. */
export interface Span {
  start: number;
  end: number;
}

/** What a person's own time is made of, as a search has it. */
export interface OwnTime {
  /** Their calendars and their own entries; `work` for a work or school calendar or entry. */
  busy: (Span & { work?: "work" | "school" })[];
  /** Plans agreed in the app that they are going to, and with which group. */
  plans: (Span & { groupId: string | null })[];
  /** Their away entries: a trip, a holiday. */
  away: Span[];
  /** People they know: friends, and anyone they have been to a plan with. */
  known: ReadonlySet<string>;
}

/** What a test about your own time is about: anything, your work or school, or plans in the app. */
export const THINGS = ["anything", "work", "plan"] as const;
export type Thing = (typeof THINGS)[number];

export const PERIODS = ["day", "week", "weekend", "month", "days"] as const;
export type Period = (typeof PERIODS)[number];

export const AWAY_WHEN = ["during", "leave", "home", "before", "after"] as const;

export type OwnTest =
  /** A day with work (or school) in it. Not one is a day off. */
  | { fact: "workDay"; kinds: ("work" | "school")[] }
  /** A day with nothing at all in it. */
  | { fact: "emptyDay" }
  /** Within so many minutes before something starts, or after it ends. */
  | { fact: "near"; what: Thing; before: number; after: number }
  /** A day whose next day has something starting before this time ("an early start"). */
  | { fact: "earlyNext"; what: Thing; before: string }
  /** A day whose evening before had something ending after this time ("a late night"). */
  | { fact: "lateBefore"; what: Thing; after: string }
  /**
   * There are already at least `atLeast` plans (or hours of them) in the same
   * day, week, weekend or month, or within `within` days either side. `busy`
   * counts everything in the calendar, `plans` only plans in the app;
   * `sameGroup` only those with the group being planned for.
   */
  | {
      fact: "already";
      what: "plans" | "busy";
      per: Period;
      within: number;
      atLeast: number;
      hours: boolean;
      sameGroup: boolean;
    }
  /** It would make `days` days in a row with a plan. */
  | { fact: "row"; days: number }
  /** It would leave fewer than `keep` free weekends that month, or free evenings that week. */
  | { fact: "keepFree"; per: "weekend" | "evening"; keep: number }
  /** Away, or the day you leave, come home, or the day before or after. */
  | { fact: "away"; when: (typeof AWAY_WHEN)[number] }
  /** Someone you know is coming (P10): only ever "only if", never against anyone. */
  | { fact: "knownComing" };

export const OWN_FACTS = [
  "workDay",
  "emptyDay",
  "near",
  "earlyNext",
  "lateBefore",
  "already",
  "row",
  "keepFree",
  "away",
] as const;

/** Blocks this long or longer (a whole day away) get no air around them: there is no "around". */
const NO_AIR_FROM_MS = 20 * 60 * 60_000;
/** Work starting before this isn't an early start: it is the end of a night shift. */
const EARLY_FROM_MINUTE = 3 * 60;

/** The 05:00 day a moment belongs to. */
function dayOf(ms: number, zone: string): Day {
  return localAt(ms - 5 * 60 * 60_000, zone).day;
}

/**
 * Whether a span is whole days: an all-day entry runs from midnight, and is
 * about its own dates, not the night before the first of them.
 */
export function wholeDays(span: Span, zone: string): boolean {
  if (span.end - span.start < NO_AIR_FROM_MS) return false;
  const { hour, minute } = localAt(span.start, zone);
  return hour === 0 && minute === 0;
}

/** The day a span begins on. */
export function firstDay(span: Span, zone: string): Day {
  return wholeDays(span, zone) ? localAt(span.start, zone).day : dayOf(span.start, zone);
}

/** Every 05:00 day a span touches. */
export function daysOf(span: Span, zone: string): string[] {
  const out: string[] = [];
  const last = dayOf(span.end - 1, zone).iso;
  for (let day = firstDay(span, zone); day.iso <= last; day = addDays(day, 1)) {
    out.push(day.iso);
  }
  return out;
}

/** What `what` means in this person's time. */
function things(own: OwnTime, what: Thing): Span[] {
  if (what === "plan") return own.plans;
  if (what === "work") return own.busy.filter((b) => b.work);
  return [...own.busy, ...own.plans, ...own.away];
}

/** A day as the rules have it: its date, and its stretch from 05:00 to 05:00. */
export interface RuleDay extends Day {
  start: number;
  end: number;
}

/**
 * The days of `days` a test about your own time is true on, or for `near`
 * the stretches themselves.
 */
export function ownMoments(
  test: OwnTest,
  own: OwnTime,
  days: readonly RuleDay[],
  zone: string,
  groupId: string | null,
): [number, number][] {
  const where = (is: (day: RuleDay) => boolean): [number, number][] =>
    days.filter(is).map((d) => [d.start, d.end]);
  const onDays = (list: readonly Span[]) => new Set(list.flatMap((s) => daysOf(s, zone)));
  switch (test.fact) {
    case "workDay": {
      const work = onDays(own.busy.filter((b) => b.work && test.kinds.includes(b.work)));
      return where((d) => work.has(d.iso));
    }
    case "emptyDay": {
      const taken = onDays([...own.busy, ...own.plans, ...own.away]);
      return where((d) => !taken.has(d.iso));
    }
    case "near": {
      const out: [number, number][] = [];
      for (const s of things(own, test.what)) {
        if (s.end - s.start >= NO_AIR_FROM_MS) continue;
        if (test.before > 0) out.push([s.start - test.before * 60_000, s.start]);
        if (test.after > 0) out.push([s.end, s.end + test.after * 60_000]);
      }
      return out;
    }
    case "earlyNext": {
      const [h, m] = clock(test.before);
      const early = new Set<string>();
      for (const s of things(own, test.what)) {
        const local = localAt(s.start, zone);
        const minute = local.hour * 60 + local.minute;
        if (minute >= EARLY_FROM_MINUTE && minute < h * 60 + m) {
          early.add(addDays(local.day, -1).iso);
        }
      }
      return where((d) => early.has(d.iso));
    }
    case "lateBefore": {
      // A whole day isn't something that ended late.
      const list = things(own, test.what).filter((s) => !wholeDays(s, zone));
      const [h, m] = clock(test.after);
      return where((d) => {
        // The day before, from its 05:00; a time before 05:00 is in its night, on this date.
        const before = addDays(d, -1);
        const from = at(zone, before, 5);
        const cut = at(zone, h < 5 ? d : before, h, m);
        return list.some((s) => s.start >= from && s.start < d.start && s.end > cut);
      });
    }
    case "already": {
      const list = (test.what === "plans" ? own.plans : own.busy).filter(
        (s) =>
          !test.sameGroup ||
          (groupId !== null &&
            "groupId" in s &&
            (s as { groupId: string | null }).groupId === groupId),
      );
      const amount = new Map<string, number>();
      for (const s of list) {
        const key = firstDay(s, zone);
        amount.set(
          key.iso,
          (amount.get(key.iso) ?? 0) + (test.hours ? (s.end - s.start) / 3_600_000 : 1),
        );
      }
      const sum = (isos: string[]) => isos.reduce((n, iso) => n + (amount.get(iso) ?? 0), 0);
      return where((d) => {
        const period = periodOf(d, test.per, test.within);
        return period !== null && sum(period) >= test.atLeast;
      });
    }
    case "row": {
      const busyDays = onDays(own.plans);
      return where((d) => {
        for (let first = 1 - test.days; first <= 0; first++) {
          let all = true;
          for (let i = first; i < first + test.days && all; i++) {
            if (i !== 0 && !busyDays.has(addDays(d, i).iso)) all = false;
          }
          if (all) return true;
        }
        return false;
      });
    }
    case "keepFree": {
      const taken = onDays([...own.busy, ...own.plans, ...own.away]);
      if (test.per === "evening") {
        // Free evenings left in the week if this one is taken too.
        return where((d) => {
          if (taken.has(d.iso)) return false;
          const free = periodOf(d, "week", 0)!.filter((iso) => !taken.has(iso)).length;
          return free - 1 < test.keep;
        });
      }
      return where((d) => {
        if (d.weekday < 6) return false;
        const saturday = addDays(d, 6 - d.weekday);
        const free = (sat: Day) => !taken.has(sat.iso) && !taken.has(addDays(sat, 1).iso);
        if (!free(saturday)) return false;
        const left = saturdaysIn(saturday).filter((sat) => free(sat)).length;
        return left - 1 < test.keep;
      });
    }
    case "away": {
      const marked = new Set<string>();
      for (const a of own.away) {
        const all = daysOf(a, zone);
        if (all.length === 0) continue;
        const [first, last] = [all[0], all[all.length - 1]];
        const shift = (iso: string, n: number) => {
          const [y, m, d] = iso.split("-").map(Number);
          // addDays reads only the date.
          return addDays({ y, m, d, iso, weekday: 1 }, n).iso;
        };
        const pick = {
          during: all,
          leave: [first],
          home: [last],
          before: [shift(first, -1)],
          after: [shift(last, 1)],
        }[test.when];
        pick.forEach((iso) => marked.add(iso));
      }
      return where((d) => marked.has(d.iso));
    }
    case "knownComing":
      return [];
  }
}

/** The days of the period a day is in, or null when it is in none (a weekday has no weekend). */
function periodOf(day: Day, per: Period, within: number): string[] | null {
  const span = (from: Day, n: number) => Array.from({ length: n }, (_, i) => addDays(from, i).iso);
  switch (per) {
    case "day":
      return [day.iso];
    case "week":
      return span(addDays(day, 1 - day.weekday), 7);
    case "weekend":
      return day.weekday < 6 ? null : span(addDays(day, 6 - day.weekday), 2);
    case "month":
      return span(addDays(day, 1 - day.d), new Date(Date.UTC(day.y, day.m, 0)).getUTCDate());
    case "days":
      return span(addDays(day, -within), 2 * within + 1);
  }
}

/** Every Saturday in the month a Saturday is in. */
function saturdaysIn(saturday: Day): Day[] {
  const out: Day[] = [];
  for (
    let s = addDays(saturday, -7 * Math.floor((saturday.d - 1) / 7));
    s.m === saturday.m;
    s = addDays(s, 7)
  ) {
    out.push(s);
  }
  return out;
}
