// Run with: deno test --node-modules-dir=none supabase/functions/_shared/
import { assert, assertEquals } from "jsr:@std/assert@1";

import { composePush, dateText, type PushFacts, type PushTopic } from "./pushText.ts";

const SATURDAY_19 = Date.parse("2026-11-14T18:00:00Z"); // 19:00 Danish time

const facts = (topic: PushTopic, extra: Partial<PushFacts> = {}): PushFacts => ({
  topic,
  proposalId: "e1",
  actorName: "Sara",
  eventTitle: "Grillaften",
  groupName: "Fredagsholdet",
  chosenAt: SATURDAY_19,
  ...extra,
});

Deno.test("a date reads in Danish time, the clock as 19:00 in both languages", () => {
  assertEquals(dateText(SATURDAY_19, "da"), "lør. 14. nov. kl. 19:00");
  assertEquals(dateText(SATURDAY_19, "en"), "Sat 14 Nov at 19:00");
  // Summer time: 22:00 UTC is midnight in Copenhagen.
  assertEquals(dateText(Date.parse("2026-07-01T22:00:00Z"), "en").endsWith("at 00:00"), true);
});

Deno.test("an invitation to vote names who asked and opens the dates", () => {
  assertEquals(composePush(facts("invited"), "da"), {
    title: "Grillaften",
    body: "Sara foreslog datoer. Svar nu.",
    url: "/events/e1/dates",
    thread: "event-e1",
  });
  assertEquals(composePush(facts("invited"), "en").body, "Sara suggested dates. Tap to answer.");
});

Deno.test("a friend request says which group comes with it, and opens on who asks (#334)", () => {
  const none = { proposalId: null, eventTitle: null, groupName: null, friendId: "p-1" };
  assertEquals(composePush(facts("share_ask", none), "da"), {
    title: "Venneanmodning",
    body: "Sara vil være venner.",
    url: "/profile/friends?from=p-1",
  });
  const along = facts("share_ask", { ...none, groupName: "Fredagsbar" });
  assertEquals(composePush(along, "da").body, "Sara vil være venner og have dig med i Fredagsbar.");
  assertEquals(
    composePush(along, "en").body,
    "Sara wants to be friends and have you in Fredagsbar.",
  );
});

Deno.test("added to a group by a friend, it opens the group (#334)", () => {
  const added = { proposalId: null, eventTitle: null, groupName: "Fredagsbar", groupId: "g-1" };
  assertEquals(composePush(facts("group_added", added), "da"), {
    title: "Fredagsbar",
    body: "Sara har føjet dig til gruppen.",
    url: "/groups/g-1",
  });
});

Deno.test("a yes to being friends opens your calendars together (#306, #334)", () => {
  const none = { proposalId: null, eventTitle: null, groupName: null };
  assertEquals(composePush(facts("share_yes", { ...none, friendId: "p-1" }), "da"), {
    title: "Nye venner",
    body: "Sara har sagt ja til at være venner.",
    url: "/profile/friends?with=p-1",
  });
  assertEquals(composePush(facts("share_yes", none), "en"), {
    title: "New friends",
    body: "Sara said yes to being friends.",
    url: "/profile/friends",
  });
});

Deno.test("a reminder names who is waiting and opens the dates (Påmind)", () => {
  assertEquals(composePush(facts("reminder"), "da"), {
    title: "Grillaften",
    body: "Sara venter på dit svar. Stem på datoerne.",
    url: "/events/e1/dates",
    thread: "event-e1",
  });
  assertEquals(
    composePush(facts("reminder"), "en").body,
    "Sara is waiting for your answer. Vote on the dates.",
  );
});

Deno.test("a decided vote says the date and opens the event", () => {
  const message = composePush(facts("decided"), "da");
  assertEquals(message.body, "Datoen er fundet: lør. 14. nov. kl. 19:00");
  assertEquals(message.url, "/events/e1");
  assertEquals(composePush(facts("moved"), "en").body, "The date has moved: Sat 14 Nov at 19:00");
});

