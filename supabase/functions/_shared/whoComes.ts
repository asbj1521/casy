/**
 * Who is coming (#293), for the rules that ask: "only if Anders is there",
 * "not if it's only three of us".
 *
 * While dates are searched nobody has answered, so coming means free then. A
 * time someone would give up, or anyone whose calendars we don't have, is
 * something we don't know, and what we don't know never takes a date away.
 * Once people answer, their answers are what counts (`answered`).
 *
 * Rules can lean on each other: you come only if Anders does, and he only if
 * you do. Everyone starts as free as their time says, the rules take time
 * away, and it repeats until nothing changes. Time is only ever taken away, so
 * it ends, and two who only want each other both stay.
 */
import {
  type BuiltRule,
  builtBlocks,
  type Context,
  type Days,
  dependsOnPeople,
  holds,
  MAX_GROUP,
  type Moments,
  outside,
  overlap,
  peopleAsked,
  type Test,
  type Truth,
  union,
} from "./builtRules.ts";

/** A stretch of someone's busy time, as groups/busy.ts has it. */
export interface Block {
  start: string;
  end: string;
  priority?: string;
}

/** When someone can come, from their busy time. `known`: whether we have any calendar of theirs. */
export function canCome(blocks: readonly Block[], known: boolean, range: [number, number]): Truth {
  const times = (list: readonly Block[]): Moments =>
    union(list.map((b) => [Date.parse(b.start), Date.parse(b.end)]));
  return {
    yes: known ? outside(times(blocks), range) : [],
    may: outside(times(blocks.filter((b) => b.priority !== "skip")), range),
  };
}

/** Someone whose rules ask who is coming. */
export interface Asking {
  id: string;
  /** Only those that ask (dependsOnPeople). */
  rules: BuiltRule[];
  states: Context["states"];
  own?: Context["own"];
  named?: Context["named"];
}

type RuleBlock = ReturnType<typeof builtBlocks>[number];

/** Whether more people coming can be what takes the time away ("not if we are more than eight"). */
function minds(rule: BuiltRule): boolean {
  const ends = (t: Test) => {
    if (t.fact !== "comingCount") return { many: false, few: false };
    const [least, most] = t.of ? [0, t.of.length] : [1, MAX_GROUP];
    const [many, few] = [t.min > least, t.max < most];
    return t.not ? { many: few, few: many } : { many, few };
  };
  return rule.any.flat().some((t) => ends(t).many) || rule.except.flat().some((t) => ends(t).few);
}

/**
 * The busy blocks the asking members' rules make for this group, by member.
 * The rules that want people there are settled first; one that minds a crowd is
 * asked about what is left, as someone already out is no crowd.
 */
export function comingBlocks(
  asking: readonly Asking[],
  busy: ReadonlyMap<string, readonly Block[]>,
  known: (id: string) => boolean,
  plan: Pick<Context, "groupId" | "memberIds" | "now" | "event">,
  from: Date,
  to: Date,
  days: Days,
): Map<string, RuleBlock[]> {
  const out = new Map<string, RuleBlock[]>(asking.map((a) => [a.id, []]));
  if (asking.length === 0) return out;
  const coming = new Map<string, Truth>();
  const settle = (id: string) =>
    coming.set(
      id,
      canCome([...(busy.get(id) ?? []), ...(out.get(id) ?? [])], known(id), days.range),
    );
  plan.memberIds.forEach(settle);

  /** Everyone's rules once over; whether that took any more time away. */
  const round = (which: (rule: BuiltRule) => boolean): boolean => {
    const found = asking.map(({ id, rules, states, own, named }) => {
      const others = new Map([...coming].filter(([other]) => other !== id));
      const context: Context = { ...plan, coming: others, states, own, named };
      return { id, blocks: builtBlocks(rules.filter(which), context, from, to, days) };
    });
    let more = false;
    for (const { id, blocks } of found) {
      const before = out.get(id)!;
      const after = merged([...before, ...blocks]);
      if (JSON.stringify(after) === JSON.stringify(before)) continue;
      more = true;
      out.set(id, after);
      settle(id);
    }
    return more;
  };
  // Each round that changes something takes a person away somewhere, first as
  // "rather not" and then for good, so this many is always enough.
  const most = 2 * plan.memberIds.length + 2;
  const wanting = (rule: BuiltRule) => !minds(rule);
  for (let i = 0; i < most && round(wanting); i++);
  // Rules that mind a crowd see who is left, which what they take away changes
  // again; time is only ever added, so a few rounds settle it.
  for (let n = 0; n < 4 && round(minds); n++) {
    for (let i = 0; i < most && round(wanting); i++);
  }
  return out;
}

function merged(blocks: readonly RuleBlock[]): RuleBlock[] {
  return (["never", "skip"] as const).flatMap((priority) =>
    union(
      blocks
        .filter((b) => b.priority === priority)
        .map((b) => [Date.parse(b.start), Date.parse(b.end)]),
    ).map(([start, end]) => ({
      start: new Date(start).toISOString(),
      end: new Date(end).toISOString(),
      priority,
    })),
  );
}

export type Answer = "accepted" | "maybe" | "declined";

/**
 * Who comes to one date, from what they answered: a yes or a "rather not" is
 * coming, a no isn't, and neither is someone who wasn't asked.
 */
export function answered(
  people: readonly string[],
  invited: ReadonlySet<string>,
  answerOf: (id: string) => Answer | undefined,
  range: [number, number],
): Map<string, Truth> {
  const all: Moments = [range];
  return new Map(
    people.map((id) => {
      const answer = invited.has(id) ? answerOf(id) : "declined";
      const may = answer === "declined" ? [] : all;
      return [id, { yes: answer === undefined ? [] : may, may }];
    }),
  );
}

/** A "never" rule that the answers so far have made true for a date. */
export interface Unmet {
  rule: BuiltRule;
  /** The people it asks about who aren't coming; none when it only counts. */
  missing: string[];
}

/**
 * The rule of one person's that now says no to a date because of who is
 * coming, or null. Not one that says no whatever anyone answers: they knew
 * that when they answered.
 */
export function unmetRule(
  rules: readonly BuiltRule[],
  context: Context & { coming: ReadonlyMap<string, Truth> },
  date: { start: number; end: number },
  days: Days,
): Unmet | null {
  const says = (rule: BuiltRule, c: Context) =>
    overlap(holds(rule, days.range, (t) => days.truth(t, c)).yes, [[date.start, date.end]]).length >
    0;
  const open = new Map(
    [...context.coming].map(([id, truth]) => [
      id,
      context.memberIds.includes(id) ? nobodyKnows(days) : truth,
    ]),
  );
  for (const rule of rules) {
    if (rule.effect !== "never" || !dependsOnPeople(rule) || !says(rule, context)) continue;
    if (says(rule, { ...context, coming: open })) continue;
    const gone = (id: string) => context.coming.get(id)?.may.length === 0;
    return { rule, missing: peopleAsked(rule).filter(gone) };
  }
  return null;
}

const nobodyKnows = (days: Days): Truth => ({ yes: [], may: [days.range] });
