import { assertEquals } from "jsr:@std/assert@1";

import { agreedBusy, type AgreedEvent } from "./agreedBusy.ts";

const from = new Date("2026-10-01T00:00:00Z");
const to = new Date("2026-12-01T00:00:00Z");

type AgreedDate = AgreedEvent["dates"][number];
const event = (people: string[], dates: Partial<AgreedDate>[]): AgreedEvent => ({
  event_invitees: people.map((profile_id) => ({ profile_id })),
  dates: dates.map((d) => ({
    starts_at: "2026-11-27T17:00:00Z",
    ends_at: "2026-11-27T22:00:00Z",
    declined_at: null,
    created_at: "2026-10-01T00:00:00Z",
    chosen_at: null,
    event_responses: [],
    ...d,
  })),
});

Deno.test("an agreed event is busy for those going, at its decided date only (#172)", () => {
  const no = [{ profile_id: "bo" }];
  const vote = event(
    ["anna", "bo", "carl"],
    [
      { starts_at: "2026-11-20T17:00:00Z", event_responses: [{ profile_id: "carl" }] },
      { chosen_at: "2026-10-10T00:00:00Z", event_responses: no },
    ],
  );
  const busy = agreedBusy([vote], from, to);
  const evening = [{ start: "2026-11-27T17:00:00Z", end: "2026-11-27T22:00:00Z" }];
  assertEquals(busy.get("anna"), evening);
  // Bo said no to the date decided: not his to keep free. Carl's was to another.
  assertEquals([busy.has("bo"), busy.get("carl")], [false, evening]);
});

Deno.test("an agreed event outside the search's stretch isn't sent", () => {
  const later = {
    chosen_at: "2026-10-10T00:00:00Z",
    starts_at: "2027-01-05T17:00:00Z",
    ends_at: "2027-01-05T20:00:00Z",
  };
  assertEquals(agreedBusy([event(["anna"], [later])], from, to).size, 0);
});

Deno.test("a weekly event (#94) is busy every week within the window", () => {
  const weekly = {
    ...event(["p1"], [{ starts_at: "2026-10-20T17:00:00Z", ends_at: "2026-10-20T19:00:00Z" }]),
    settings: { repeat: { every: "week", clash: "meet" } },
  };
  const busy = agreedBusy(
    [weekly],
    new Date("2026-10-26T00:00:00Z"),
    new Date("2026-11-09T00:00:00Z"),
  );
  assertEquals(busy.get("p1"), [
    { start: "2026-10-27T18:00:00.000Z", end: "2026-10-27T20:00:00.000Z" },
    { start: "2026-11-03T18:00:00.000Z", end: "2026-11-03T20:00:00.000Z" },
  ]);
});
