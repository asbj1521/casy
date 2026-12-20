import { assertEquals } from "jsr:@std/assert@1";

import { cleanBuilt, type Context } from "./builtRules.ts";
import { said } from "./saidRule.ts";

const now = Date.parse("2027-03-28T10:00:00Z");
const names = {
  groups: new Map([
    ["football", "Fodbold"],
    ["family", "Familien"],
  ]),
  people: new Map([["mikkel", "Mikkel"]]),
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
