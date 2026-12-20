import { assertEquals, assertStringIncludes } from "jsr:@std/assert@1";

import { cleanBuilt, type Test } from "./builtRules.ts";
import {
  BUILT_SCHEMA,
  BUILT_SYSTEM_PROMPT,
  buildBuiltMessage,
  called,
  compare,
  numbered,
  readBuiltRequest,
  type Reading,
  readReading,
  remark,
  settled,
  testsOf,
} from "./builtRulesAi.ts";
import type { PersonalRule } from "./personalRules.ts";
import type { RuleWorld } from "./ruleWorld.ts";

const now = Date.parse("2027-03-28T10:00:00Z");
const world: RuleWorld = {
  me: "me",
  groups: [
    { id: "g-football", name: "Fodbold", memberIds: ["me", "p-mikkel", "p-anna"] },
    { id: "g-family", name: "Familien", memberIds: ["me", "p-ole"] },
  ],
  people: [
    { id: "p-mikkel", name: "Mikkel Holm" },
    { id: "p-anna", name: "Anna" },
    { id: "p-ole", name: "Ole" },
  ],
};

/** A test as the model writes it, every unused field empty. */
const wire = (fact: string, fields: Record<string, unknown> = {}) => ({
  fact,
  not: false,
  list: [],
  who: [],
  from: "",
  to: "",
  number: 0,
  ...fields,
});
const lists = (...all: unknown[][]) => all.map((a) => ({ all: a }));
const answer = (fields: Record<string, unknown>) =>
  JSON.stringify({
    rules: [],
    habits: [],
    windows: [],
    cannot: [],
    question: "",
    once: false,
    ...fields,
  });
const read = (fields: Record<string, unknown>, ids: string[] = []) =>
  readReading("end_turn", answer(fields), world, ids, now)!;
const never = (any: unknown[][], except: unknown[][] = []) => ({
  rules: [{ effect: "never", any: lists(...any), except: lists(...except) }],
});

const friday = wire("weekday", { list: ["5"] });
const FRIDAY: Test = { fact: "weekday", days: [5] };

Deno.test("the schema has no unions and every object is closed", () => {
  const walk = (node: unknown): void => {
    if (!node || typeof node !== "object") return;
    const o = node as Record<string, unknown>;
    assertEquals(o.anyOf ?? o.oneOf, undefined);
    if (o.type === "object") {
      assertEquals(o.additionalProperties, false);
      assertEquals(o.required, Object.keys(o.properties as object));
    }
    Object.values(o).forEach(walk);
  };
  walk(BUILT_SCHEMA);
});

Deno.test("the instructions explain every test the answer may hold", () => {
  const { any } = BUILT_SCHEMA.properties.rules as unknown as { any: never };
  assertEquals(any, undefined);
  const facts = JSON.stringify(BUILT_SCHEMA).match(/"fact":\{"type":"string","enum":(\[[^\]]+\])/)!;
  for (const fact of JSON.parse(facts[1]) as string[]) {
    assertStringIncludes(BUILT_SYSTEM_PROMPT, fact);
  }
});

Deno.test("every test comes out as it is stored, with the group found here", () => {
  const { built, unclear, cannot } = read(
    never(
      [
        [
          wire("group", { who: ["fodboldgruppen"] }),
          friday,
          wire("month", { list: ["4"] }),
          wire("clock", { from: "05:00", to: "17" }),
          wire("weeks", { number: 2, from: "2027-04-09" }),
          wire("dayBeforeHoliday"),
          wire("notice", { number: 3 }),
        ],
      ],
      [
        [friday, wire("nthInMonth", { list: ["1"] })],
        [wire("member", { who: ["Mikkel"] })],
        [wire("groupSize", { from: "5" })],
        [wire("monthDay", { from: "-7", to: "-1" })],
        [wire("yearly", { from: "05-14" }), wire("weeks", { list: ["even"] })],
        [wire("dark"), wire("squeezedDay")],
      ],
    ),
  );
  assertEquals([unclear, cannot], [[], []]);
  assertEquals(built[0].any, [
    [
      { fact: "group", groups: ["g-football"] },
      FRIDAY,
      { fact: "month", months: [4] },
      { fact: "clock", from: "05:00", to: "17:00" },
      { fact: "everyWeeks", every: 2, from: "2027-04-09" },
      { fact: "holiday", when: "before", names: [] },
      { fact: "notice", days: 3 },
    ],
  ]);
  assertEquals(built[0].except, [
    [FRIDAY, { fact: "nth", nth: [1] }],
    [{ fact: "member", people: ["p-mikkel"] }],
    [{ fact: "groupSize", min: 5, max: 20 }],
    [{ fact: "monthDay", from: -7, to: -1 }],
    [
      { fact: "yearly", from: "05-14", to: "05-14" },
      { fact: "parity", odd: false },
    ],
    [{ fact: "dark" }, { fact: "squeezed" }],
  ]);
});

