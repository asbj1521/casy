import { describe, expect, test } from "vitest";

import type { EventAsk } from "@/api/events";
import { askedEvent, askedPeople, canBeAsked } from "@/lib/eventAsks";

const member = (id: string) => ({ profileId: id, name: id.toUpperCase() });
const group = ["a", "b", "c", "d"].map(member);
const invitee = (id: string) => ({ ...member(id), isYou: false, response: null });

describe("asking someone to an event whose date is set", () => {
  test("only those neither on it nor asked already", () => {
    const event = { invitees: [invitee("a")], asked: [{ profileId: "b", no: true }] };
    expect(canBeAsked(event, group).map((m) => m.profileId)).toEqual(["c", "d"]);
    expect(canBeAsked({ invitees: [invitee("a")] }, group)).toHaveLength(3);
  });

  test("those asked are shown with a no or nothing yet, and nobody who has left the group", () => {
    const asked = [
      { profileId: "b", no: true },
      { profileId: "c", no: false },
      { profileId: "gone", no: false },
    ];
    expect(askedPeople({ asked }, group).map((p) => [p.name, p.response])).toEqual([
      ["B", "declined"],
      ["C", null],
    ]);
  });

  test("its screen is the event's own, with everyone going and nobody running it", () => {
    const ask: EventAsk = {
      id: "e",
      group: { id: "g", name: "Holdet" },
      title: "Middag",
      place: "Valby",
      note: null,
      settings: { kind: "single", durationMinutes: 120, startHour: 19 },
      start: "2026-10-16T17:00:00.000Z",
      end: "2026-10-16T19:00:00.000Z",
      askedBy: "Sara",
      people: [{ ...member("a"), avatarUrl: null }],
    };
    const event = askedEvent(ask);
    expect(event.currentDate).toMatchObject({ start: ask.start, end: ask.end });
    expect(event.invitees[0].response).toBe("accepted");
    expect(event.createdBy).toMatchObject({ isYou: false });
    expect(event.createdBy.gone).toBeUndefined();
  });
});
