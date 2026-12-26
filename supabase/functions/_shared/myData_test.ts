import { assert, assertEquals } from "jsr:@std/assert@1";

import {
  credentialKind,
  savedLanguage,
  shapeCalendars,
  savedShare,
  shapeGroups,
  signInMethods,
  type ConnectionRow,
} from "./myData.ts";
import type { ShareRow } from "./calendarShares.ts";

Deno.test("a credential is named by kind, and only when one is stored", () => {
  assertEquals(credentialKind("google", true), "oauth");
  assertEquals(credentialKind("outlook", true), "oauth");
  assertEquals(credentialKind("apple", true), "password");
  assertEquals(credentialKind("ics", true), "link");
  assertEquals(credentialKind("google", false), null);
});

Deno.test("sign-in methods come from the login, each once, email last", () => {
  assertEquals(
    signInMethods({ id: "u", app_metadata: { providers: ["email", "google", "google"] } }),
    ["google", "email"],
  );
  assertEquals(signInMethods({ id: "u", app_metadata: { provider: "email" } }), ["email"]);
  assertEquals(signInMethods({ id: "u" }), []);
});

const connection = (overrides: Partial<ConnectionRow> = {}): ConnectionRow => ({
  provider: "apple",
  account_label: "me@icloud.com",
  status: "connected",
  created_at: "2026-09-01T10:00:00Z",
  last_synced_at: "2026-10-04T10:17:00Z",
  calendar_secrets: { connection_id: "c1" },
  calendar_sources: [
    {
      id: "s1",
      display_name: "Home",
      custom_name: null,
      category_name: null,
      purpose: "personal",
      purpose_source: "ai",
      priority: "normal",
      included: true,
      calendar_busy_cache: [{ count: 12 }],
    },
    {
      id: "s2",
      display_name: "Work",
      custom_name: "Job",
      category_name: null,
      purpose: "work",
      purpose_source: "user",
      priority: "never",
      included: false,
      calendar_busy_cache: [],
    },
  ],
  ...overrides,
});

Deno.test("calendars carry their own busy counts and the credential's kind", () => {
  const [account] = shapeCalendars([connection()]);
  assertEquals(account.credential, "password");
  assertEquals(account.label, "me@icloud.com");
  assertEquals(
    account.calendars.map((c) => [c.name, c.customName, c.included, c.busyCount, c.purposeGuessed]),
    [
      ["Home", null, true, 12, true],
      ["Work", "Job", false, 0, false],
    ],
  );
});

Deno.test("a phone's key is said to be kept, never what it is", () => {
  const [phone] = shapeCalendars([connection({ provider: "device", wake_token: "ab12" })]);
  assertEquals(phone.phoneKey, true);
  assert(!JSON.stringify(phone).includes("ab12"));
  assertEquals("phoneKey" in shapeCalendars([connection({ wake_token: null })])[0], false);
});

Deno.test("a connection without a stored secret has no credential", () => {
  assertEquals(shapeCalendars([connection({ calendar_secrets: null })])[0].credential, null);
  assertEquals(shapeCalendars([connection({ calendar_secrets: [] })])[0].credential, null);
});

Deno.test(
  "groups say how many are in them, whether you made them, and if their stars are off",
  () => {
    assertEquals(
      shapeGroups(
        [
          {
            joined_at: "2026-09-02T10:00:00Z",
            friend_groups: {
              name: "Team",
              description: "Fodbold om tirsdagen",
              created_by: "me",
              group_members: [{ count: 4 }],
            },
          },
          {
            joined_at: "2026-09-03T10:00:00Z",
            prime_dates: false,
            friend_groups: { name: "Friends", created_by: null, group_members: [{ count: 2 }] },
          },
          { joined_at: "2026-09-04T10:00:00Z", friend_groups: null },
        ],
        "me",
      ),
      [
        {
          name: "Team",
          description: "Fodbold om tirsdagen",
          members: 4,
          createdByYou: true,
          joinedAt: "2026-09-02T10:00:00Z",
          primeDates: true,
        },
        {
          name: "Friends",
          description: null,
          members: 2,
          createdByYou: false,
          joinedAt: "2026-09-03T10:00:00Z",
          primeDates: false,
        },
      ],
    );
  },
);

Deno.test("the email language is shown only when it is one Casy writes in", () => {
  assertEquals(savedLanguage({ id: "u", user_metadata: { lang: "en" } }), "en");
  assertEquals(savedLanguage({ id: "u", user_metadata: { lang: "da" } }), "da");
  assertEquals(savedLanguage({ id: "u", user_metadata: { lang: "fr" } }), null);
  assertEquals(savedLanguage({ id: "u" }), null);
});

Deno.test("your copy has your friend requests, and never what the other isn't told", () => {
  const now = Date.parse("2026-12-26T12:00:00Z");
  const asked = (by: string, more: Partial<ShareRow> = {}): ShareRow => ({
    a: "ida",
    b: "me",
    asked_by: by,
    asked_at: "2026-12-20T12:00:00Z",
    agreed_at: null,
    declined_at: null,
    withdrawn_at: null,
    ...more,
  });
  const at = "2026-12-21T12:00:00Z";
  const nobody = new Set<string>();
  const mine = (row: ShareRow, blocked = nobody) => savedShare(row, "me", blocked, now);
  assertEquals(mine(asked("me", { agreed_at: at })), "on");
  assertEquals(mine(asked("ida")), "asks");
  assertEquals(mine(asked("ida", { declined_at: at })), "declined");
  assertEquals(mine(asked("me", { withdrawn_at: at })), "withdrawn");
  // Ida's no looks unanswered; one Ida took back, or that a block kept away, was never shown.
  assertEquals(mine(asked("me", { declined_at: at })), "asked");
  assertEquals(mine(asked("ida", { withdrawn_at: at })), null);
  assertEquals(mine(asked("ida", { declined_at: at }), new Set(["ida"])), null);
});