Deno.test("whole days are said as days, never as midnight (#339)", () => {
  const holiday = {
    kind: "vacation" as const,
    chosenAt: Date.parse("2027-07-09T22:00:00Z"),
    chosenEnd: Date.parse("2027-07-13T22:00:00Z"),
  };
  assertEquals(
    composePush(facts("decided", holiday), "da").body,
    "Datoen er fundet: lør. 10. jul. til tirs. 13. jul.",
  );
  assertEquals(
    composePush(facts("moved", holiday), "en").body,
    "The date has moved: Sat 10 Jul to Tue 13 Jul",
  );
  // A trip from midnight to midnight is whole days too, and one day is said once.
  const day = { ...holiday, kind: "trip" as const, chosenEnd: Date.parse("2027-07-10T22:00:00Z") };
  assertEquals(composePush(facts("decided", day), "en").body, "The date is set: Sat 10 Jul");
});

Deno.test("a trip says when it leaves and the day it is back (#339)", () => {
  const trip = {
    kind: "trip" as const,
    chosenAt: Date.parse("2026-11-13T16:00:00Z"),
    chosenEnd: Date.parse("2026-11-15T19:00:00Z"),
  };
  assertEquals(
    composePush(facts("decided", trip), "da").body,
    "Datoen er fundet: fre. 13. nov. kl. 17:00 til søn. 15. nov.",
  );
});

Deno.test("a group at home elsewhere gets its own clock beside the Danish (#339)", () => {
  assertEquals(
    dateText(SATURDAY_19, "da", "Europe/London"),
    "lør. 14. nov. kl. 19:00 (18:00 i London)",
  );
  assertEquals(
    dateText(SATURDAY_19, "en", "America/New_York"),
    "Sat 14 Nov at 19:00 (13:00 in New York)",
  );
  assertEquals(dateText(SATURDAY_19, "da", "Europe/Stockholm"), "lør. 14. nov. kl. 19:00");
  assertEquals(dateText(SATURDAY_19, "da", "Not/A_Zone"), "lør. 14. nov. kl. 19:00");
});

Deno.test("without a name, it is someone", () => {
  assertEquals(
    composePush(facts("cancelled", { actorName: null }), "en").body,
    "Someone cancelled the event.",
  );
  assertEquals(
    composePush(facts("invited", { actorName: "  " }), "da").body.startsWith("Én "),
    true,
  );
  assertEquals(composePush(facts("invited", { eventTitle: null }), "da").title, "Aftale");
});

Deno.test("a group invitation names the group and opens the invitations", () => {
  const message = composePush(facts("group_invitation", { proposalId: null }), "da");
  assertEquals(message, {
    title: "Ny invitation",
    body: "Sara inviterede dig til Fredagsholdet.",
    url: "/groups",
  });
});

Deno.test("every notification, in both languages, has no emoji and no long dash", () => {
  const topics: PushTopic[] = [
    "invited",
    "decided",
    "no_date",
    "choose",
    "reopened",
    "moved",
    "cancelled",
    "group_invitation",
    "deadline",
    "new_dates",
    "reminder",
    "rule_nudge",
    "share_ask",
    "share_yes",
    "group_added",
  ];
  for (const topic of topics) {
    for (const lang of ["da", "en"] as const) {
      const { title, body, url } = composePush(facts(topic), lang);
      assert(title && body && url, `${topic} ${lang} says something and leads somewhere`);
      assert(!/[–—]/.test(`${title}${body}`), `${topic} ${lang} has a long dash`);
      assert(
        !/\p{Extended_Pictographic}/u.test(`${title}${body}`),
        `${topic} ${lang} has an emoji`,
      );
    }
  }
});

Deno.test("someone with no name is the language's own word in a notification (#170)", () => {
  assertEquals(
    composePush(facts("invited", { actorName: "Someone" }), "da").body.startsWith("Én "),
    true,
  );
});

Deno.test("a notification of an invitation opens that invitation (#224)", () => {
  const message = composePush(facts("group_invitation", { groupId: "g1" }), "da");
  assertEquals(message.url, "/invited/g1");
});

