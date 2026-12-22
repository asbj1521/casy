import { assertEquals } from "jsr:@std/assert@1";
import { aboutTime, cleanBuilt } from "./builtRules.ts";
import { said } from "./saidRule.ts";
import { cleanSet } from "./setups.ts";

const football = {
  id: "a",
  effect: "set",
  any: [[{ fact: "group", groups: ["g1"] }]],
  except: [],
  set: [
    { fact: "where", place: " Banen " },
    { fact: "lasts", minutes: 120 },
    { fact: "weekday", days: [6, 6] },
    { fact: "starts", hour: 10 },
  ],
};

Deno.test("what is filled in is checked, and always in the same order", () => {
  assertEquals(cleanSet(football.set), [
    { fact: "weekday", days: [6] },
    { fact: "starts", hour: 10 },
    { fact: "lasts", minutes: 120 },
    { fact: "where", place: "Banen" },
  ]);
  for (const wrong of [
    [],
    [{ fact: "lasts", minutes: 45 }],
    [{ fact: "lasts", minutes: 0 }],
    [{ fact: "starts", hour: 24 }],
    [{ fact: "where", place: " " }],
    [{ fact: "weekday", days: [1, 2, 3, 4, 5, 6, 7] }],
    [
      { fact: "starts", hour: 10 },
      { fact: "starts", hour: 11 },
    ],
  ])
    assertEquals(cleanSet(wrong), null);
});

Deno.test("it is about a group or a word in the name, and nothing else", () => {
  assertEquals(cleanBuilt(football)?.effect, "set");
  const word = { fact: "event" as const, is: [], words: ["padel"] };
  assertEquals(cleanBuilt({ ...football, any: [[word]] })?.any, [[word]]);
  for (const any of [
    [[]],
    [[{ fact: "weekday", days: [1] }]],
    [[{ fact: "event", is: ["dinner"], words: [] }]],
    [[{ fact: "group", groups: ["g1"], not: true }]],
  ])
    assertEquals(cleanBuilt({ ...football, any }), null);
  assertEquals(cleanBuilt({ ...football, except: [[word]] }), null);
  assertEquals(cleanBuilt({ ...football, set: undefined }), null);
});

Deno.test("it is no rule about time, and is said without days", () => {
  const rule = cleanBuilt(football)!;
  assertEquals(aboutTime([rule]), []);
  const names = { groups: new Map([["g1", "Fodbold"]]), people: new Map(), states: new Map() };
  const now = Date.parse("2027-04-05T10:00:00Z");
  const da = said(rule, names, [], now, "da");
  assertEquals(da.say, "Når du planlægger med Fodbold: på lørdage, kl. 10:00, 2 timer, Banen");
  assertEquals(
    da.tests.map((t) => [t.in, t.text]),
    [
      ["any", "med Fodbold"],
      ["set", "på lørdage"],
      ["set", "kl. 10:00"],
      ["set", "2 timer"],
      ["set", "Banen"],
    ],
  );
  assertEquals([da.next, da.marks.days, da.depends], [[], "", null]);
  const word = cleanBuilt({
    ...football,
    any: [[{ fact: "event", is: [], words: ["padel"] }]],
    set: [{ fact: "lasts", minutes: 90 }],
  })!;
  assertEquals(
    said(word, names, [], now, "en").say,
    'When you plan "padel": 1 hour and 30 minutes',
  );
});

Deno.test("one that finds a day is about groups, and says how long it may be (#299)", () => {
  const set = [
    { fact: "weekday", days: [6] },
    { fact: "unmet", days: 42 },
  ];
  const nudge = cleanBuilt({ ...football, effect: "nudge", set })!;
  assertEquals(nudge.set?.[0], { fact: "unmet", days: 42 });
  assertEquals(aboutTime([nudge]), []);
  for (const wrong of [
    { set: football.set },
    { set: [{ fact: "unmet", days: 6 }] },
    { set: [{ fact: "unmet", days: 366 }] },
    { set, any: [[{ fact: "event", is: [], words: ["padel"] }]] },
    { set, any: [[]] },
    // And one that only fills in waits for nothing.
    { set, effect: "set" },
  ])
    assertEquals(cleanBuilt({ ...football, effect: "nudge", ...wrong }), null);

  const names = { groups: new Map([["g1", "Fodbold"]]), people: new Map(), states: new Map() };
  const now = Date.parse("2027-04-05T10:00:00Z");
  const da = said(nudge, names, [], now, "da");
  assertEquals(
    da.say,
    "Når der er gået 6 uger uden en aftale med Fodbold, finder vi en dag: på lørdage",
  );
  assertEquals(
    da.tests.map((t) => [t.in, t.text]),
    [
      ["any", "med Fodbold"],
      ["set", "6 uger"],
      ["set", "på lørdage"],
    ],
  );
  const month = { ...nudge, set: [{ fact: "unmet" as const, days: 30 }] };
  assertEquals(
    said(month, names, [], now, "en").say,
    "After a month without plans with Fodbold, we find you a day",
  );
});
