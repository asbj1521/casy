import { assert, assertEquals, assertStringIncludes } from "jsr:@std/assert@1";

import { cleanBuilt, type Test } from "./builtRules.ts";
import {
  BUILT_SCHEMA,
  BUILT_SYSTEM_PROMPT,
  buildBuiltMessage,
  marked,
  called,
  compare,
  numbered,
  readBuiltRequest,
  type Reading,
  readReading,
  remark,
  stateCalled,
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
  states: [],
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
/** `states` are told as entries of their own effect among the rules. */
const answer = ({ states, rules, ...fields }: Record<string, unknown>) =>
  JSON.stringify({
    rules: [
      ...((states ?? []) as { name: string; days: unknown }[]).map((s) => ({
        effect: "state",
        name: s.name,
        any: s.days,
        except: [],
      })),
      ...((rules ?? []) as unknown[]),
    ],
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

const only = (...unless: unknown[]) => never([[]], [unless]);
const KIDS = { name: "Børnene er her", days: lists([wire("weeks", { list: ["even"] })]) };
const kidsHere = wire("state", { who: ["Børnene er her"] });

Deno.test("who is coming is found here, and a rule against someone is said so", () => {
  const { built } = read(only(wire("coming", { who: ["Mikkel"] })));
  assertEquals(built[0].except, [[{ fact: "coming", people: ["p-mikkel"], all: false }]]);
  const count = read(never([[wire("comingCount", { to: "3" })]])).built[0];
  assertEquals(count.any, [[{ fact: "comingCount", min: 1, max: 3 }]]);
  const of = read(only(wire("comingCount", { who: ["Mikkel", "Anna", "Ole"], from: "2" })))
    .built[0];
  assertEquals(of.except, [
    [{ fact: "comingCount", min: 2, max: 3, of: ["p-anna", "p-mikkel", "p-ole"] }],
  ]);
  const against = read(never([[wire("coming", { who: ["Mikkel"] })]]));
  // Told of it, and only they (#296); an app that can't tell gets no rule.
  assertEquals([against.built.map((r) => r.effect), against.against], [["tell"], "told"]);
  const old = readReading(
    "end_turn",
    answer(never([[wire("coming", { who: ["Mikkel"] })]])),
    world,
    [],
    now,
    {
      states: [],
      knowsStates: true,
      knowsNamed: true,
      knowsAsks: false,
      knowsWeather: false,
      knowsTravel: false,
      knowsSchool: false,
      knowsCan: true,
      knowsSet: true,
      knowsNudge: true,
      knowsYes: true,
    },
  )!;
  assertEquals([old.built, old.against], [[], "left"]);
  assertStringIncludes(remark(against, "da")!, "bestemt person");
  const nobody = read(only(wire("coming", { who: ["Jonas"] })));
  assertEquals([nobody.built.length, nobody.unclear[0].said], [0, "Jonas"]);
});

Deno.test("a state told is found by its name, with its days", () => {
  const { states, built, cannot } = read({ ...never([[kidsHere]]), states: [KIDS] });
  assertEquals(cannot, []);
  assertEquals(states[0].when, [[{ fact: "parity", odd: false }]]);
  assertEquals(built[0].any, [[{ fact: "state", state: states[0].id }]]);
  const reading = read({ ...never([[kidsHere]]), states: [{ ...KIDS, days: [] }] });
  assertEquals(remark(reading, "da"), 'Hvilke dage gælder "Børnene er her"?');
  assertEquals(remark(read({ states: [KIDS] }), "da"), null);
});

Deno.test("a state already kept is used as it is, and only new days change it", () => {
  const kept = {
    id: "s-kids",
    name: "Børnene er her",
    when: [[{ fact: "parity" as const, odd: true }]],
  };
  const knows = { ...world, states: [kept] };
  const again = (states: unknown[]) =>
    readReading("end_turn", answer({ ...never([[kidsHere]]), states }), knows, [], now)!;
  const same = again([{ name: "børnene er her", days: [] }]);
  assertEquals([same.states, same.built[0].any], [[], [[{ fact: "state", state: "s-kids" }]]]);
  assertEquals(again([]).built[0].any, [[{ fact: "state", state: "s-kids" }]]);
  assertEquals(again([KIDS]).states, [{ ...kept, when: [[{ fact: "parity", odd: false }]] }]);
});

Deno.test("an app from before states gets none of them", () => {
  const old = readReading(
    "end_turn",
    answer({ ...never([[kidsHere]]), states: [KIDS] }),
    world,
    [],
    now,
    {
      states: [],
      knowsStates: false,
      knowsNamed: false,
      knowsAsks: false,
      knowsWeather: false,
      knowsTravel: false,
      knowsSchool: false,
      knowsCan: true,
      knowsSet: true,
      knowsNudge: true,
      knowsYes: true,
    },
  )!;
  assertEquals([old.states, old.built, old.cannot], [[], [], ["Børnene er her"]]);
});

Deno.test(
  "readings are told apart by who comes and by what a state is, not what it is called",
  () => {
    const same = (a: Reading, b: Reading) => compare([a, b], world, now).readings.length === 1;
    const mikkel = wire("coming", { who: ["Mikkel"] });
    assertEquals(same(read(only(mikkel)), read(never([[{ ...mikkel, not: true }]]))), true);
    assertEquals(same(read(only(mikkel)), read(only(wire("coming", { who: ["Anna"] })))), false);
    assertEquals(same(read(only(mikkel)), read(only(wire("member", { who: ["Mikkel"] })))), false);
    const both = (list: string[]) => read(only(wire("coming", { who: ["Mikkel", "Anna"], list })));
    assertEquals(same(both([]), both(["all"])), false);
    const four = wire("comingCount", { from: "4" });
    assertEquals(same(read(only(four)), read(only(wire("groupSize", { from: "4" })))), false);
    assertEquals(same(read(only(four)), read(only(wire("comingCount", { from: "5" })))), false);

    const state = (name: string, days: unknown[], not = false) =>
      read({ ...never([[wire("state", { who: [name], not })]]), states: [{ name, days }] });
    assertEquals(same(state("Børnene er her", KIDS.days), state("Har børn", KIDS.days)), true);
    assertEquals(same(state("Eksamen", []), state("Eksamensperiode", [])), true);
    assertEquals(
      same(state("Eksamen", []), state("Eksamen", [], true)),
      false,
      "in it, or out of it",
    );
    assertEquals(same(state("Eksamen", []), state("Eksamen", KIDS.days)), false);
  },
);

Deno.test("only the states on screen go to the AI, never the kept ones", () => {
  const id = "s-1";
  const request = readBuiltRequest({
    text: "og i marts",
    built: true,
    states: true,
    current: {
      rules: [],
      windows: [],
      built: [{ id: "r", effect: "never", any: [[{ fact: "state", state: id }]], except: [] }],
      states: [{ id, name: "Eksamen", when: [] }],
    },
  })!;
  const message = buildBuiltMessage(request, "da", now);
  assertStringIncludes(message, '{"effect":"state","name":"Eksamen","any":[],"except":[]}');
  assertStringIncludes(message, '"fact":"state","who":["Eksamen"]');
  assertEquals(message.includes(id), false);
});

Deno.test("a kept state is known by what it is about, in other words too", () => {
  const state = (name: string) => ({ id: name, name, when: [] });
  const kept = ["Børnene er her", "Eksamen", "Dårligt knæ", "Kæresten er på barsel"].map(state);
  const found = (said: string) => stateCalled(said, kept)?.name;
  for (const said of [
    "Børnene er hos mig",
    "Ungerne er her",
    "Jeg har børnene",
    "My kids are here",
  ])
    assertEquals(found(said), "Børnene er her", said);
  assertEquals(found("Eksamensperiode"), "Eksamen");
  assertEquals(found("Knæet er dårligt"), "Dårligt knæ");
  assertEquals(found("Kæreste på barsel"), "Kæresten er på barsel");
  for (const said of [
    "Børnene er hos deres mor",
    "Børnene er her ikke",
    "Børnene er på lejr",
    "Børnebørnene er her",
    "Dårlig ryg",
    "Kæresten er væk",
    "Er her",
  ])
    assertEquals(found(said), undefined, said);
  assertEquals(stateCalled("Ungerne", [state("Børnene er her"), state("Mine børn")]), undefined);
});

Deno.test("more dates for a kept state are added, and others take their place", () => {
  const dates = (from: string, to: string) => ({ fact: "dates" as const, from, to });
  const [past, april, june] = [
    dates("2020-01-01", "2020-01-05"),
    dates("2027-04-10", "2027-04-20"),
    dates("2027-06-01", "2027-06-10"),
  ];
  const exam = { id: "exam", name: "Eksamen", when: [[past], [april]] };
  const told = (from: string, to: string, onScreen: (typeof exam)[] = []) =>
    readReading(
      "end_turn",
      answer({ states: [{ name: "Eksamen", days: [{ all: [wire("dates", { from, to })] }] }] }),
      { ...world, states: [exam] },
      [],
      now,
      {
        states: onScreen,
        knowsStates: true,
        knowsNamed: true,
        knowsAsks: true,
        knowsWeather: true,
        knowsTravel: true,
        knowsSchool: true,
        knowsCan: true,
        knowsSet: true,
        knowsNudge: true,
        knowsYes: true,
      },
    )!.states.map((s) => s.when);
  assertEquals(told(june.from, june.to), [[[april], [june]]]);
  const moved = dates("2027-04-12", "2027-04-22");
  assertEquals(told(moved.from, moved.to), [[[moved]]], "moved");
  assertEquals(told(june.from, june.to, [exam]), [[[june]]], "on screen the answer is all of it");
});

Deno.test(
  "a named thing in the calendar is read, and refused for an app that can't look for it",
  () => {
    const night = wire("named", {
      list: ["shift"],
      from: "after",
      to: "night",
      number: 1,
    });
    const said = answer(never([[night]]));
    const reading = readReading("end_turn", said, world, [], now)!;
    assertEquals(reading.built[0].any, [
      [{ fact: "named", kinds: ["shift"], words: [], night: true, when: "after", days: 1 }],
    ]);
    const old = readReading("end_turn", said, world, [], now, {
      states: [],
      knowsStates: true,
      knowsNamed: false,
      knowsAsks: false,
      knowsWeather: false,
      knowsTravel: false,
      knowsSchool: false,
      knowsCan: true,
      knowsSet: true,
      knowsNudge: true,
      knowsYes: true,
    })!;
    assertEquals([old.built.length, old.cannot.length], [0, 1]);
  },
);

Deno.test("what the plan is comes out as it is stored, and goes back the same way", () => {
  const cases: [ReturnType<typeof wire>, Test][] = [
    [
      wire("event", { list: ["dinner"], who: ["Gratis"] }),
      { fact: "event", is: ["dinner"], words: ["gratis"] },
    ],
    [wire("place", { who: ["København"] }), { fact: "place", places: ["københavn"] }],
    [wire("length", { from: "181" }), { fact: "length", min: 181, max: 43200 }],
    [wire("travel", { from: "41" }), { fact: "travel", min: 41, max: 1440 }],
    [wire("travel", { list: ["bike"], to: "20" }), { fact: "travel", min: 0, max: 20, by: "bike" }],
    [wire("repeats"), { fact: "repeats" }],
  ];
  for (const [sent, stored] of cases) {
    const { built } = read(never([[friday, sent]]));
    assertEquals(built[0].any, [[FRIDAY, stored]]);
    const request = readBuiltRequest({ text: "x", current: { rules: [], built } })!;
    const message = buildBuiltMessage(request, "da", now);
    const proposal = JSON.parse(/The proposal so far: (.*)/.exec(message)![1]);
    const back = { ...wire(sent.fact as string), ...proposal.rules[0].any[0].all[1] };
    assertEquals(read({ rules: [{ ...never([[friday, back]]).rules[0] }] }).built[0].any, [
      [FRIDAY, stored],
    ]);
  }
  const by = read(never([[friday]], [[wire("by", { who: ["Mikkel"] })]]));
  assertEquals(by.built[0].except, [[{ fact: "by", people: ["p-mikkel"] }]]);
  assertEquals(read(never([[wire("by", { who: ["Mikkel"] })]])).against, "told");
});

Deno.test("a question only they can answer is kept as one, and goes back the same way", () => {
  const { built } = read(never([[]], [[wire("ask", { who: ["har du fået løn"] })]]));
  assertEquals(built[0].except, [[{ fact: "answer", question: "Har du fået løn?" }]]);
  const request = readBuiltRequest({ text: "x", current: { rules: [], built } })!;
  const message = buildBuiltMessage(request, "da", now);
  const proposal = JSON.parse(/The proposal so far: (.*)/.exec(message)![1]);
  assertEquals(proposal.rules[0].except[0].all[0], { fact: "ask", who: ["Har du fået løn?"] });
});

Deno.test("the same question in other words is no doubt; the opposite of it is", () => {
  const paid = (question: string, not = false) =>
    read(never([[]], [[wire("ask", { who: [question], not })]]));
  const [a, b] = [paid("Har du fået løn?"), paid("Er din løn kommet?")];
  assertEquals(compare([a, b], world, now).readings.length, 1);
  const { readings, doubt } = compare([a, paid("Har du fået løn?", true)], world, now);
  assertEquals([readings.length, doubt !== null], [2, true]);
});

Deno.test("an activity is the group called that, and else what the plan is", () => {
  const padel = read(never([[friday, wire("group", { who: ["padel"] })]]));
  assertEquals(padel.built[0].any, [[FRIDAY, { fact: "event", is: [], words: ["padel"] }]]);
  const football = read(never([[friday, wire("group", { who: ["fodbold"] })]]));
  assertEquals(football.built[0].any[0][1], { fact: "group", groups: ["g-football"] });
  // Said in English of a Danish name, we ask.
  assertEquals(read(never([[friday, wire("group", { who: ["football"] })]])).unclear.length, 1);
});

Deno.test("readings that take different plans are told apart", () => {
  const dinner = read(never([[wire("event", { list: ["dinner"] })]]));
  const lunch = read(never([[wire("event", { list: ["lunch"] })]]));
  const long = read(never([[wire("length", { from: "181" })]]));
  const longer = read(never([[wire("length", { from: "241" })]]));
  assertEquals(compare([dinner, dinner, lunch], world, now).readings.length, 2);
  assertEquals(compare([long, longer], world, now).readings.length, 2);
  assertEquals(compare([dinner, structuredClone(dinner)], world, now).readings.length, 1);
});

Deno.test("how long or how far is told apart beside what else the plan is (#332)", () => {
  const than = (fact: string, from: string) =>
    read(never([[wire("event", { list: ["dinner"] }), wire(fact, { from })]]));
  for (const [a, b] of [
    [than("length", "181"), than("length", "241")],
    [than("travel", "31"), than("travel", "61")],
  ]) {
    assertEquals(compare([a, a, b], world, now).readings.length, 2);
    assertEquals(compare([a, structuredClone(a), a], world, now).readings.length, 1);
  }
});

Deno.test(
  "the slowest kind of rule is compared well within the server's two seconds (#332)",
  () => {
    const rule = () =>
      read(
        never([[friday]], [[wire("travel", { to: "30" }), wire("workDay", { list: ["work"] })]]),
      );
    const others = ["Løb", "Padel", "Bogklub", "Kollegaer"].map((name, i) => ({
      id: `g-${i}`,
      name,
      memberIds: ["me", "p-anna"],
    }));
    const six = { ...world, groups: [...world.groups, ...others] };
    const began = performance.now();
    assertEquals(compare([rule(), rule(), rule()], six, now).readings.length, 1);
    const took = performance.now() - began;
    // About 0.1 s on a Mac, and 2.6 s before each kind of situation was worked out once.
    assert(took < 1000, `took ${Math.round(took)} ms`);
  },
);

Deno.test("a work day that doesn't say which is work or school", () => {
  assertEquals(read(never([[wire("workDay")]])).built[0].any, [
    [{ fact: "workDay", kinds: ["work", "school"] }],
  ]);
});

Deno.test("the weather is read, told apart, and left out for an app without a town", () => {
  const rain = never([[wire("sky", { list: ["rain", "snow"] })]]);
  const reading = read(rain);
  assertEquals(reading.built[0].any, [[{ fact: "sky", is: ["rain", "snow"] }]]);
  const warm = (from: string) => read(never([[]], [[wire("temperature", { from })]]));
  assertEquals(warm("20").built[0].except, [[{ fact: "temperature", min: 20, max: 50 }]]);
  assertEquals(compare([warm("20"), warm("20")], world, now).readings.length, 1);
  assertEquals(compare([warm("20"), warm("21")], world, now).readings.length, 2);
  // "No swimming under 20" is "only from 20", however it is put.
  const under = read(never([[wire("temperature", { to: "19" })]]));
  assertEquals(compare([warm("20"), under], world, now).readings.length, 1);
  const windy = read(never([[wire("wind", { from: "10" })]]));
  assertEquals(compare([windy, reading], world, now).readings.length, 2);
  const old = readReading("end_turn", answer(rain), world, [], now, {
    states: [],
    knowsStates: true,
    knowsNamed: true,
    knowsAsks: true,
    knowsWeather: false,
    knowsTravel: false,
    knowsSchool: false,
    knowsCan: true,
    knowsSet: true,
    knowsNudge: true,
    knowsYes: true,
  })!;
  assertEquals([old.built, old.cannot], [[], [""]]);
});

Deno.test(
  "how long it takes to get there is told apart, and left out for an app without it",
  () => {
    const far = (from: string, list: string[] = []) => never([[wire("travel", { from, list })]]);
    const trial = (...said: ReturnType<typeof far>[]) =>
      compare(
        said.map((s) => read(s)),
        world,
        now,
      ).readings.length;
    assertEquals(trial(far("41"), far("41")), 1);
    assertEquals(trial(far("41"), far("40")), 2);
    assertEquals(trial(far("41"), far("41", ["bike"])), 2);
    // "Only up to 40" is "never over 40", however it is put.
    assertEquals(trial(far("41"), never([[]], [[wire("travel", { to: "40" })]])), 1);
    const request = readBuiltRequest({ text: "x", weather: true })!;
    const old = readReading("end_turn", answer(far("41")), world, [], now, request)!;
    assertEquals([old.built, old.cannot], [[], [""]]);
  },
);

Deno.test("school holidays are read, told apart, and left out for an app without the week", () => {
  const said = (fields: Partial<Parameters<typeof wire>[1]>) =>
    never([[wire("schoolHoliday", fields)]]);
  const winter = said({ list: ["winter"] });
  assertEquals(read(winter).built[0].any, [
    [{ fact: "schoolHoliday", when: "on", days: 0, names: ["winter"] }],
  ]);
  const before = read(said({ list: ["summer"], from: "before", number: 7 }));
  assertEquals(before.built[0].any, [
    [{ fact: "schoolHoliday", when: "before", days: 7, names: ["summer"] }],
  ]);
  // Told apart before any week is picked too.
  assertEquals(
    compare([read(winter), read(said({ list: ["autumn"] }))], world, now).readings.length,
    2,
  );
  const old = readReading("end_turn", answer(winter), world, [], now, {
    states: [],
    knowsStates: true,
    knowsNamed: true,
    knowsAsks: true,
    knowsWeather: true,
    knowsTravel: true,
    knowsSchool: false,
    knowsCan: true,
    knowsSet: true,
    knowsNudge: true,
    knowsYes: true,
  })!;
  assertEquals([old.built, old.cannot], [[], [""]]);
});

Deno.test("who comes and the weather are tried together", () => {
  const sunny = wire("sky", { list: ["sunny"] });
  const coming = wire("coming", { who: ["Mikkel"] });
  const one = read(never([[sunny]], [[coming]]));
  const other = read(never([[sunny]]));
  assertEquals(compare([one, other], world, now).readings.length, 2);
});

Deno.test("the AI's small slips are read for what they say, and never guessed at", () => {
  const nine = wire("clock", { from: "21:00", to: "05:00" });
  const ask = read({ rules: [{ effect: "ask", any: lists([nine]), except: lists([]) }] });
  assertEquals([ask.built.length, ask.built[0].except], [1, []]);
  assertEquals(read(never([[nine]], [[]])).built.length, 1);
  assertEquals(read(never([[wire("weekday", { number: 5 })]])).built[0].any, [[FRIDAY]]);
  assertEquals(read(never([[wire("weekday")]])).built, []);
  // Of an "only" it may be the rule turned round.
  const flags = {
    knowsStates: true,
    knowsNamed: true,
    knowsAsks: true,
    knowsWeather: true,
    knowsTravel: true,
    knowsSchool: true,
    knowsCan: true,
    knowsSet: true,
    knowsNudge: true,
    knowsYes: true,
  };
  const only = { states: [], ...flags, text: "Kun efter ni" };
  const turned = readReading("end_turn", answer(never([[nine]], [[]])), world, [], now, only)!;
  assertEquals(turned.built, []);
  const sail = read(never([[wire("event", { list: ["sailing", "sport"] })]]));
  assertEquals(sail.built[0].any, [[{ fact: "event", is: ["sport"], words: ["sailing"] }]]);
  assertEquals(read(never([[wire("already", { list: ["plans"], number: 1 })]])).built, []);
  const days = read(never([[wire("weekday", { from: "1", to: "5" }), nine]]));
  assertEquals(days.built[0].any[0][0], { fact: "weekday", days: [1, 2, 3, 4, 5] });
  assertEquals(read(never([[wire("weekday")]])).built, []);
});

Deno.test("the same thing in other words is no doubt, two things are", () => {
  const plan = (...who: string[]) => read(never([[wire("event", { who })]]));
  assertEquals(compare([plan("grille"), plan("barbecue")], world, now).readings.length, 1);
  assertEquals(compare([plan("gratis"), plan("gratis", "udenfor")], world, now).readings.length, 2);
  const only = read(never([[]], [[wire("event", { who: ["gratis"] })]]));
  assertEquals(compare([only, plan("koster penge")], world, now).readings.length, 2);
});

Deno.test("their groups go to the AI as numbers, where the words name one for certain", () => {
  const theirs = {
    groups: [
      ...world.groups,
      { id: "g-odd", name: "Ikke Almene Ha'ere", memberIds: ["me"] },
      { id: "g-sail", name: "Sejl Holdet", memberIds: ["me"] },
      { id: "g-sail2", name: "Sejl Klubben", memberIds: ["me"] },
    ],
  };
  const mark = (text: string, extra: Record<string, unknown> = {}) =>
    marked(readBuiltRequest({ text, built: true, ...extra })!, theirs);
  const odd = mark("jeg vil ikke mødes med ikke almene i vinterferien");
  assertEquals(odd.request.text, "jeg vil ikke mødes med #1 i vinterferien");
  assertEquals(odd.ids, ["g-odd"]);
  // The whole name, a word with the ending it is spoken with, and both at once.
  const both = mark("Ikke Almene Ha'ere og fodbolden, ikke familien om mandagen");
  assertEquals(both.request.text, "#1 og #2, ikke #3 om mandagen");
  assertEquals(both.ids, ["g-odd", "g-football", "g-family"]);
  // One word of a longer name is no name, and words that fit two groups are asked about.
  assertEquals(mark("ikke om mandagen").request.text, "ikke om mandagen");
  assertEquals(mark("ikke sejl om mandagen").request.text, "ikke sejl om mandagen");
  assertEquals(mark("ikke sejl klubben om mandagen").request.text, "ikke #1 om mandagen");
  // What they wrote before, and our question, the same way, with the numbers of the proposal first.
  const answered = mark("min gruppe", {
    earlier: ["ikke med ikke almene"],
    asked: 'Hvem er "ikke almene": en gruppe eller en person?',
    current: {
      rules: [],
      built: [
        {
          id: "r",
          effect: "never",
          any: [[{ fact: "group", groups: ["g-football"] }]],
          except: [],
        },
      ],
    },
  });
  assertEquals(answered.request.earlier, ["ikke med #2"]);
  assertEquals(answered.request.asked, 'Hvem er "#2": en gruppe eller en person?');
  assertEquals(answered.ids, ["g-football", "g-odd"]);
  const message = buildBuiltMessage(
    answered.request,
    "da",
    now,
    answered.ids,
    new Set(["g-football", "g-odd"]),
  );
  assertEquals(message.includes("#1 is one of their groups, #2 is one of their groups"), true);
  assertEquals(message.includes("What we asked them, which they answer now"), true);
  assertEquals(message.includes("Almene"), false);
});

Deno.test("a group's number is never a person, nor a person's a group", () => {
  const ids = ["g-football", "p-anna"];
  const reading = (fact: string, who: string) =>
    readReading("end_turn", answer(never([[wire(fact, { who: [who] })]])), world, ids, now);
  assertEquals(reading("group", "#1")!.built[0].any, [[{ fact: "group", groups: ["g-football"] }]]);
  assertEquals(reading("coming", "#1")!.built, []);
  assertEquals(reading("group", "#2")!.built, []);
});

Deno.test("a question says who, never the number a group went to the AI as", () => {
  const asked = readReading(
    "end_turn",
    answer({ rules: [], question: "Hvad mener du med, at koret viger for #1?" }),
    world,
    ["g-family"],
    now,
  )!;
  assertEquals(remark(asked, "da"), "Hvad mener du med, at koret viger for Familien?");
});

Deno.test("a rule that frees time is only for an app that can show it (#299)", () => {
  const gym = wire("named", { who: ["Gym"], from: "during" });
  const rule = {
    rules: [
      {
        effect: "can",
        any: lists([wire("group", { who: ["Fodbold"] }), gym]),
        except: [],
      },
    ],
  };
  const knows = {
    states: [],
    knowsStates: true,
    knowsNamed: true,
    knowsAsks: true,
    knowsWeather: true,
    knowsTravel: true,
    knowsSchool: true,
  };
  const read = (knowsCan: boolean) =>
    readReading("end_turn", answer(rule), world, [], now, {
      ...knows,
      knowsCan,
      knowsSet: true,
      knowsNudge: true,
      knowsYes: true,
    })!;
  assertEquals(
    read(true).built.map((r) => r.effect),
    ["can"],
  );
  assertEquals([read(false).built, read(false).cannot], [[], [""]]);
});

Deno.test("what a plan usually is becomes a rule that fills it in (#299)", () => {
  const setup = (more: Record<string, unknown>) => ({
    rules: [],
    setups: [{ who: ["Fodbold"], days: [], start: "", minutes: 0, place: "", unmet: 0, ...more }],
  });
  const knows = {
    states: [],
    knowsStates: true,
    knowsNamed: true,
    knowsAsks: true,
    knowsWeather: true,
    knowsTravel: true,
    knowsSchool: true,
    knowsCan: true,
    knowsSet: true,
    knowsNudge: true,
    knowsYes: true,
  };
  const read = (more: Record<string, unknown>, knowsSet = true) =>
    readReading("end_turn", answer(setup(more)), world, [], now, {
      ...knows,
      knowsSet,
      knowsNudge: true,
      knowsYes: true,
    })!;
  const football = read({ minutes: 120, place: "Banen", start: "18:00", days: [2] }).built[0];
  assertEquals(football.effect, "set");
  assertEquals(football.any[0][0].fact, "group");
  assertEquals(football.set, [
    { fact: "weekday", days: [2] },
    { fact: "starts", hour: 18 },
    { fact: "lasts", minutes: 120 },
    { fact: "where", place: "Banen" },
  ]);
  // A name of no group is a word in the plan's name.
  assertEquals(read({ who: ["Curling"], minutes: 60 }).built[0].any, [
    [{ fact: "event", is: [], words: ["curling"] }],
  ]);
  // Nothing Planlæg can't show: told, never rounded.
  assertEquals([read({ minutes: 45 }).built, read({ minutes: 45 }).cannot], [[], ["45 min."]]);
  assertEquals(read({ start: "18:30" }).cannot, ["18:30"]);
  // An app from before it is told we can't.
  assertEquals(
    [read({ minutes: 60 }, false).built, read({ minutes: 60 }, false).cannot],
    [[], [""]],
  );
});

Deno.test("two readings that only name the place differently are one (#299)", () => {
  const read = (place: string, minutes = 120) =>
    readReading(
      "end_turn",
      answer({
        rules: [],
        setups: [{ who: ["Fodbold"], days: [], start: "", minutes, place, unmet: 0 }],
      }),
      world,
      [],
      now,
    )!;
  assertEquals(compare([read("Banen"), read("På banen")], world, now).readings.length, 1);
  assertEquals(compare([read("Banen"), read("Banen", 90)], world, now).readings.length, 2);
  // One that only left something out is no question either: the fuller, as a part too many can be taken out.
  const place = (list: Reading[]) =>
    compare(list, world, now).readings.map((r) => r.built[0].set?.length);
  assertEquals(place([read(""), read("Banen")]), [2]);
  assertEquals(place([read(""), read("Banen"), read("")]), [2]);
});

Deno.test("a wish for a day when it has been long is a rule that finds one (#299)", () => {
  const read = (more: Record<string, unknown>, knowsNudge = true, text = "") =>
    readReading(
      "end_turn",
      answer({
        rules: [],
        setups: [
          { who: ["Fodbold"], days: [], start: "", minutes: 0, place: "", unmet: 30, ...more },
        ],
      }),
      world,
      [],
      now,
      {
        states: [],
        knowsStates: true,
        knowsNamed: true,
        knowsAsks: true,
        knowsWeather: true,
        knowsTravel: true,
        knowsSchool: true,
        knowsCan: true,
        knowsSet: true,
        knowsNudge,
        knowsYes: true,
        text,
      },
    )!;
  const saturday = read({ days: [6] }).built[0];
  assertEquals(saturday.effect, "nudge");
  assertEquals(saturday.any[0][0].fact, "group");
  assertEquals(saturday.set, [
    { fact: "unmet", days: 30 },
    { fact: "weekday", days: [6] },
  ]);
  // Nobody named, or somebody we can't place: asked about, never a word in a name.
  const nobody = read({ who: [] }, true, "If we haven't met for a month, find a date");
  assertEquals([nobody.built, nobody.unclear.map((u) => u.said)], [[], ["we"]]);
  assertEquals(
    read({ who: ["os fire"] }).unclear.map((u) => u.said),
    ["os fire"],
  );
  assertEquals([read({ unmet: 3 }).built, read({ unmet: 3 }).cannot.length], [[], 1]);
  assertEquals([read({}, false).built, read({}, false).cannot], [[], [""]]);
  // How long it may be is worth asking about, when it is read in two ways.
  assertEquals(compare([read({}), read({ unmet: 60 })], world, now).readings.length, 2);
  assertEquals(compare([read({}), read({})], world, now).readings.length, 1);
});

Deno.test(
  "a yes that is ready says whom it is for, and is left out for an app that can't send it (#299)",
  () => {
    const yes = (any: unknown[][], except: unknown[][] = []) => ({
      rules: [{ effect: "yes", any: lists(...any), except: lists(...except) }],
    });
    const football = wire("group", { who: ["fodbold"] });
    const reading = read(yes([[football]], [[friday]]));
    assertEquals(
      [reading.built[0].effect, reading.built[0].any, reading.built[0].except],
      ["yes", [[{ fact: "group", groups: ["g-football"] }]], [[FRIDAY]]],
    );
    assertEquals(remark(reading, "da"), null);
    // Told apart by when it holds, as any rule is.
    assertEquals(compare([reading, read(yes([[football]]))], world, now).readings.length, 2);
    assertEquals(compare([reading, reading], world, now).readings.length, 1);
    // Yes to everything, or to a day, is asked about.
    for (const any of [[[]], [[friday]]]) {
      const all = read(yes(any));
      assertEquals(all.built, []);
      assertStringIncludes(remark(all, "da")!, "Hvem skal det gælde?");
      assertStringIncludes(remark(all, "en")!, "Who is it for?");
    }
    // A maybe is never made a yes, or being told, without a word (#299).
    const saying = (text: string, effect: string) =>
      readReading(
        "end_turn",
        answer({ rules: [{ effect, any: [{ all: [football] }], except: [] }] }),
        world,
        [],
        now,
        {
          states: [],
          knowsStates: true,
          knowsNamed: true,
          knowsAsks: true,
          knowsWeather: true,
          knowsTravel: true,
          knowsSchool: true,
          knowsCan: true,
          knowsSet: true,
          knowsNudge: true,
          knowsYes: true,
          text,
        },
      )!;
    for (const text of ["Sig måske til fodbold", "svar altid måske", "answer with a maybe"]) {
      for (const effect of ["yes", "tell"]) {
        assertEquals(saying(text, effect).built, [], text);
        assertStringIncludes(remark(saying(text, effect), "da")!, "ikke et måske");
      }
    }
    assertEquals(saying("Sig til, måske, hvis det er fodbold", "tell").built.length, 1);
    const by = read(yes([[wire("by", { who: ["Mikkel"] })]]));
    assertEquals(by.built[0].any, [[{ fact: "by", people: ["p-mikkel"] }]]);
    assertEquals(by.against, null);
    const family = read(yes([[wire("by", { who: ["Familien"] })]]));
    assertEquals(family.built[0].any, [[{ fact: "group", groups: ["g-family"] }]]);
    // By its number as well, and a person's number stays who suggests it.
    const one = (id: string) => read(yes([[wire("by", { who: ["#1"] })]]), [id]).built[0].any;
    assertEquals(one("g-family"), [[{ fact: "group", groups: ["g-family"] }]]);
    assertEquals(one("p-anna"), [[{ fact: "by", people: ["p-anna"] }]]);
    const old = readReading("end_turn", answer(yes([[football]])), world, [], now, {
      states: [],
      knowsStates: true,
      knowsNamed: true,
      knowsAsks: true,
      knowsWeather: true,
      knowsTravel: true,
      knowsSchool: true,
      knowsCan: true,
      knowsSet: true,
      knowsNudge: true,
      knowsYes: false,
    })!;
    assertEquals([old.built, old.cannot], [[], [""]]);
  },
);
