import { assertEquals } from "jsr:@std/assert@1";

import { during, judge, somethingNew, type Span } from "./clashes.ts";

const at = (clock: string) => Date.parse(`2027-01-15T${clock}:00Z`);
const span = (from: string, to: string): Span => [at(from), at(to)];
const block = (from: string, to: string) => ({
  start: new Date(at(from)).toISOString(),
  end: new Date(at(to)).toISOString(),
});
const dinner = span("18:00", "22:00");

Deno.test("only the time during the event is looked at, joined where it meets", () => {
  assertEquals(
    during(dinner, [block("21:00", "23:00"), block("08:00", "16:00"), block("17:00", "19:00")]),
    [span("18:00", "19:00"), span("21:00", "22:00")],
  );
  assertEquals(during(dinner, [block("18:00", "19:00"), block("19:00", "20:00")]), [
    span("18:00", "20:00"),
  ]);
});

Deno.test(
  "what was there when the date was set is nothing new, moved a little or shorter either",
  () => {
    const before = [span("18:00", "19:00")];
    assertEquals(somethingNew([span("18:00", "19:00")], before), false);
    assertEquals(somethingNew([span("18:30", "19:10")], before), false);
    assertEquals(somethingNew([], before), false);
    assertEquals(somethingNew([span("18:00", "19:30")], before), true);
    assertEquals(somethingNew([span("20:00", "21:00")], before), true);
  },
);

Deno.test("remembered without a word until every calendar has been read, then told once", () => {
  const now = [span("20:00", "21:00")];
  assertEquals(judge(now, null, false), { do: "remember", settled: false });
  assertEquals(judge(now, { seen: [], settled: false, told: false }, true), {
    do: "remember",
    settled: true,
  });
  assertEquals(judge(now, { seen: now, settled: true, told: false }, true), null);
  assertEquals(judge(now, { seen: [], settled: true, told: false }, true), { do: "tell" });
  // Told: only whether it is still there.
  assertEquals(judge(now, { seen: [], settled: true, told: true }, true), {
    do: "mark",
    clashing: true,
  });
  assertEquals(judge([], { seen: [], settled: true, told: true }, true), {
    do: "mark",
    clashing: false,
  });
});
