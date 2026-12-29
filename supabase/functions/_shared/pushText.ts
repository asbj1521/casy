/**
 * What each notification says (#139), in Danish and English, and where a tap
 * on it leads in the app. No emojis and no dashes, as everywhere on the site.
 * Names are the ones people wrote (the event, the group, who did it), shown
 * as written; without one the sentence says "someone".
 */
import type { PushAnswer, PushMessage } from "./apns.ts";
import { NO_NAME } from "./i18n.ts";

export type PushKind =
  | "vote_invited"
  | "vote_decided"
  | "event_changed"
  | "group_invitation"
  | "deadline_near"
  | "calendar_outdated"
  | "blind_date";

export type PushTopic =
  | "invited"
  | "decided"
  | "no_date"
  | "choose"
  | "reopened"
  | "moved"
  | "cancelled"
  | "group_invitation"
  | "deadline"
  | "new_dates"
  | "reminder"
  | "week_clash"
  | "week_cancelled"
  | "rule_check"
  | "rule_ask"
  | "rule_tell"
  | "rule_turned"
  | "rule_weather"
  | "rule_nudge"
  | "share_ask"
  | "share_yes"
  | "group_added"
  | "calendar_open"
  | "calendar_reconnect"
  | "blind_ask"
  | "blind_on"
  | "ask_in"
  | "clash";

type Lang = "da" | "en";

/** A row of the push queue, and the facts it needs that the row doesn't hold. */
export interface PushFacts {
  topic: PushTopic;
  proposalId: string | null;
  actorName: string | null;
  /** The event's name, as written. */
  eventTitle: string | null;
  groupName: string | null;
  /** The group an invitation is to, for opening it (#224). */
  groupId?: string | null;
  /** The friend who said yes (#306), for opening yours together, or who is asking (#334). */
  friendId?: string | null;
  /** The date a vote chose (a decided or moved event), as a time. */
  chosenAt: number | null;
  /** When that date ends, for what lasts days (#339). */
  chosenEnd?: number | null;
  /** What kind of event it is: a holiday is whole days, and never has a time. */
  kind?: "single" | "trip" | "vacation" | null;
  /** The group's own time zone (#94), said beside Danish time where the clocks differ. */
  zone?: string | null;
  /**
   * A weekly event's week (#94) that someone can't make, or that is off; the day a rule
   * found (#299); when a calendar was last up to date (#309); a blind date's day (#311).
   */
  weekAt?: number | null;
  /** The blind date (#311) it is about, for opening it; its day is in `weekAt`. */
  blindId?: string | null;
  /** How many of the suggested dates their own yes is ready for (#299), and of how many. */
  yes?: { ready: number; of: number };
  /** The event came from a blind date (#311). */
  blind?: boolean;
  /** The one date of a vote they haven't answered (#344), as start and end: the text says it. */
  only?: { start: number; end: number };
  /** The buttons it gets (#344), and whose it is. */
  answer?: Pick<PushAnswer, "kind" | "who" | "dates">;
}

const TIME_ZONE = "Europe/Copenhagen";

/** "lør. 14. nov." or "Sat 14 Nov", Danish time. */
const shortDay = (at: number, lang: Lang) =>
  new Intl.DateTimeFormat(lang === "da" ? "da-DK" : "en-GB", {
    weekday: "short",
    day: "numeric",
    month: "short",
    timeZone: TIME_ZONE,
  })
    .format(at)
    .replace(",", "");

/** The clock reads 19:00 in both languages, whatever the locale says. */
const clock = (at: number, timeZone = TIME_ZONE) =>
  new Intl.DateTimeFormat("en-GB", {
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
    timeZone,
  }).format(at);

/**
 * "lør. 14. nov. kl. 19:00" or "Sat 14 Nov at 19:00", always Danish time, as in the app. A
 * group at home elsewhere (#94) gets its own clock too: "kl. 20:00 (19:00 i London)".
 */