Deno.test("a weekly event's week (#94): who can't, or that it is off, with its date", () => {
  const week = { weekAt: SATURDAY_19, actorName: "Maja og Bo" };
  assertEquals(
    composePush(facts("week_clash", week), "da").body,
    "Maja og Bo kan ikke lør. 14. nov. kl. 19:00.",
  );
  assertEquals(
    composePush(facts("week_clash", week), "en").body,
    "Maja og Bo can't make it Sat 14 Nov at 19:00.",
  );
  assertEquals(
    composePush(facts("week_cancelled", week), "da").body,
    "Lør. 14. nov. kl. 19:00 er aflyst. For få kan komme.",
  );
  assertEquals(composePush(facts("week_cancelled", week), "en").url, "/events/e1");
});

Deno.test("a rule that finds a day names the group and the day, never the rule (#299)", () => {
  const nudge = (weekAt: number | null) =>
    facts("rule_nudge", { proposalId: null, chosenAt: null, groupId: "g1", weekAt });
  // Midnight in Denmark: still the evening before in UTC.
  const midnight = Date.parse("2026-11-13T23:00:00Z");
  assertEquals(composePush(nudge(midnight), "da"), {
    title: "Fredagsholdet",
    body: "Det er noget tid siden sidst. Lørdag den 14. november ser ledig ud.",
    url: "/plan/g1/2026-11-14",
    thread: "nudge-g1",
  });
  assertEquals(
    composePush(nudge(midnight), "en").body,
    "It has been a while. Saturday 14 November looks free.",
  );
  assertEquals(composePush(nudge(null), "da").url, "/plan/g1");
  assertEquals(composePush(nudge(null), "en").body, "It has been a while. Shall we find a day?");
});

Deno.test("a yes that is ready is said with the invitation, never why (#299)", () => {
  const body = (ready: number, of: number, lang: "da" | "en") =>
    composePush(facts("invited", { yes: { ready, of } }), lang).body;
  assertEquals(body(2, 3, "da"), "Sara foreslog datoer. Dit ja til 2 af 3 er klar til at sende.");
  assertEquals(body(3, 3, "da"), "Sara foreslog datoer. Dit ja er klar til at sende.");
  assertEquals(body(1, 3, "en"), "Sara suggested dates. Your yes to 1 of 3 is ready to send.");
  assertEquals(body(0, 3, "da"), "Sara foreslog datoer. Svar nu.");
});

Deno.test("an old calendar says since when, and never that somebody planned (#309)", () => {
  const old = (topic: PushTopic, weekAt: number | null = Date.parse("2026-11-17T23:30:00Z")) =>
    facts(topic, { proposalId: null, actorName: null, eventTitle: null, groupName: null, weekAt });
  assertEquals(composePush(old("calendar_open"), "da"), {
    title: "Din kalender",
    body: "Den er ikke opdateret siden 18. november. Åbn appen, så passer den igen.",
    url: undefined,
    thread: "calendar",
  });
  assertEquals(
    composePush(old("calendar_open"), "en").body,
    "It hasn't been updated since 18 November. Open the app and it is right again.",
  );
  assertEquals(composePush(old("calendar_reconnect"), "da"), {
    title: "Din kalender",
    body: "Den er ikke opdateret siden 18. november. Forbind den igen i Kalendere.",
    url: "/calendar-overview/accounts",
    thread: "calendar",
  });
  assertEquals(
    composePush(old("calendar_reconnect", null), "en").body,
    "It hasn't been updated for a while. Connect it again in Calendars.",
  );
});

Deno.test("a blind date says the day and the group, the same to everyone asked (#311)", () => {
  const sunday = Date.parse("2027-01-03T16:00:00Z");
  const friday = Date.parse("2027-01-08T16:00:00Z");
  const blind = (topic: PushTopic, weekAt = friday) =>
    facts(topic, { proposalId: null, actorName: null, chosenAt: null, weekAt, blindId: "b1" });
  assertEquals(composePush(blind("blind_ask"), "da", sunday), {
    title: "Skal I ses fredag?",
    body: "Blind date med Fredagsholdet",
    url: "/blind/b1",
    thread: "blind-b1",
  });
  assertEquals(composePush(blind("blind_on"), "da", sunday).title, "Fredag bliver til noget");
  assertEquals(composePush(blind("blind_on"), "en", sunday).title, "Friday is happening");
  // A week or more away the weekday alone could be the wrong one.
  const later = blind("blind_ask", Date.parse("2027-01-15T16:00:00Z"));
  assertEquals(composePush(later, "da", sunday).title, "Skal I ses fredag den 15.?");
  assertEquals(composePush(later, "en", sunday).title, "Meet up on Friday 15 January?");
});

