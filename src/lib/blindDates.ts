/**
 * Blind date (#311): how its day and its counts are said, and what the home
 * page makes of the ones you have. The server
 * says the day the same way in its notifications (`blindDay` in
 * supabase/functions/_shared/pushText.ts), and the app in CasyCore's Blind.swift.
 */
import type { BlindDate } from "@/api/blindDates";
import type { SuggestedEvent } from "@/api/events";
import { LOCALE, type Lang } from "@/i18n/locale";
import { formatTime } from "@/lib/format";
import { APP_TIME_ZONE, localDate, startOfDay } from "@/lib/zone";

/** Near enough for its weekday to say which: six and a half days. */
const NEAR = 6.5 * 86_400_000;

/** "fredag" within a week, else "fredag den 15." ("Friday", "Friday 15 January"). */
export function blindDay(at: number, now: number, lang: Lang): string {
  const part = (options: Intl.DateTimeFormatOptions) =>
    new Intl.DateTimeFormat(LOCALE[lang], { ...options, timeZone: APP_TIME_ZONE }).format(at);
  const weekday = part({ weekday: "long" });
  if (at - now < NEAR) return weekday;
  const { day } = localDate(at, APP_TIME_ZONE);
  return lang === "da"
    ? `${weekday} den ${day}.`
    : `${weekday} ${part({ day: "numeric", month: "long" })}`;
}

/** The day a blind date is on, said from now. */
export const blindDayFrom = (start: string, lang: Lang): string =>
  blindDay(Date.parse(start), Date.now(), lang);

const COUNTS: Record<Lang, string[]> = {
  da: "nul en to tre fire fem seks syv otte ni ti elleve tolv".split(" "),
  en: "none one two three four five six seven eight nine ten eleven twelve".split(" "),
};

/** A count in words up to twelve, then in figures: "Alle fem kan", "Tre er på". */
export const countWord = (n: number, lang: Lang): string => COUNTS[lang][n] ?? String(n);

/** The fewest in a group for a blind date: with two, a yes tells who said it. */
export const MIN_BLIND_GROUP = 3;

/** Before a blind date's id in Mine aftaler's address (`?events=`): one that is on without you. */
export const BLIND_JOIN = "blind:";

/** How a day of a blind date is marked on the month: a ring round its number. */
export interface BlindMark {
  /** One line for each of those asked. */
  lines: number;
  /** It is on: the ring is whole. */
  closed: boolean;
  /** You haven't answered: the ring turns and knocks. */
  knocks: boolean;
}

/** What the home page and Mine aftaler make of your blind dates. */
export interface BlindHome {
  /** The soonest you haven't answered: the home page's pill. */
  unanswered: BlindDate | null;
  /** On without you: "Er du med?", in Mine aftaler under Svar nu. */
  joinable: BlindDate[];
  /** The rings on the month, by local midnight. */
  marks: ReadonlyMap<number, BlindMark>;
  /** What a press on a day opens: the question, else what is on without you. */
  onDay: ReadonlyMap<number, BlindDate>;
}

const dayOf = (iso: string) => startOfDay(Date.parse(iso), APP_TIME_ZONE);

/** The hour it is from: 17. */
export const blindHour = (blind: BlindDate): number => Number(formatTime(blind.start).slice(0, 2));

export function blindHome(list: BlindDate[], events: SuggestedEvent[], now: number): BlindHome {
  const coming = list
    .filter((b) => Date.parse(b.start) > now)
    .sort((a, b) => a.start.localeCompare(b.start));
  const asking = coming.filter((b) => b.state === "asking");
  const joinable = coming.filter((b) => b.state === "on");
  const on: BlindMark = { lines: 1, closed: true, knocks: false };
  const marks = new Map<number, BlindMark>();
  // One you are on is an event of yours.
  for (const e of events) {
    if (!e.blind || e.status !== "scheduled" || !e.currentDate) continue;
    if (Date.parse(e.currentDate.start) > now) marks.set(dayOf(e.currentDate.start), on);
  }
  const onDay = new Map<number, BlindDate>();
  for (const b of joinable) {
    marks.set(dayOf(b.start), on);
    onDay.set(dayOf(b.start), b);
  }
  // A question goes over what is on, an unanswered one over an answered: it is what the day opens.
  for (const b of [...asking.filter((a) => a.answered), ...asking.filter((a) => !a.answered)]) {
    marks.set(dayOf(b.start), {
      lines: b.people?.length ?? 2,
      closed: false,
      knocks: !b.answered,
    });
    onDay.set(dayOf(b.start), b);
  }
  return { unanswered: asking.find((b) => !b.answered) ?? null, joinable, marks, onDay };
}

/**
 * The ring's lines as one path in a box of `size`: `lines` of them with the
 * same room between, a gap at the top, or a whole circle once `closed`. Drawn
 * as the app draws it (BlindRing.swift).
 */
export function blindRingPath({ lines, closed }: BlindMark, size: number, width: number): string {
  const radius = size / 2 - 1.4;
  const middle = size / 2;
  const at = (degrees: number) => {
    const a = (degrees * Math.PI) / 180;
    return `${(middle + radius * Math.cos(a)).toFixed(2)} ${(middle + radius * Math.sin(a)).toFixed(2)}`;
  };
  const arc = (from: number, to: number) =>
    `M${at(from)}A${radius} ${radius} 0 ${to - from > 180 ? 1 : 0} 1 ${at(to)}`;
  if (closed) return `${arc(0, 180)}${arc(180, 360)}`;
  const count = blindLines(lines);
  const step = 360 / count;
  // What is seen between two lines, and the round ends they each reach into it.
  const gap = Math.min(17, step * 0.27) + ((width / radius) * 180) / Math.PI;
  return Array.from({ length: count }, (_, i) =>
    arc(-90 + step * i + gap / 2, -90 + step * (i + 1) - gap / 2),
  ).join("");
}

/** The lines drawn: past twelve they are only dots. */
export const blindLines = (lines: number): number => Math.max(2, Math.min(lines, 12));
