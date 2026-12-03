import { assertEquals } from "jsr:@std/assert@1";

import { agreedBusy, type AgreedInvite } from "./agreedBusy.ts";

const from = new Date("2026-10-01T00:00:00Z");
const to = new Date("2026-12-01T00:00:00Z");

function invite(
  profile: string,
  dates: Partial<AgreedInvite["event_proposals"]["event_proposal_dates"][number]>[],
): AgreedInvite {
  return {
    profile_id: profile,
    event_proposals: {
      event_proposal_dates: dates.map((d, i) => ({
        id: `d${i}`,
        starts_at: "2026-11-27T17:00:00Z",
        ends_at: "2026-11-27T22:00:00Z",
        declined_at: null,
        created_at: "2026-10-01T00:00:00Z",
        chosen_at: null,
        ...d,
      })),
    },
  };
}

Deno.test("an agreed event is busy for those going, at its decided date only (#172)", () => {
  const vote = [{ starts_at: "2026-11-20T17:00:00Z" }, { chosen_at: "2026-10-10T00:00:00Z" }];
  const busy = agreedBusy([invite("anna", vote), invite("bo", vote)], new Set(["d1:bo"]), from, to);
  assertEquals(busy.get("anna"), [{ start: "2026-11-27T17:00:00Z", end: "2026-11-27T22:00:00Z" }]);
  // Bo said no to the date decided: not his to keep free.
  assertEquals(busy.has("bo"), false);
});

Deno.test("an agreed event outside the search's stretch isn't sent", () => {
  const later = [
    {
      chosen_at: "2026-10-10T00:00:00Z",
      starts_at: "2027-01-05T17:00:00Z",
      ends_at: "2027-01-05T20:00:00Z",
    },
  ];
  assertEquals(agreedBusy([invite("anna", later)], new Set(), from, to).size, 0);
});

Deno.test("a weekly event (#94) is busy every week within the window", () => {
  const invite = {
    profile_id: "p1",
    event_proposals: {
      settings: { repeat: { every: "week", clash: "meet" } },
      event_proposal_dates: [
        {
          id: "d1",
          starts_at: "2026-10-20T17:00:00.000Z",
          ends_at: "2026-10-20T19:00:00.000Z",
          declined_at: null,
          created_at: "2026-10-01T00:00:00.000Z",
          chosen_at: "2026-10-02T00:00:00.000Z",
        },
      ],
    },
  };
  const busy = agreedBusy(
    [invite],
    new Set(),
    new Date("2026-10-26T00:00:00Z"),
    new Date("2026-11-09T00:00:00Z"),
  );
  assertEquals(busy.get("p1"), [
    { start: "2026-10-27T18:00:00.000Z", end: "2026-10-27T20:00:00.000Z" },
    { start: "2026-11-03T18:00:00.000Z", end: "2026-11-03T20:00:00.000Z" },
  ]);
});
