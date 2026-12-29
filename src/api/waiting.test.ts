import { describe, expect, it } from "vitest";

import { type EventResponse, needsYourAnswer, type SuggestedEvent } from "@/api/events";

// The server counts the number on the app's icon by the same rule (#345,
// supabase/functions/events/waiting.ts), and runs the same cases.
import casesJson from "../../supabase/testdata/waitingCases.json?raw";

const { now, cases } = JSON.parse(casesJson) as {
  now: string;
  cases: {
    name: string;
    status: SuggestedEvent["status"];
    mode: SuggestedEvent["mode"];
    dates: { start: string; mine: EventResponse | null }[];
    waits: boolean;
  }[];
};

describe("a vote waiting for your answer, as the server counts it", () => {
  it.each(cases)("$name", ({ status, mode, dates, waits }) => {
    const event = {
      status,
      mode,
      invitees: [
        { profileId: "me", name: "Mia", isYou: true, response: null },
        { profileId: "bo", name: "Bo", isYou: false, response: null },
      ],
      candidates: dates.map((d, i) => ({
        id: `d${i}`,
        start: d.start,
        end: d.start,
        answers: { bo: "accepted", ...(d.mine ? { me: d.mine } : {}) },
      })),
    } as unknown as SuggestedEvent;
    expect(needsYourAnswer(event, Date.parse(now))).toBe(waits);
  });
});
