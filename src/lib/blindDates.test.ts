import { describe, expect, test } from "vitest";

import type { BlindDate } from "@/api/blindDates";
import type { SuggestedEvent } from "@/api/events";
import { blindHome, blindHour, blindRingPath } from "@/lib/blindDates";
import { APP_TIME_ZONE, wallTime } from "@/lib/zone";

const NOW = Date.parse("2026-10-07T08:00:00.000Z");
const day = (d: number) => wallTime(2026, 9, d, 0, APP_TIME_ZONE);

const blind = (id: string, d: number, extra: Partial<BlindDate> = {}): BlindDate => ({
  id,
  group: { id: "g", name: "Fredagsbar", pictureUrl: null },
  start: new Date(wallTime(2026, 9, d, 17, APP_TIME_ZONE)).toISOString(),
  end: new Date(wallTime(2026, 9, d, 22, APP_TIME_ZONE)).toISOString(),
  state: "asking",
  answered: false,
  people: ["a", "b", "c"].map((p) => ({ profileId: p, name: p, isYou: p === "c" })),
  ...extra,
});

/** One you are on: an event of yours. */
const mine = (d: number, status = "scheduled") =>
  ({
    blind: { id: "x", named: false },
    status,
    currentDate: blind("x", d),
  }) as unknown as SuggestedEvent;

describe("blindHome", () => {
  test("asks about the soonest you haven't answered, each day a line for everyone asked", () => {
    const home = blindHome(
      [blind("later", 16), blind("sooner", 9), blind("done", 8, { answered: true })],
      [],
      NOW,
    );
    expect(home.unanswered?.id).toBe("sooner");
    expect(home.marks.get(day(9))).toEqual({ lines: 3, closed: false, knocks: true });
    // Answered: the ring stays, still.
    expect(home.marks.get(day(8))).toEqual({ lines: 3, closed: false, knocks: false });
    expect(home.onDay.get(day(8))?.id).toBe("done");
  });

  test("one that is on has a whole ring, whether you are on it or not", () => {
    const home = blindHome([blind("on", 9, { state: "on", going: 2 })], [mine(10)], NOW);
    expect(home.joinable.map((b) => b.id)).toEqual(["on"]);
    expect(home.marks.get(day(9))?.closed).toBe(true);
    expect(home.marks.get(day(10))?.closed).toBe(true);
    // Yours is an event: its day opens as any other.
    expect(home.onDay.has(day(10))).toBe(false);
    expect(home.unanswered).toBeNull();
  });

  test("what a day opens is the unanswered question, over all else on it", () => {
    const home = blindHome(
      [blind("open", 9), blind("answered", 9, { answered: true }), blind("on", 9, { state: "on" })],
      [mine(9)],
      NOW,
    );
    expect(home.onDay.get(day(9))?.id).toBe("open");
    expect(home.marks.get(day(9))?.knocks).toBe(true);
  });

  test("nothing of one that has begun, or was called off", () => {
    const home = blindHome([blind("past", 6)], [mine(9, "cancelled"), mine(5)], NOW);
    expect([home.unanswered, home.marks.size, home.onDay.size]).toEqual([null, 0, 0]);
  });
});

test("the hour is Danish time's", () => {
  expect(blindHour(blind("a", 9))).toBe(17);
});

test("the ring has a line for each, twelve at most, and closes", () => {
  const arcs = (lines: number, closed = false) =>
    blindRingPath({ lines, closed, knocks: false }, 32, 2.2).match(/A/g)?.length;
  expect([arcs(3), arcs(5), arcs(40), arcs(1)]).toEqual([3, 5, 12, 2]);
  expect(arcs(3, true)).toBe(2);
});