Deno.test("a blind date that is off was cancelled by nobody (#311)", () => {
  const off = facts("cancelled", { actorName: null, blind: true });
  assertEquals(composePush(off, "da").body, "Aftalen er aflyst. Der er ikke nok, der kan.");
});

Deno.test("asked to an event whose date is set: who asks, and when it is (#342)", () => {
  const now = Date.parse("2026-11-01T10:00:00Z");
  const ask = (chosenAt: number) =>
    facts("ask_in", { proposalId: "e1", actorName: "Sara", eventTitle: "Middag", chosenAt });
  const friday = Date.parse("2026-11-13T18:00:00Z");
  assertEquals(composePush(ask(friday), "da", now), {
    title: "Middag",
    body: "Sara spørger, om du er med: fre. 13. nov. kl. 19:00",
    url: "/events/e1",
    thread: "event-e1",
  });
  assertEquals(
    composePush(ask(friday), "en", now).body,
    "Sara asks if you're in: Fri 13 Nov at 19:00",
  );
  // A repeating event's first date, long over, says nothing.
  assertEquals(composePush(ask(now - 86_400_000), "da", now).body, "Sara spørger, om du er med.");
});

Deno.test("something new at the same time says never what (#343)", () => {
  const clash = facts("clash", { proposalId: "e1", eventTitle: "Middag", actorName: null });
  assertEquals(composePush(clash, "da"), {
    title: "Middag",
    body: "Du har fået noget andet på samme tid. Kan du stadig?",
    url: "/events/e1",
    thread: "event-e1",
  });
});

Deno.test("a vote with one date left says it, so a button answers something seen (#344)", () => {
  const only = { start: SATURDAY_19, end: SATURDAY_19 + 3 * 3600_000 };
  const said = (topic: PushTopic, lang: "da" | "en", extra: Partial<PushFacts> = {}) =>
    composePush(facts(topic, { only, kind: "single", chosenAt: null, ...extra }), lang).body;
  assertEquals(said("invited", "da"), "Sara foreslår lør. 14. nov. kl. 19:00. Kan du?");
  assertEquals(said("invited", "en"), "Sara suggests Sat 14 Nov at 19:00. Can you make it?");
  assertEquals(
    said("invited", "da", { yes: { ready: 1, of: 1 } }),
    "Sara foreslår lør. 14. nov. kl. 19:00. Dit ja er klar til at sende.",
  );
  assertEquals(said("new_dates", "da"), "Sara foreslår nu lør. 14. nov. kl. 19:00. Kan du?");
  assertEquals(said("reminder", "da"), "Sara venter på dit svar. Kan du lør. 14. nov. kl. 19:00?");
  assertEquals(
    said("deadline", "en"),
    "The deadline is today or tomorrow. Can you make Sat 14 Nov at 19:00?",
  );
  // Whole days end in a month's own full stop: never two.
  const holiday = {
    kind: "vacation" as const,
    only: { start: Date.parse("2027-07-09T22:00:00Z"), end: Date.parse("2027-07-13T22:00:00Z") },
  };
  assertEquals(
    said("invited", "da", holiday),
    "Sara foreslår lør. 10. jul. til tirs. 13. jul. Kan du?",
  );
});

Deno.test("the buttons carry what they answer and whose it is (#344)", () => {
  const vote = { kind: "vote" as const, who: "p1", dates: ["d1"] };
  assertEquals(composePush(facts("invited", { answer: vote }), "da").answer, {
    ...vote,
    event: "e1",
  });
  const blind = { proposalId: null, blindId: "b1", weekAt: SATURDAY_19 };
  assertEquals(
    composePush(facts("blind_ask", { ...blind, answer: { kind: "blind", who: "p1" } }), "da")
      .answer,
    { kind: "blind", who: "p1", blind: "b1" },
  );
  assertEquals(composePush(facts("invited"), "da").answer, undefined);
});