Deno.test("a group or person is found as they are spoken of", () => {
  const groups = ["Fodbold", "Familien", "Brætspil om tirsdagen", "Kollegerne", "Sejlgruppen"].map(
    (name) => ({ name }),
  );
  const find = (said: string) => called(said, groups).map((g) => g.name);
  assertEquals(find("fodbold"), ["Fodbold"]);
  assertEquals(find("fodboldgruppen"), ["Fodbold"]);
  assertEquals(find("familie"), ["Familien"]);
  assertEquals(find("min familie"), ["Familien"]);
  assertEquals(find("brætspil"), ["Brætspil om tirsdagen"]);
  assertEquals(find("kolleger"), ["Kollegerne"]);
  assertEquals(find("sejl"), ["Sejlgruppen"]);
  assertEquals(find("strikkeklubben"), []);
  const people = [{ name: "Anna Holm" }, { name: "Anna Lund" }, { name: "Ann" }];
  assertEquals(
    called("Anna", people).map((p) => p.name),
    ["Anna Holm", "Anna Lund"],
  );
  assertEquals(
    called("Ann", people).map((p) => p.name),
    ["Ann"],
  );
});

Deno.test("a name we don't know is asked about, and its rule waits", () => {
  const reading = read({
    rules: [
      ...never([[wire("group", { who: ["strikkeklubben"] }), friday]]).rules,
      ...never([[friday]]).rules,
    ],
  });
  assertEquals(
    reading.built.map((r) => r.any),
    [[[FRIDAY]]],
  );
  assertEquals(
    remark(reading, "da"),
    'Hvilken gruppe mener du med "strikkeklubben": Fodbold eller Familien?',
  );
  const person = read({
    rules: [{ effect: "prefer", any: lists([wire("member", { who: ["Jens"] })]), except: [] }],
  });
  assertEquals(
    remark(person, "en"),
    'We can\'t find "Jens" in your groups. What are they called in the app?',
  );
});

Deno.test("what can't be a rule is said, never dropped quietly", () => {
  // The model's own words for it, or that our checks refused a rule.
  assertEquals(
    remark(read({ cannot: ["hvis det regner"] }), "da"),
    'Det her kan vi ikke lave en regel om endnu: "hvis det regner".',
  );
  const refused = read(never([[wire("weekday")]]));
  assertEquals(
    [refused.built, remark(refused, "en")],
    [[], "We couldn't make a rule of some of it. Try saying it another way."],
  );
  // Shutting someone out is no rule either.
  assertEquals(read(never([[wire("member", { who: ["Anna"] })]])).built, []);
  assertStringIncludes(remark(read({ once: true }), "da")!, "Tilføj til kalender");
  assertEquals(remark(read({ question: "Hvornår — cirka?" }), "da"), "Hvornår, cirka?");
  assertEquals(remark(read(never([[friday]])), "da"), null);
  // Dates gone by make no rule.
  const past = wire("dates", { from: "2027-01-01", to: "2027-01-05" });
  assertEquals(read(never([[past]])).built, []);
});

Deno.test("an answer that can't be read is none", () => {
  for (const [stop, text] of [
    ["max_tokens", answer({})],
    ["end_turn", "not json"],
    ["end_turn", undefined],
    ["end_turn", "null"],
    ["end_turn", "{}"],
  ] as [string, string | undefined][]) {
    assertEquals(readReading(stop, text, world, [], now), null);
  }
});

Deno.test("readings that do the same are one, however they are written", () => {
  const a = read(never([[]], [[wire("weekday", { list: ["6", "7"] })]]));
  const b = read(never([[wire("weekday", { list: ["1", "2", "3", "4", "5"] })]]));
  const c = read(never([[wire("weekday", { list: ["6", "7"], not: true })]]));
  assertEquals(compare([a, b, c], world, now), { readings: [a], doubt: null });
});

Deno.test(
  "readings that differ are all kept, the most common first, with a time they differ on",
  () => {
    const family = wire("group", { who: ["familien"] });
    const right = () => read(never([[friday]], [[family]]));
    const wrong = read(never([[friday]]));
    const { readings, doubt } = compare([wrong, right(), right()], world, now);
    assertEquals(
      readings.map((r) => r.built[0].except.length),
      [1, 0],
    );
    // Only plans with Familien differ: the first Friday, from nine.
    assertEquals(doubt, { at: "2027-04-02T07:00:00.000Z", group: "Familien" });
    // A group of a size nobody has yet is tried too.
    const sizes = ["6", "7"].map((from) => read(never([[friday, wire("groupSize", { from })]])));
    assertEquals(compare(sizes, world, now).readings.length, 2);
  },
);