export function dateText(at: number, lang: Lang, zone?: string | null): string {
  const time = clock(at);
  const day = shortDay(at, lang);
  const text = lang === "da" ? `${day} kl. ${time}` : `${day} at ${time}`;
  let there: string;
  try {
    there = zone ? clock(at, zone) : time;
  } catch {
    // A zone this server doesn't know: Danish time says enough.
    return text;
  }
  if (!zone || there === time) return text;
  const city = zone.split("/").pop()!.replaceAll("_", " ");
  return `${text} (${there} ${lang === "da" ? "i" : "in"} ${city})`;
}

/**
 * A date, as its kind is said: a meeting's day and time, a trip from when to
 * which day, and whole days (a holiday, or a trip from midnight to midnight) without a time
 * (#339): "man. 5. okt. til søn. 11. okt.".
 */
function spanText(
  at: number | null,
  end: number | null | undefined,
  { kind, zone }: PushFacts,
  lang: Lang,
): string {
  if (at === null) return "";
  if (end == null || (kind !== "vacation" && kind !== "trip")) return dateText(at, lang, zone);
  const wholeDays = kind === "vacation" || (clock(at) === "00:00" && clock(end) === "00:00");
  const first = shortDay(at, lang);
  // The end of whole days is the midnight after them.
  const last = shortDay(end - 1, lang);
  const from = wholeDays ? first : dateText(at, lang, zone);
  return first === last ? from : `${from} ${lang === "da" ? "til" : "to"} ${last}`;
}

/** "Lørdag den 14. november" or "Saturday 14 November". */
function dayText(at: number, lang: Lang): string {
  const parts = new Intl.DateTimeFormat(lang === "da" ? "da-DK" : "en-GB", {
    weekday: "long",
    day: "numeric",
    month: "long",
    timeZone: TIME_ZONE,
  }).formatToParts(at);
  const of = (type: string) => parts.find((p) => p.type === type)?.value ?? "";
  const weekday = `${of("weekday").charAt(0).toUpperCase()}${of("weekday").slice(1)}`;
  return lang === "da"
    ? `${weekday} den ${of("day")}. ${of("month")}`
    : `${weekday} ${of("day")} ${of("month")}`;
}

/** "17. november" or "17 November". */
const dateOnly = (at: number, lang: Lang) =>
  new Intl.DateTimeFormat(lang === "da" ? "da-DK" : "en-GB", {
    day: "numeric",
    month: "long",
    timeZone: TIME_ZONE,
  }).format(at);

/** The day as an address holds it: "2026-11-14", Danish time. */
const isoDay = (at: number) =>
  new Intl.DateTimeFormat("sv-SE", { dateStyle: "short", timeZone: TIME_ZONE }).format(at);

const NAMES = {
  da: { someone: "Én", event: "Aftale" },
  en: { someone: "Someone", event: "Event" },
};

/** Their yes, ready to send (#299): never why, on the lock screen. Null when none is. */
function readyText(yes: PushFacts["yes"], lang: Lang): string | null {
  if (!yes || yes.ready === 0) return null;
  const da = lang === "da";
  if (yes.ready >= yes.of)
    return da ? "Dit ja er klar til at sende." : "Your yes is ready to send.";
  return da
    ? `Dit ja til ${yes.ready} af ${yes.of} er klar til at sende.`
    : `Your yes to ${yes.ready} of ${yes.of} is ready to send.`;
}

/** "fredag" within a week, else "fredag den 15.": a day near enough to be known by its name. */
function blindDay(at: number, lang: Lang, now: number): string {
  const part = (options: Intl.DateTimeFormatOptions) =>
    new Intl.DateTimeFormat(lang === "da" ? "da-DK" : "en-GB", { ...options, timeZone: TIME_ZONE })
      .format(at)
      .replace(/\.$/, "");
  const weekday = part({ weekday: "long" });
  if (at - now < 6.5 * 86_400_000) return weekday;
  const day = part({ day: "numeric" });
  return lang === "da"
    ? `${weekday} den ${day}.`
    : `${weekday} ${part({ day: "numeric", month: "long" })}`;
}

