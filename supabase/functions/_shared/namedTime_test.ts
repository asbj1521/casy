import { assertEquals } from "jsr:@std/assert@1";

import { type BuiltRule, builtBlocks, cleanBuilt, Days } from "./builtRules.ts";
import {
  asksOf,
  cleanTimes,
  namedKey,
  stillAsked,
  storedTimes,
  waitsForPhone,
} from "./namedTime.ts";
import type { Span } from "./ownTime.ts";
import { said, sayRule } from "./saidRule.ts";

// Monday 5 April 2027 to Sunday 2 May, Danish summer time (UTC+2).
const from = new Date("2027-04-05T03:00:00Z");
const to = new Date("2027-05-03T03:00:00Z");
const days = new Days(from.getTime(), to.getTime());
const now = Date.parse("2027-04-01T10:00:00Z");
const t = (local: string) => Date.parse(local.replace(" ", "T") + ":00+02:00");
const span = (a: string, b: string): Span => ({ start: t(a), end: t(b) });

const shift = { fact: "named", kinds: ["shift"], words: [], night: true, when: "after", days: 1 };
const names = { groups: new Map(), people: new Map(), states: new Map() };

const ruleOf = (test: object, except: unknown[][] = []): BuiltRule =>
  cleanBuilt({ id: "r", effect: "never", any: [[test]], except })!;

/** The days a never rule of this test takes, when the phone found these times. */
function taken(test: object, spans: Span[] | null): string[] {
  const rule = ruleOf(test);
  const named = new Map(spans ? [[asksOf([rule])[0].key, spans]] : []);
  const context = { groupId: null, memberIds: ["me"], now, named };
  const out = new Set<string>();
  for (const b of builtBlocks([rule], context, from, to, days)) {
    for (let ms = Date.parse(b.start); ms < Date.parse(b.end); ms += 3_600_000) {
      out.add(new Date(ms - 3 * 3_600_000).toISOString().slice(5, 10));
    }
  }
  return [...out].sort();
}

Deno.test("the day after a night shift is the one it ended on", () => {
  assertEquals(taken(shift, [span("2027-04-12 23:00", "2027-04-13 07:00")]), ["04-13"]);
  const sameDay = { ...shift, when: "sameDay" };
  assertEquals(taken(sameDay, [span("2027-04-12 23:00", "2027-04-13 07:00")]), ["04-12"]);
});

Deno.test("days before an exam, whole days, and a flight in the small hours", () => {
  const exam = { ...shift, kinds: ["exam"], night: false, when: "before", days: 3 };
  const before = ["04-12", "04-13", "04-14"];
  assertEquals(taken(exam, [span("2027-04-15 09:00", "2027-04-15 13:00")]), before);
  assertEquals(taken(exam, [span("2027-04-15 00:00", "2027-04-16 00:00")]), before);
  const flight = { ...exam, kinds: ["flight"], days: 1 };
  assertEquals(taken(flight, [span("2027-04-17 02:00", "2027-04-17 05:00")]), ["04-16"]);
  const trip = { ...exam, kinds: ["vacation"], when: "after", days: 1 };
  assertEquals(taken(trip, [span("2027-04-19 00:00", "2027-04-22 00:00")]), ["04-22"]);
});

Deno.test("nothing is taken until the phone has answered, and none found is an answer", () => {
  assertEquals(taken(shift, null), []);
  const only = cleanBuilt({
    id: "r",
    effect: "never",
    any: [[]],
    except: [[{ ...shift, when: "sameDay" }]],
  })!;
  const context = { groupId: null, memberIds: ["me"], now };
  assertEquals(builtBlocks([only], context, from, to, days), []);
  assertEquals(waitsForPhone(only, undefined), true);
  const key = asksOf([only])[0].key;
  const none = { ...context, named: new Map([[key, []]]) };
  assertEquals(waitsForPhone(only, none.named), false);
  assertEquals(builtBlocks([only], none, from, to, days).length, 1);
});

Deno.test("a test is kept whole and in one form, or not at all", () => {
  const a = ruleOf({ ...shift, kinds: ["shift", "exam"], words: ["Kor", "kor", "Bestyrelse"] });
  const b = ruleOf({ ...shift, kinds: ["exam", "shift"], words: ["bestyrelse", "kor"], days: 3 });
  assertEquals(asksOf([a, b]).length, 1);
  for (const bad of [
    { ...shift, kinds: [] },
    { ...shift, kinds: ["other"] },
    { ...shift, words: ["!"] },
    { ...shift, days: 0 },
    { ...shift, days: 15 },
    { ...shift, when: "soon" },
  ])
    assertEquals(cleanBuilt({ id: "r", effect: "never", any: [[bad]], except: [] }), null);
});

Deno.test("only what was asked is kept, and it goes with the rule", () => {
  const rule = ruleOf(shift);
  const key = asksOf([rule])[0].key;
  const one = span("2027-04-12 23:00", "2027-04-13 07:00");
  const sent = [
    { key, spans: [one] },
    { key: "something else", spans: [one] },
  ];
  const kept = cleanTimes(sent, new Set([key]))!;
  assertEquals(Object.keys(kept), [key]);
  assertEquals(storedTimes(kept).get(key), [one]);
  assertEquals(stillAsked(kept, [rule]), kept);
  assertEquals(stillAsked(kept, []), {});
  assertEquals(cleanTimes([{ key, spans: [{ start: 5, end: 1 }] }], new Set([key])), null);
  assertEquals(cleanTimes([{ key, spans: [{ start: 1, end: 2, title: "x" }] }], new Set([key])), {
    [key]: [[0, 1]],
  });
  assertEquals(storedTimes("nonsense").size, 0);
});

Deno.test("said in words, with real dates once the phone has answered", () => {
  const say = (test: object) => sayRule(ruleOf(test), names, "da");
  assertEquals(say(shift), "Aldrig dagen efter en nattevagt");
  const exam = { ...shift, kinds: ["exam"], night: false, when: "before", days: 3 };
  assertEquals(say(exam), "Aldrig i de 3 dage før en eksamen");
  assertEquals(sayRule(ruleOf(exam), names, "en"), "Never in the 3 days before an exam");
  const choir = { ...exam, kinds: [], words: ["Kor"], when: "sameDay" };
  assertEquals(say(choir), 'Aldrig på dage med "Kor" i din kalender');
  const rule = ruleOf(shift);
  const context = { groupId: null, memberIds: ["me"], now };
  assertEquals(said(rule, names, [context], now, "da").depends, "calendar");
  const named = new Map([
    [namedKey(shift as never), [span("2027-04-12 23:00", "2027-04-13 07:00")]],
  ]);
  const shown = said(rule, names, [{ ...context, named }], now, "da");
  assertEquals([shown.depends, shown.next], [null, ["2027-04-13"]]);
});
