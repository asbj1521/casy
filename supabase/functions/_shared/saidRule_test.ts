import { assertEquals } from "jsr:@std/assert@1";

import { cleanBuilt, type Context } from "./builtRules.ts";
import { said, saidState } from "./saidRule.ts";

const now = Date.parse("2027-03-28T10:00:00Z");
const names = {
  groups: new Map([
    ["football", "Fodbold"],
    ["family", "Familien"],
  ]),
  people: new Map([["mikkel", "Mikkel"]]),
  states: new Map<string, string>(),
};
const contexts: Context[] = [
  { groupId: "football", memberIds: ["me", "mikkel"], now },
  { groupId: "family", memberIds: ["me", "a", "b"], now },
  { groupId: null, memberIds: ["me"], now },
];

function say(effect: string, any: unknown[], except: unknown[] = []) {
  const rule = cleanBuilt({ id: "r", effect, any, except });
  if (!rule) throw new Error("not a rule");
  return {
    da: said(rule, names, contexts, now, "da").say,
    en: said(rule, names, contexts, now, "en").say,
    all: said(rule, names, contexts, now, "da"),
  };
}

const weekday = (...days: number[]) => ({ fact: "weekday", days });
const clock = (from: string, to: string) => ({ fact: "clock", from, to });
const group = { fact: "group", groups: ["football"] };

Deno.test("a rule is one sentence in either language, in the order people say it", () => {
  const april = { fact: "month", months: [4] };
  const all = say("never", [[clock("05:00", "17:00"), april, weekday(5), group]]);
  assertEquals(all.da, "Aldrig med Fodbold på fredage i april før kl. 17:00");
  assertEquals(all.en, "Never with Fodbold on Fridays in April before 17:00");
  const only = say("never", [[]], [[weekday(6), clock("05:00", "12:00")]]);
  assertEquals(
    [only.da, only.en],
    ["Kun på lørdage før kl. 12:00", "Only on Saturdays before 12:00"],
  );
  const except = say("rather", [[weekday(5)]], [[{ fact: "nth", nth: [1] }], [group]]);
  assertEquals(
    except.da,
    "Helst ikke på fredage, undtagen den første fredag i måneden, eller med Fodbold",
  );
  const prefer = say("prefer", [[weekday(1, 2, 3, 4, 5), clock("17:00", "05:00")]]);
  assertEquals(
    [prefer.da, prefer.en],
    ["Helst på hverdage efter kl. 17:00", "Preferably on weekdays after 17:00"],
  );
  const either = say("never", [[weekday(1)], [{ fact: "holiday", when: "before", names: [] }]]);
  assertEquals(either.da, "Aldrig på mandage, eller dagen før en helligdag");
});

Deno.test("a group you have left is said, not guessed", () => {
  assertEquals(
    say("never", [[{ fact: "group", groups: ["old"] }, weekday(5)]]).da,
    "Aldrig med en gruppe, du ikke er i længere på fredage",
  );
});

Deno.test("the next days a rule is about, whichever group it is for", () => {
  const { all } = say("never", [[group, weekday(5), { fact: "month", months: [4] }]]);
  assertEquals([all.next, all.only], [["2027-04-02", "2027-04-09", "2027-04-16"], false]);
  // An "only" rule shows the days it leaves.
  const only = say("never", [[]], [[weekday(6)]]).all;
  assertEquals([only.next, only.only], [["2027-04-03", "2027-04-10", "2027-04-17"], true]);
  // Gone by, or a group you have left: none.
  assertEquals(
    say("never", [[{ fact: "dates", from: "2027-01-01", to: "2027-01-02" }]]).all.next,
    [],
  );
});

Deno.test("each test in words, with where it stands", () => {
  const { all } = say("never", [[weekday(5), clock("05:00", "17:00")]], [[group]]);
  assertEquals(all.tests, [
    { text: "på fredage", in: "any", all: 0, test: 0 },
    { text: "før kl. 17:00", in: "any", all: 0, test: 1 },
    { text: "med Fodbold", in: "except", all: 0, test: 0 },
  ]);
});

Deno.test("a rule that leaves nothing with anyone says so", () => {
  const leaves = (any: unknown[], except: unknown[] = []) =>
    say("never", any, except).all.leavesNothing;
  assertEquals(leaves([[clock("05:00", "23:00")]]), true);
  assertEquals(leaves([[weekday(1, 2, 3, 4, 5)]]), false);
  assertEquals(leaves([[group]]), false, "only that group");
});

