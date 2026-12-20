import { assertEquals } from "jsr:@std/assert@1";

import { type BuiltRule, cleanBuilt, Days, type Test } from "./builtRules.ts";
import {
  type Answer,
  answered,
  type Asking,
  type Block,
  comingBlocks,
  unmetRule,
} from "./whoComes.ts";

const now = Date.parse("2027-03-28T10:00:00Z");
const from = new Date("2027-04-07T10:00:00Z");
const to = new Date("2027-04-07T22:00:00Z");
const days = new Days(from.getTime(), to.getTime());
const hour = (h: number) => `2027-04-07T${String(h).padStart(2, "0")}:00:00.000Z`;
const busy = (start: number, end: number, priority?: string): Block => ({
  start: hour(start),
  end: hour(end),
  ...(priority ? { priority } : {}),
});

function rule(any: unknown[], except: unknown[] = [], effect = "never"): BuiltRule {
  const clean = cleanBuilt({ id: "r", effect, any, except });
  if (!clean) throw new Error("not a rule");
  return clean;
}
const only = (...people: string[]) => rule([[]], [[{ fact: "coming", people, all: false }]]);
const asks = (id: string, ...rules: BuiltRule[]): Asking => ({ id, rules, states: new Map() });

/** The hours each one's rules take, as "12-14". */
function taken(
  members: string[],
  times: Record<string, Block[]>,
  asking: Asking[],
  unknown: string[] = [],
) {
  const blocks = comingBlocks(
    asking,
    new Map(members.map((id) => [id, times[id] ?? []])),
    (id) => !unknown.includes(id),
    { groupId: "g", memberIds: members, now },
    from,
    to,
    days,
  );
  const h = (iso: string) => new Date(iso).getUTCHours();
  return Object.fromEntries(
    [...blocks].map(([id, list]) => [id, list.map((b) => `${h(b.start)}-${h(b.end)}`)]),
  );
}

Deno.test("only if Anders is there: taken where he is busy", () => {
  const times = { anders: [busy(12, 14)] };
  assertEquals(taken(["me", "anders"], times, [asks("me", only("anders"))]), { me: ["12-14"] });
});

Deno.test("what we don't know takes nothing: time he would give up, and no calendar", () => {
  const me = [asks("me", only("anders"))];
  assertEquals(taken(["me", "anders"], { anders: [busy(12, 14, "skip")] }, me), { me: [] });
  assertEquals(taken(["me", "anders"], {}, me, ["anders"]), { me: [] });
});

Deno.test("two who only want each other both stay, and follow each other out", () => {
  const each = [asks("a", only("b")), asks("b", only("a"))];
  assertEquals(taken(["a", "b"], {}, each), { a: [], b: [] });
  assertEquals(taken(["a", "b"], { a: [busy(12, 14)] }, each), { a: ["12-14"], b: ["12-14"] });
});

Deno.test("a chain of them reaches the end whatever order they come in", () => {
  const members = ["a", "b", "c", "d", "e"];
  const chain = [
    asks("a", only("b")),
    asks("b", only("c")),
    asks("c", only("d")),
    asks("d", only("e")),
  ];
  for (const asking of [chain, [...chain].reverse()]) {
    const got = taken(members, { e: [busy(15, 17)] }, asking);
    for (const id of ["a", "b", "c", "d"]) assertEquals(got[id], ["15-17"], id);
  }
});

Deno.test("someone another rule has taken out is no crowd", () => {
  // Me: not if we are more than three. Dan comes only with Eva, who is busy from 12 to 14.
  const crowd = rule([[{ fact: "comingCount", min: 4, max: 20 }]]);
  const members = ["me", "a", "b", "dan", "eva"];
  const got = taken(members, { eva: [busy(12, 14)] }, [
    asks("me", crowd),
    asks("dan", only("eva")),
  ]);
  assertEquals(got.dan, ["12-14"]);
  assertEquals(got.me.includes("12-14"), false);
  assertEquals(got.me.length, 2);
});

const date = { start: Date.parse(hour(16)), end: Date.parse(hour(18)) };
const unmet = (
  rules: BuiltRule[],
  answers: Record<string, Answer>,
  invited = ["me", "anders", "ida"],
) => {
  const others = ["anders", "ida"];
  const coming = answered(others, new Set(invited), (id) => answers[id], days.range);
  const context = { groupId: "g", memberIds: ["me", ...others], now, coming };
  return unmetRule(rules, context, date, days);
};

Deno.test("once people answer, a rule is told when it no longer fits", () => {
  assertEquals(unmet([only("anders")], {}), null);
  assertEquals(unmet([only("anders")], { anders: "maybe", ida: "declined" }), null);
  assertEquals(unmet([only("anders")], { anders: "declined" })?.missing, ["anders"]);
  assertEquals(unmet([only("anders")], {}, ["me", "ida"])?.missing, ["anders"], "never asked");
  const few = rule([[{ fact: "comingCount", min: 1, max: 2 }]]);
  assertEquals(unmet([few], { anders: "declined" })?.missing, []);
  assertEquals(unmet([few], { anders: "accepted", ida: "accepted" }), null);
});

Deno.test("not told of what was so whatever anyone answers, or only rather not", () => {
  const wednesday: Test = { fact: "weekday", days: [3] };
  const always = rule([
    [wednesday],
    [{ fact: "coming", people: ["anders"], all: false, not: true }],
  ]);
  assertEquals(unmet([always], { anders: "declined" }), null);
  const rather = { ...only("anders"), effect: "rather" as const };
  assertEquals(unmet([rather], { anders: "declined" }), null);
});

Deno.test("a rule about a crowd is checked against who is left, until nothing changes", () => {
  // Nobody is out here, so a crowd of three or four is the whole group: it is taken.
  const crowd = rule([[{ fact: "comingCount", min: 3, max: 4 }]]);
  const out = taken(["me", "a", "b"], {}, [asks("me", crowd)]);
  assertEquals(out.me.length > 0, true);
});
