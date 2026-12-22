/**
 * Rules that say "I can, whatever my calendar says" (#299, `can` in
 * builtRules.ts): "ignore the gym if it's the old gang". As an available window
 * does (availableWindows.ts), such a rule cuts the person's calendar and own
 * busy time before plans agreed in the app and their other rules are added, so
 * neither is ever freed; nor is a stretch away.
 *
 * A rule about a named thing frees only that thing. The server knows times and
 * not what they are, so the phone sends the times that are the thing's alone,
 * without whatever else is on just then (`alone` in namedTime.ts). It only sees
 * its own calendars, so only their blocks are cut by them: in a calendar linked
 * another way the same hour can be something else. Work and school are the
 * exception, being told by the calendar itself.
 *
 * A rule that names nothing ("Thursdays for the family") frees what is there,
 * but for what is set to never be skipped.
 */
import {
  type All,
  type BuiltRule,
  type Context,
  type Days,
  holds,
  type Moments,
  outside,
  overlap,
} from "./builtRules.ts";
import type { NamedTest } from "./namedTime.ts";

interface Block {
  start: string;
  end: string;
  priority?: string;
  category?: string;
}

/** Which blocks a rule may cut, and when. */
interface Cut {
  frees: (block: Block, phone: boolean) => boolean;
  when: Moments;
}

const isThing = (t: All[number]): t is NamedTest & { not?: true } =>
  t.fact === "named" && t.when === "during" && !t.not;

/** The calendar category a thing is all of: every work calendar is "work". */
const CATEGORY: Record<string, string> = { work: "work", shift: "work", lecture: "school" };

function cutsOf(rule: BuiltRule, context: Context, days: Days): Cut[] {
  const when = (all: All) =>
    holds({ any: [all], except: rule.except }, days.range, (t) => days.truth(t, context)).yes;
  return rule.any.flatMap((all) => {
    const things = all.filter(isThing);
    if (things.length === 0) {
      return [{ frees: (b: Block) => b.priority !== "never", when: when(all) }];
    }
    const cuts: Cut[] = [{ frees: (_: Block, phone: boolean) => phone, when: when(all) }];
    const [thing] = things;
    const categories = thing.night ? [] : thing.kinds.flatMap((k) => CATEGORY[k] ?? []);
    if (things.length === 1 && categories.length > 0) {
      cuts.push({
        frees: (b: Block) => !!b.category && categories.includes(b.category),
        when: when(all.filter((t) => t !== thing)),
      });
    }
    return cuts;
  });
}

/**
 * `blocks` with what these rules free cut out: one freed partly keeps the rest,
 * in pieces with its tags. `pinned` ones (a stretch away) are never cut; `phone`
 * says which come from the phone's own calendars.
 */
export function freeByRules<B extends Block>(
  blocks: readonly B[],
  rules: readonly BuiltRule[],
  context: Context,
  days: Days,
  { pinned, phone }: { pinned: (block: B) => boolean; phone: (block: B) => boolean },
): B[] {
  const cuts = rules.filter((r) => r.effect === "can").flatMap((r) => cutsOf(r, context, days));
  if (cuts.length === 0) return [...blocks];
  return blocks.flatMap((block) => {
    if (pinned(block)) return [block];
    const span: [number, number] = [Date.parse(block.start), Date.parse(block.end)];
    let left: Moments = [span];
    for (const cut of cuts) {
      if (cut.frees(block, phone(block))) left = overlap(left, outside(cut.when, span));
    }
    if (left.length === 1 && left[0][0] === span[0] && left[0][1] === span[1]) return [block];
    return left.map(([start, end]) => ({
      ...block,
      start: new Date(start).toISOString(),
      end: new Date(end).toISOString(),
    }));
  });
}