Deno.test("who is coming, in words", () => {
  const names2 = {
    ...names,
    people: new Map([
      ["a", "Anders"],
      ["i", "Ida"],
      ["b", "Bo"],
    ]),
    states: new Map([["kids", "Børnene er her"]]),
  };
  const words = (any: unknown[], except: unknown[] = [], effect = "never") => {
    const r = cleanBuilt({ id: "r", effect, any, except });
    if (!r) throw new Error("not a rule");
    return [said(r, names2, contexts, now, "da").say, said(r, names2, contexts, now, "en").say];
  };
  const anders = { fact: "coming", people: ["a"], all: false };
  const pair = { fact: "coming", people: ["a", "i"], all: false };
  assertEquals(words([[group, { ...anders, not: true }]]), [
    "Aldrig med Fodbold, undtagen når Anders kommer",
    "Never with Fodbold, except when Anders is coming",
  ]);
  assertEquals(words([[]], [[pair]]), [
    "Kun når Anders eller Ida kommer",
    "Only when Anders or Ida is coming",
  ]);
  assertEquals(
    words([[]], [[{ ...pair, all: true }]]),
    ["Kun når alle af Anders og Ida kommer", "Only when all of Anders and Ida are coming"].map(
      (s) => s.replace("alle af ", "både ").replace("all of ", "both "),
    ),
  );
  assertEquals(words([[{ fact: "comingCount", min: 1, max: 3 }]]), [
    "Aldrig når vi er højst 3",
    "Never when there are at most 3 of us",
  ]);
  assertEquals(words([[]], [[{ fact: "comingCount", min: 2, max: 3, of: ["a", "i", "b"] }]]), [
    "Kun når mindst 2 af Anders, Bo og Ida kommer",
    "Only when at least 2 of Anders, Bo and Ida come",
  ]);
  assertEquals(words([[{ fact: "state", state: "kids" }, weekday(5)]]), [
    'Aldrig på fredage når "Børnene er her" gælder',
    'Never on Fridays when "Børnene er her" applies',
  ]);
  assertEquals(
    words([[{ fact: "state", state: "gone" }]])[0],
    "Aldrig når en periode, du har slettet, gælder",
  );
});

Deno.test("a rule says what its days hang on, and the days it may hold on", () => {
  const anders = { fact: "coming", people: ["mikkel"], all: false, not: true };
  const { all } = say("never", [[group, weekday(5), anders]]);
  assertEquals([all.depends, all.next], ["people", ["2027-04-02", "2027-04-09", "2027-04-16"]]);
  assertEquals(say("never", [[{ fact: "state", state: "x" }]]).all.depends, "days");
  assertEquals(say("never", [[weekday(5)]]).all.depends, null);
});

Deno.test("a state is said by its days, and whether a rule asks about it", () => {
  const rule = cleanBuilt({ id: "r", effect: "never", any: [[{ fact: "state", state: "s" }]] })!;
  const kids = saidState(
    { id: "s", name: "Børnene er her", when: [[{ fact: "parity", odd: false }]] },
    [rule],
    now,
    "da",
  );
  assertEquals([kids.say, kids.used], ["i lige uger", true]);
  assertEquals(kids.next, ["2027-03-28", "2027-04-05", "2027-04-06"]);
  const none = saidState({ id: "t", name: "Eksamen", when: [] }, [rule], now, "da");
  assertEquals([none.say, none.next, none.used], ["", [], false]);
});

Deno.test("every day a rule is felt on, whole or in part, for its calendar (#304)", () => {
  // Now is Sunday 28 March 2027 at 12:00.
  const week = (all: { marks: { from: string; days: string } }) => all.marks.days.slice(0, 8);
  const fridays = say("never", [[weekday(5)]]).all;
  assertEquals([fridays.marks.from, week(fridays)], ["2027-03-28", "00000200"]);
  assertEquals(week(say("never", [[weekday(5), clock("05:00", "19:00")]]).all), "00000100");
  // With one of your groups is still felt.
  assertEquals(week(say("never", [[weekday(5), group]]).all), "00000200");
  // An "only" rule is felt on the days nobody can get.
  assertEquals(week(say("never", [[]], [[weekday(6)]]).all), "22222202");
  assertEquals(say("never", [[]], [[group]]).all.marks.days, "");
  assertEquals(week(say("never", [[]], [[group, weekday(6)]]).all), "22222202");
  // Ends with the last day marked, and is small enough to send for every rule.
  const once = { fact: "dates", from: "2027-04-01", to: "2027-04-02" };
  assertEquals(say("never", [[once]]).all.marks.days, "0000220".slice(0, 6));
});