Deno.test("a reading that came to nothing is no choice beside one that came to something", () => {
  const nothing = read({ cannot: ["noget"] });
  const rule = read(never([[friday]]));
  assertEquals(compare([nothing, rule, rule], world, now).readings, [rule]);
  // But when most of them say it can't be done, that is the answer.
  assertEquals(compare([nothing, rule, read({ cannot: ["noget"] })], world, now).readings, [
    nothing,
  ]);
});

Deno.test("how firm a habit is goes by the most, and is no question of its own", () => {
  const buffer = (strength: string) =>
    read({
      habits: [{ kind: "buffer", strength, minutes: 30, evening: "", morning: "", max: 0 }],
    });
  const { readings } = compare([buffer("rather"), buffer("never"), buffer("never")], world, now);
  assertEquals(
    readings.map((r) => r.rules.map((rule) => rule.strength)),
    [["never"]],
  );
  // How long it is still is one.
  const longer = read({
    habits: [{ kind: "buffer", strength: "never", minutes: 60, evening: "", morning: "", max: 0 }],
  });
  assertEquals(compare([buffer("never"), longer], world, now).readings.length, 2);
});

Deno.test("what a fixed kind says as well is shown as one", () => {
  const reading = read({
    rules: [
      ...never([[friday]]).rules,
      ...never([[friday, wire("group", { who: ["fodbold"] })]]).rules,
    ],
    habits: [{ kind: "perWeek", strength: "rather", minutes: 0, evening: "", morning: "", max: 2 }],
  });
  const { built, rules } = settled(reading);
  assertEquals([built.length, rules.map((r) => r.kind)], [1, ["dayFree", "perWeek"]]);
});

Deno.test("the proposal goes as tests, its group as a number and never by name", () => {
  const rule = cleanBuilt({
    id: "r",
    effect: "never",
    any: [[{ fact: "group", groups: ["g-football"] }, FRIDAY]],
    except: [[{ fact: "member", people: ["p-mikkel"] }]],
  })!;
  const mornings = { id: "m", kind: "notBefore", strength: "rather", time: "10:00", days: [6, 7] };
  const week = { id: "w", kind: "perWeek", strength: "never", max: 2 };
  const request = readBuiltRequest({
    text: "og ikke lørdag",
    earlier: ["ikke fredag med fodbold"],
    current: { built: [rule], rules: [mornings, week], windows: [] },
  })!;
  const message = buildBuiltMessage(request, "da", now);
  assertStringIncludes(message, "2027-03-28");
  assertStringIncludes(message, '{"fact":"group","who":["#1"]}');
  assertStringIncludes(message, '{"fact":"member","who":["#2"]}');
  assertStringIncludes(message, '"habits":[{"strength":"never","kind":"perWeek","max":2}]');
  assertStringIncludes(message, '{"fact":"clock","from":"05:00","to":"10:00"}');
  for (const secret of ["Fodbold", "Mikkel", "g-football", "p-mikkel"]) {
    assertEquals(message.includes(secret), false, secret);
  }
  // And back: the number is the group it was.
  const ids = numbered(request.built);
  const back = read(never([[wire("group", { who: ["#1"] }), friday]]), ids);
  assertEquals(back.built[0].any[0][0], { fact: "group", groups: ["g-football"] });
  // With nothing on screen there is no proposal to send.
  const first = readBuiltRequest({ text: "ikke fredag", built: true })!;
  assertEquals(buildBuiltMessage(first, "en", now).includes("proposal"), false);
  assertEquals(readBuiltRequest({ text: "  " }), null);
});

Deno.test("a fixed kind as tests is the same rule again", () => {
  for (const kind of [
    { kind: "notBefore", time: "10:00", days: [6, 7] },
    { kind: "notAfter", time: "22:00", days: [1, 2, 3, 4, 5, 6, 7] },
    { kind: "dayFree", days: [7] },
    { kind: "quiet", from: "2027-06-01", to: "2027-06-10", evenings: true },
    { kind: "quiet", from: "2027-06-01", to: "2027-06-10", evenings: false },
  ]) {
    const rule = { id: "x", strength: "never", ...kind } as PersonalRule;
    const built = cleanBuilt({ id: "x", effect: "never", any: [testsOf(rule)], except: [] })!;
    const reading: Reading = { ...read({}), built: [built] };
    assertEquals(settled(reading).rules, [rule]);
  }
  assertEquals(testsOf({ id: "x", strength: "never", kind: "perWeek", max: 2 }), null);
});