/** Ended with one full stop: a Danish month may bring its own ("5. okt."). */
const stop = (text: string) => (text.endsWith(".") ? text : `${text}.`);

/** The notification for these facts, in this language, with what its buttons answer (#344). */
export function composePush(facts: PushFacts, lang: Lang, now = Date.now()): PushMessage {
  const message = write(facts, lang, now);
  if (!facts.answer) return message;
  const about = facts.blindId ? { blind: facts.blindId } : { event: facts.proposalId ?? undefined };
  return { ...message, answer: { ...facts.answer, ...about } };
}

function write(facts: PushFacts, lang: Lang, now: number): PushMessage {
  const actor = facts.actorName?.trim();
  const who = actor && actor !== NO_NAME ? actor : NAMES[lang].someone;
  const event = facts.eventTitle?.trim() || NAMES[lang].event;
  const group = facts.groupName?.trim() || (lang === "da" ? "en gruppe" : "a group");
  const when = spanText(facts.chosenAt, facts.chosenEnd, facts, lang);
  // The date a vote has left to answer, when it is only one (#344).
  const only = facts.only && spanText(facts.only.start, facts.only.end, facts, lang);
  const dates = facts.proposalId ? `/events/${facts.proposalId}/dates` : "/events";
  const details = facts.proposalId ? `/events/${facts.proposalId}` : "/events";
  const thread = facts.proposalId ? `event-${facts.proposalId}` : undefined;
  const da = lang === "da";

  switch (facts.topic) {
    case "invited":
      return {
        title: event,
        body: only
          ? da
            ? `${who} foreslår ${stop(only)} ${readyText(facts.yes, lang) ?? "Kan du?"}`
            : `${who} suggests ${stop(only)} ${readyText(facts.yes, lang) ?? "Can you make it?"}`
          : da
            ? `${who} foreslog datoer. ${readyText(facts.yes, lang) ?? "Svar nu."}`
            : `${who} suggested dates. ${readyText(facts.yes, lang) ?? "Tap to answer."}`,
        url: dates,
        thread,
      };
    case "decided":
      return {
        title: event,
        body: da ? `Datoen er fundet: ${when}` : `The date is set: ${when}`,
        url: details,
        thread,
      };
    case "no_date":
      return {
        title: event,
        body: da ? "Ingen af datoerne kan bruges længere." : "None of the dates work any more.",
        url: details,
        thread,
      };
    case "choose":
      return {
        title: event,
        body: da
          ? "Alle datoer har et nej. Vælg selv en dato."
          : "Every date has a no. Choose a date yourself.",
        url: details,
        thread,
      };
    case "reopened":
      return {
        title: event,
        body: da
          ? "En dato er faldet fra, så afstemningen er åben igen."
          : "A date fell through, so the vote is open again.",
        url: dates,
        thread,
      };
    case "moved":
      return {
        title: event,
        body: da ? `Datoen er flyttet: ${when}` : `The date has moved: ${when}`,
        url: details,
        thread,
      };
    // Asked to an event whose date is set (#342). A repeating one's own date may be long gone.
    case "ask_in": {
      const at = facts.chosenAt !== null && facts.chosenAt > now ? `: ${when}` : ".";
      return {
        title: event,
        body: da ? `${who} spørger, om du er med${at}` : `${who} asks if you're in${at}`,
        url: details,
        thread,
      };
    }
    // Something new in their own calendar at the same time (#343): only to them, and never
    // what, as we only know that they are busy.
    case "clash":
      return {
        title: event,
        body: da
          ? "Du har fået noget andet på samme tid. Kan du stadig?"
          : "Something else has come up at the same time. Can you still make it?",
        url: details,
        thread,
      };
    case "cancelled":
      return {
        title: event,
        // A blind date (#311) goes by itself when fewer than two are left: nobody cancelled it.
        body: facts.blind
          ? da
            ? "Aftalen er aflyst. Der er ikke nok, der kan."
            : "The event is off. Too few can come."
          : da
            ? `${who} aflyste aftalen.`
            : `${who} cancelled the event.`,
        url: details,
        thread,
      };
    // Someone searched the vote again (#240): its dates are new, so answer again.
    case "new_dates":
      return {
        title: event,
        body: only
          ? da
            ? `${who} foreslår nu ${stop(only)} ${readyText(facts.yes, lang) ?? "Kan du?"}`
            : `${who} now suggests ${stop(only)} ${readyText(facts.yes, lang) ?? "Can you make it?"}`
          : da
            ? `${who} har fundet nye datoer. ${readyText(facts.yes, lang) ?? "Stem igen."}`
            : `${who} found new dates. ${readyText(facts.yes, lang) ?? "Vote again."}`,
        url: dates,
        thread,
      };
    // A weekly event (#94): one week someone can't make (`who` is their names),
    // or one called off because too few can.
    case "week_clash": {
      const week = facts.weekAt == null ? "" : dateText(facts.weekAt, lang, facts.zone);
      return {
        title: event,
        body: da ? `${who} kan ikke ${week}.` : `${who} can't make it ${week}.`,
        url: details,
        thread,
      };
    }
    case "week_cancelled": {
      const week = facts.weekAt == null ? "" : dateText(facts.weekAt, lang, facts.zone);
      return {
        title: event,
        // It starts the sentence: "Tir. 14. okt. kl. 18:00 er aflyst."
        body: da
          ? `${week.charAt(0).toUpperCase()}${week.slice(1)} er aflyst. For få kan komme.`
          : `${week} is off. Too few can come.`,
        url: details,
        thread,
      };
    }
    // One of your own rules no longer fits who is coming (#293). Only to you, and
    // the rule itself is never on the lock screen.
    case "rule_check": {
      const missing = actor && actor !== NO_NAME ? actor : null;
      return {
        title: event,
        body: da
          ? `${missing ? `${missing} kommer ikke` : "Det er ændret, hvem der kommer"}. Passer det dig stadig?`
          : `${missing ? `Not coming: ${missing}` : "Who is coming has changed"}. Does it still suit you?`,
        url: facts.chosenAt === null ? dates : details,
        thread,
      };
    }
    // The rest of your own rules (#296), as quiet about what they say.
    case "rule_ask":
      return {
        title: event,
        body: da
          ? "Der er noget, kun du kan svare på, før aftalen. Ja eller nej?"
          : "There is something only you can answer before the event. Yes or no?",
        url: facts.chosenAt === null ? dates : details,
        thread,
      };
    case "rule_tell":
      return {
        title: event,
        body: da
          ? "Du ville have besked om en dato som den her."
          : "You wanted to be told about a date like this one.",
        url: facts.chosenAt === null ? dates : details,
        thread,
      };
    case "rule_turned":
      return {
        title: event,
        body: da
          ? "En af dine regler passer ikke til datoen. Passer den dig stadig?"
          : "One of your rules doesn't fit the date. Does it still suit you?",
        url: facts.chosenAt === null ? dates : details,
        thread,
      };
    // The forecast (#297): what it says is no secret, whose rule it is about is.
    case "rule_weather":
      return {
        title: event,
        body: da
          ? "Vejrudsigten passer ikke til en af dine regler. Passer datoen dig stadig?"
          : "The forecast doesn't fit one of your rules. Does the date still suit you?",
        url: facts.chosenAt === null ? dates : details,
        thread,
      };
    // It has been a while (#299): a day that looks free, or none found. Only to the
    // rule's owner; what the rule says is never on the lock screen.
    case "rule_nudge": {
      const day = facts.weekAt == null ? null : dayText(facts.weekAt, lang);
      const plan = `/plan/${facts.groupId ?? ""}`;
      return {
        title: group,
        body: da
          ? `Det er noget tid siden sidst. ${day ? `${day} ser ledig ud.` : "Skal vi finde en dag?"}`
          : `It has been a while. ${day ? `${day} looks free.` : "Shall we find a day?"}`,
        url: facts.weekAt == null ? plan : `${plan}/${isoDay(facts.weekAt)}`,
        thread: `nudge-${facts.groupId ?? ""}`,
      };
    }
    case "group_invitation":
      return {
        title: da ? "Ny invitation" : "New invitation",
        body: da ? `${who} inviterede dig til ${group}.` : `${who} invited you to ${group}.`,
        url: facts.groupId ? `/invited/${facts.groupId}` : "/groups",
      };
    // Somebody wants to be friends (#334), and maybe have you in a group: answered in Venner.
    case "share_ask":
      return {
        title: da ? "Venneanmodning" : "Friend request",
        body: facts.groupName
          ? da
            ? `${who} vil være venner og have dig med i ${facts.groupName}.`
            : `${who} wants to be friends and have you in ${facts.groupName}.`
          : da
            ? `${who} vil være venner.`
            : `${who} wants to be friends.`,
        url: facts.friendId ? `/profile/friends?from=${facts.friendId}` : "/profile/friends",
      };
    // A friend put you in a group (#334): it opens on the group, where the way out is.
    case "group_added":
      return {
        title: group,
        body: da ? `${who} har føjet dig til gruppen.` : `${who} added you to the group.`,
        url: facts.groupId ? `/groups/${facts.groupId}` : "/groups",
      };
    // They said yes: the app opens the shared calendar with just the two of you, and the
    // website, or an older app, Venner.
    case "share_yes":
      return {
        title: da ? "Nye venner" : "New friends",
        body: da ? `${who} har sagt ja til at være venner.` : `${who} said yes to being friends.`,
        url: facts.friendId ? `/profile/friends?with=${facts.friendId}` : "/profile/friends",
      };
    // A calendar somebody planned with is old and never came (#309): never who, or that
    // anybody did. Opening the app is all it takes for the phone's own.
    case "calendar_open":
    case "calendar_reconnect": {
      const since = facts.weekAt == null ? null : dateOnly(facts.weekAt, lang);
      const open = facts.topic === "calendar_open";
      const old = da
        ? `Den er ikke opdateret${since ? ` siden ${since}` : ""}.`
        : `It hasn't been updated${since ? ` since ${since}` : " for a while"}.`;
      const what = open
        ? da
          ? "Åbn appen, så passer den igen."
          : "Open the app and it is right again."
        : da
          ? "Forbind den igen i Kalendere."
          : "Connect it again in Calendars.";
      return {
        title: da ? "Din kalender" : "Your calendar",
        body: `${old} ${what}`,
        url: open ? undefined : "/calendar-overview/accounts",
        thread: "calendar",
      };
    }
    // A blind date (#311): the same words to everyone asked, whatever they answered.
    case "blind_ask":
    case "blind_on": {
      const day = facts.weekAt == null ? "" : blindDay(facts.weekAt, lang, now);
      const start = `${day.charAt(0).toUpperCase()}${day.slice(1)}`;
      const title =
        facts.topic === "blind_ask"
          ? da
            ? `Skal I ses ${day}?`
            : `Meet up on ${day}?`
          : da
            ? `${start} bliver til noget`
            : `${start} is happening`;
      return {
        title,
        body: da ? `Blind date med ${group}` : `Blind date with ${group}`,
        url: `/blind/${facts.blindId ?? ""}`,
        thread: `blind-${facts.blindId ?? ""}`,
      };
    }
    case "reminder":
      // "Påmind" (the suggester's own nudge): who is waiting, and for what.
      return {
        title: event,
        body: da
          ? `${who} venter på dit svar. ${only ? `Kan du ${only}?` : "Stem på datoerne."}`
          : `${who} is waiting for your answer. ${only ? `Can you make ${only}?` : "Vote on the dates."}`,
        url: dates,
        thread,
      };
    case "deadline":
      return {
        title: event,
        body: da
          ? `Svarfristen er i dag eller i morgen. ${only ? `Kan du ${only}?` : "Du mangler at svare."}`
          : `The deadline is today or tomorrow. ${only ? `Can you make ${only}?` : "You have not answered yet."}`,
        url: dates,
        thread,
      };
  }
}
