/**
 * The fake backend's answers, for the Swift decoders (CasyAPI's AnswersTests;
 * docs/native-ios-plan.md). The fake is typed with src/api's types, so a change
 * to an answer's shape fails here until the files are written again
 * (UPDATE_PARITY=1 npx vitest run e2e/apiAnswers), and then fails the Swift
 * decoders until they are changed too. Run by Vitest, not Playwright.
 */
import { readFileSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import process from "node:process";
import { describe, expect, it } from "vitest";

import { addReviews } from "./adminReviews";
import { FakeBackend } from "./backend";
import {
  addBlindDate,
  addEventAsk,
  leaveEmilOut,
  DEFAULT_WORLD,
  makeWorld,
  ME,
  type World,
  type WorldOptions,
} from "./world";

const ANSWERS = resolve(process.cwd(), "ios/Packages/CasyAPI/Tests/CasyAPITests/Answers");
const EMPTY: WorldOptions = { calendars: "none", groups: "none" };

/** Mia as an admin, for admin mode's answers. */
const asAdmin = (w: World) => {
  w.admin = "current";
};

/** An admin with reports waiting. */
const withReviews = (w: World) => {
  asAdmin(w);
  addReviews(w);
};

/** Friends who share calendars, are asked and are asking, and a plan with one of them (#306). */
const withShares = (w: World) => {
  w.friends = [
    { profileId: "p-past", name: "Tilde", share: "asked" },
    { profileId: "p-ida", name: "Ida", share: "asks" },
    { profileId: "p-bo", name: "Bo", share: "on" },
    ...w.friends,
  ];
  w.groups.push({
    ...w.groups[0],
    id: "g-with",
    hidden: true,
    members: [
      ...w.groups[0].members.filter((m) => m.isYou),
      { ...w.groups[0].members[0], profileId: "p-past", name: "Tilde", isYou: false },
    ],
  });
};

/** Someone who asks to be friends and have Mia in a group of theirs (#334). */
const withOffer = (w: World) => {
  w.friends = [
    {
      profileId: "p-ida",
      name: "Ida",
      share: "asks",
      group: { id: "g-choir", name: "Koret", pictureUrl: null, memberCount: 6, friends: 2 },
    },
  ];
};

/** A blind date (#311) asked about, on without Mia, or with her. */
const withBlind = (state: "asking" | "on" | "in") => (w: World) => addBlindDate(w, state);

const ASKED: [
  file: string,
  world: WorldOptions,
  fn: string,
  body: Record<string, unknown>,
  setup?: (w: World) => void,
  /** The address's own parameters, for a function read with GET (calendar-busy). */
  params?: Record<string, string>,
][] = [
  ["whoami", DEFAULT_WORLD, "groups", { action: "whoami" }],
  ["blind-asking", DEFAULT_WORLD, "blind-dates", { action: "list" }, withBlind("asking")],
  [
    "blind-answer",
    DEFAULT_WORLD,
    "blind-dates",
    { action: "answer", id: "blind-1", yes: true },
    withBlind("asking"),
  ],
  ["blind-on", DEFAULT_WORLD, "blind-dates", { action: "list" }, withBlind("on")],
  [
    "events-edit-blind",
    DEFAULT_WORLD,
    "events",
    { action: "edit", proposalId: "ev-blind", title: "Bowling", place: "Valby", note: "" },
    withBlind("in"),
  ],
  ["event-asks", DEFAULT_WORLD, "events", { action: "asks" }, addEventAsk],
  [
    "events-ask-in",
    DEFAULT_WORLD,
    "events",
    { action: "ask-in", proposalId: "ev-party", members: ["p-emil"] },
    (w) => {
      leaveEmilOut(w);
      w.events.find((e) => e.id === "ev-party")!.clash = true;
    },
  ],
  ["groups-list", DEFAULT_WORLD, "groups", { action: "list" }],
  ["groups-list-empty", EMPTY, "groups", { action: "list" }],
  ["groups-invitations", DEFAULT_WORLD, "groups", { action: "invitations" }],
  [
    "groups-accept-invitation",
    DEFAULT_WORLD,
    "groups",
    { action: "accept-invitation", groupId: "g-badminton" },
  ],
  [
    "groups-decline-invitation",
    DEFAULT_WORLD,
    "groups",
    { action: "decline-invitation", groupId: "g-badminton" },
  ],
  ["groups-block", DEFAULT_WORLD, "groups", { action: "block", invitationGroupId: "g-badminton" }],
  ["groups-leave", DEFAULT_WORLD, "groups", { action: "leave", groupId: "g-running" }],
  ["groups-friends", DEFAULT_WORLD, "groups", { action: "friends" }],
  [
    "groups-find-people",
    DEFAULT_WORLD,
    "groups",
    { action: "find-people", query: "fre" },
    (w) => {
      w.friends = [{ profileId: "p-frederik", name: "Frederik Bak", share: "asked" }];
    },
  ],
  ["groups-be-found", DEFAULT_WORLD, "groups", { action: "be-found" }],
  ["groups-set-searchable", DEFAULT_WORLD, "groups", { action: "set-searchable", on: false }],
  [
    "groups-share-answer",
    DEFAULT_WORLD,
    "groups",
    { action: "share-answer", profileId: "p-ida", yes: false },
    withShares,
  ],
  // A yes that puts Mia in a group too (#334).
  [
    "groups-share-answer-group",
    DEFAULT_WORLD,
    "groups",
    { action: "share-answer", profileId: "p-ida", yes: true, groupId: "g-choir" },
    withOffer,
  ],
  ["groups-friends-offer", DEFAULT_WORLD, "groups", { action: "friends" }, withOffer],
  [
    "groups-list-added",
    DEFAULT_WORLD,
    "groups",
    { action: "list" },
    (w) => {
      w.groups[0].addedBy = { profileId: "p-jonas", name: "Jonas", at: "2026-10-07T07:10:00.000Z" };
    },
  ],
  [
    "groups-busy-not-shared",
    DEFAULT_WORLD,
    "groups",
    {
      action: "busy",
      groupId: "g-with",
      from: "2026-10-07T00:00:00.000Z",
      to: "2026-10-14T00:00:00.000Z",
    },
    withShares,
  ],
  // A group with two who aren't Mia's friends (#334), whose times come without a name.
  [
    "groups-busy-others",
    DEFAULT_WORLD,
    "groups",
    {
      action: "busy",
      groupId: "g-running",
      from: "2026-10-07T00:00:00.000Z",
      to: "2026-10-14T00:00:00.000Z",
    },
    (w) => {
      w.friends = [];
    },
  ],
  // Picked in the shared calendar, with no group between you.
  [
    "groups-busy-friends",
    DEFAULT_WORLD,
    "groups",
    {
      action: "busy",
      profileIds: ["p-jonas", "p-past"],
      from: "2026-10-07T00:00:00.000Z",
      to: "2026-10-14T00:00:00.000Z",
    },
    withShares,
  ],
  [
    "groups-preview-friend",
    DEFAULT_WORLD,
    "groups",
    { action: "preview-friend", token: "test-friend-token" },
  ],
  ["groups-friend-link", DEFAULT_WORLD, "groups", { action: "friend-link", app: true }],
  [
    "groups-share-withdraw",
    DEFAULT_WORLD,
    "groups",
    { action: "share-withdraw", profileId: "p-past" },
    (w) => void w.friends.push({ profileId: "p-past", name: "Tilde", share: "asked" }),
  ],
  ["groups-remove-friend", DEFAULT_WORLD, "groups", { action: "remove-friend", profileId: "p-x" }],
  ["groups-invite", DEFAULT_WORLD, "groups", { action: "invite", groupId: "g-friday", app: true }],
  [
    "groups-invite-members",
    DEFAULT_WORLD,
    "groups",
    { action: "invite-members", groupId: "g-running", profileIds: ["p-jonas"], emails: [] },
  ],
  ["groups-create", DEFAULT_WORLD, "groups", { action: "create", name: "Brætspil" }],
  [
    "groups-rename",
    DEFAULT_WORLD,
    "groups",
    { action: "rename", groupId: "g-friday", name: "Fredag" },
  ],
  [
    "groups-describe",
    DEFAULT_WORLD,
    "groups",
    { action: "describe", groupId: "g-friday", description: "Øl" },
  ],
  [
    "groups-set-prime-dates",
    DEFAULT_WORLD,
    "groups",
    { action: "set-prime-dates", groupId: "g-friday", on: false },
  ],
  [
    "groups-report",
    DEFAULT_WORLD,
    "groups",
    {
      action: "report",
      kind: "member",
      groupId: "g-friday",
      memberId: "p-jonas",
      reason: "spam",
      note: "",
    },
  ],
  ["groups-block-member", DEFAULT_WORLD, "groups", { action: "block", profileId: "p-jonas" }],
  [
    "pictures-set-group-picture",
    DEFAULT_WORLD,
    "pictures",
    { action: "set-group-picture", groupId: "g-friday", image: "/9j/AAAA" },
  ],
  [
    "pictures-remove-group-picture",
    DEFAULT_WORLD,
    "pictures",
    { action: "remove-group-picture", groupId: "g-friday" },
  ],
  ["groups-delete", DEFAULT_WORLD, "groups", { action: "delete", groupId: "g-friday" }],
  ["account-data", DEFAULT_WORLD, "account", { action: "data" }],
  ["account-data-empty", EMPTY, "account", { action: "data" }],
  ["account-delete", DEFAULT_WORLD, "account", { action: "delete", confirm: true }],
  ["account-rules-all", DEFAULT_WORLD, "account", { action: "rules-all" }],
  ["account-push-settings", DEFAULT_WORLD, "account", { action: "push-settings" }],
  [
    "account-push-set",
    DEFAULT_WORLD,
    "account",
    { action: "push-set", kind: "deadline_near", on: false },
  ],
  ["events-list", DEFAULT_WORLD, "events", { action: "list" }],
  ["events-list-empty", EMPTY, "events", { action: "list" }],
  ["events-cancel", DEFAULT_WORLD, "events", { action: "cancel", proposalId: "ev-party" }],
  ["events-leave", DEFAULT_WORLD, "events", { action: "leave", proposalId: "ev-boardgames" }],
  [
    "events-add-to-calendar",
    DEFAULT_WORLD,
    "events",
    { action: "add-to-calendar", proposalId: "ev-run" },
  ],
  ["events-ics", DEFAULT_WORLD, "events", { action: "ics", proposalId: "ev-run" }],
  ["calendar-status", DEFAULT_WORLD, "calendar-status", {}],
  ["calendar-primary", DEFAULT_WORLD, "calendar-primary", { action: "get" }],
  [
    "calendar-busy",
    DEFAULT_WORLD,
    "calendar-busy",
    {},
    undefined,
    { from: "2026-10-05T00:00:00.000Z", to: "2026-10-20T00:00:00.000Z" },
  ],
  [
    "calendar-primary-set",
    DEFAULT_WORLD,
    "calendar-primary",
    { action: "set", calendarId: "cal-work" },
  ],
  [
    "calendar-primary-clear",
    DEFAULT_WORLD,
    "calendar-primary",
    { action: "set", calendarId: null },
  ],
  [
    "calendar-primary-auto-add",
    DEFAULT_WORLD,
    "calendar-primary",
    { action: "auto-add", autoAdd: true },
  ],
  [
    "calendar-set-purpose",
    DEFAULT_WORLD,
    "calendar-set-purpose",
    { calendarId: "cal-work", name: "Job" },
  ],
  [
    "calendar-add-ics",
    DEFAULT_WORLD,
    "calendar-add-ics",
    { url: "https://example.com/feed.ics", name: "Skema" },
  ],
  [
    "calendar-add-apple",
    EMPTY,
    "calendar-add-apple",
    { username: "mia@icloud.com", password: "abcd-efgh-ijkl-mnop" },
  ],
  ["calendar-sync", DEFAULT_WORLD, "calendar-sync", {}],
  ["calendar-disconnect", DEFAULT_WORLD, "calendar-disconnect", { connectionId: "conn-ics" }],
  ["rules-ai", DEFAULT_WORLD, "rules-ai", { text: "Ikke for tidligt", earlier: [] }],
  [
    "rules-ai-built",
    DEFAULT_WORLD,
    "rules-ai",
    { text: "ikke fredagsbar uden Freja", built: true },
    undefined,
    { lang: "da" },
  ],
  [
    "rules-ai-choice",
    DEFAULT_WORLD,
    "rules-ai",
    { text: "ikke løb tidligt", built: true },
    undefined,
    { lang: "da" },
  ],
  [
    "rules-ai-states",
    DEFAULT_WORLD,
    "rules-ai",
    { text: "kun når jeg ikke har børnene", built: true, states: true },
    undefined,
    { lang: "da" },
  ],
  ["reason-ai", DEFAULT_WORLD, "reason-ai", { text: "Jeg har eksamen" }],
  ["entries-ai", DEFAULT_WORLD, "entries-ai", { text: "Jeg rejser", earlier: [], current: null }],
  [
    "calendar-entries-add",
    DEFAULT_WORLD,
    "calendar-entries",
    {
      action: "add",
      entries: [
        {
          kind: "away",
          label: "Rejse",
          start: "2026-10-11T22:00:00.000Z",
          end: "2026-10-19T22:00:00.000Z",
          allDay: true,
        },
      ],
    },
  ],
  ["events-settle", DEFAULT_WORLD, "events", { action: "settle", proposalId: "ev-cinema" }],
  [
    "events-deadline",
    DEFAULT_WORLD,
    "events",
    { action: "deadline", proposalId: "ev-cinema", answerDays: 3 },
  ],
  ["events-remind", DEFAULT_WORLD, "events", { action: "remind", proposalId: "ev-cinema" }],
  [
    "events-answer",
    DEFAULT_WORLD,
    "events",
    { action: "answer", proposalId: "ev-boardgames", dateId: "d-bg-1", response: "declined" },
  ],
  [
    "events-reason",
    DEFAULT_WORLD,
    "events",
    { action: "reason", proposalId: "ev-boardgames", kind: "other", line: "Vi flytter den dag" },
    (world) => {
      const vote = world.events.find((e) => e.id === "ev-boardgames");
      if (vote) vote.candidates[0].answers[ME.id] = "declined";
    },
  ],
  ["admin-status", DEFAULT_WORLD, "admin", { action: "status" }],
  ["admin-overview", DEFAULT_WORLD, "admin", { action: "overview" }, asAdmin],
  [
    "admin-delete-group",
    DEFAULT_WORLD,
    "admin",
    { action: "deleteGroup", groupId: "g-x" },
    asAdmin,
  ],
  [
    "admin-remove-member",
    DEFAULT_WORLD,
    "admin",
    { action: "removeMember", groupId: "g-x", profileId: "p-x" },
    asAdmin,
  ],
  [
    "admin-delete-user",
    DEFAULT_WORLD,
    "admin",
    { action: "deleteUser", profileId: "p-x" },
    asAdmin,
  ],
  ["admin-reports", DEFAULT_WORLD, "admin", { action: "reports" }, withReviews],
  [
    "admin-report-handled",
    DEFAULT_WORLD,
    "admin",
    { action: "reportHandled", id: "r-1" },
    withReviews,
  ],
  [
    "admin-remove-avatar",
    DEFAULT_WORLD,
    "admin",
    { action: "removeAvatar", memberId: "p-kim" },
    withReviews,
  ],
  [
    "admin-remove-group-picture",
    DEFAULT_WORLD,
    "admin",
    { action: "removeGroupPicture", groupId: "g-badminton" },
    withReviews,
  ],
  ["admin-push-test", DEFAULT_WORLD, "admin", { action: "pushTest", lang: "da" }, asAdmin],
  ["admin-sync-user", DEFAULT_WORLD, "admin", { action: "syncUser", userId: "p-x" }, asAdmin],
  [
    "admin-sync-connection",
    DEFAULT_WORLD,
    "admin",
    { action: "syncConnection", connectionId: "c-x" },
    asAdmin,
  ],
  ["admin-wake-phones", DEFAULT_WORLD, "admin", { action: "wakePhones" }, asAdmin],
  [
    "admin-set-ai-tester",
    DEFAULT_WORLD,
    "admin",
    { action: "setAiTester", profileId: "p-sara", allowed: true },
    asAdmin,
  ],
  ["account-export", DEFAULT_WORLD, "account", { action: "export" }],
  ["account-ai-consent", DEFAULT_WORLD, "account", { action: "ai-consent", on: false }],
  ["account-reasons-delete", DEFAULT_WORLD, "account", { action: "reasons-delete" }],
  ["groups-blocked", DEFAULT_WORLD, "groups", { action: "blocked" }],
  ["groups-unblock", DEFAULT_WORLD, "groups", { action: "unblock", profileId: "p-x" }],
];

describe.each(ASKED)("%s", (file, options, name, body, setup, params) => {
  const world = makeWorld(options);
  setup?.(world);
  const answer = new FakeBackend(world).answer({
    name,
    params: new URLSearchParams(params),
    body,
  });
  const text = `${JSON.stringify(answer.json, null, 2)}\n`;
  const path = resolve(ANSWERS, `${file}.json`);

  it("is an answer the backend gives", () => {
    expect(answer.status).toBe(200);
  });

  it.runIf(process.env.UPDATE_PARITY)("is written", () => {
    writeFileSync(path, text);
  });

  it.skipIf(process.env.UPDATE_PARITY)("matches what the Swift decoders read", () => {
    expect(readFileSync(path, "utf8") === text).toBe(true);
  });
});
