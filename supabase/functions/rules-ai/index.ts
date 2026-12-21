/**
 * Say your rules (#66, #292): what someone wants for their own time, typed or
 * spoken, in; rules and available windows out, for them to check before
 * anything is saved (account's rules-set, built-set and available-set).
 *
 * POST { text, earlier?, current?, built: true }
 *   -> { rules, windows, built, states, message, alternatives, doubt, left }
 * For an app that knows rules built from tests: read three times and compared
 * (_shared/builtRulesAi.ts). `alternatives` holds every reading when they
 * differ, the most common first, for the person to pick from, and `doubt` a
 * time they don't treat the same. `built` are rules in words, with their days,
 * and `states` what they ask about that no calendar holds (#293); only an app
 * that sends `states: true` gets any.
 *
 * POST { text, earlier?, current? } -> { rules, windows, message, left }
 * For an older app: the fixed kinds only (_shared/rulesAi.ts).
 *
 * Signed-in people only. Each call takes one of the person's daily calls for
 * this skill (runSkill in _shared/ai.ts). Nothing is stored here.
 */
import { runSkill, runSkillTimes } from "../_shared/ai.ts";
import { requireCaller } from "../_shared/auth.ts";
import {
  BUILT_MAX_TOKENS,
  BUILT_SCHEMA,
  BUILT_SYSTEM_PROMPT,
  buildBuiltMessage,
  compare,
  marked,
  readBuiltRequest,
  type Reading,
  READINGS,
  readReading,
  remark,
  settled,
  statesWith,
} from "../_shared/builtRulesAi.ts";
import { HttpError, serve } from "../_shared/http.ts";
import { langOf } from "../_shared/i18n.ts";
import {
  buildRulesMessage,
  readRulesRequest,
  RULES_MAX_TOKENS,
  RULES_SCHEMA,
  RULES_SYSTEM_PROMPT,
  rulesFromAnswer,
} from "../_shared/rulesAi.ts";
import { contextsIn, namesIn, ruleWorld } from "../_shared/ruleWorld.ts";
import { daysAhead, said, saidState } from "../_shared/saidRule.ts";
import { supabaseAdmin } from "../_shared/supabaseAdmin.ts";

const EMPTY = "Say what you want for your time in a few words.";
const MESSAGES = {
  usedUp: "You've told us as much as you can today. Try again tomorrow.",
  allUsedUp: "AI is used up for today. Try again tomorrow.",
  unavailable: "We couldn't read that right now. Try again.",
  unreadable: "We couldn't make a rule of that. Try saying it another way.",
};

serve("rules-ai", async (req, body) => {
  const db = supabaseAdmin();
  const caller = await requireCaller(req, db);
  const lang = langOf(req);
  const now = Date.now();

  if (body.built === true) {
    const read = readBuiltRequest(body);
    if (!read) throw new HttpError(400, EMPTY);
    const world = await ruleWorld(db, caller.id);
    // Their groups by number, never by name.
    const { request, ids } = marked(read, world);
    const groupIds = new Set(world.groups.map((g) => g.id));
    const { results, userLeft } = await runSkillTimes(
      db,
      caller.id,
      {
        skill: "rules-ai",
        system: BUILT_SYSTEM_PROMPT,
        message: buildBuiltMessage(request, lang, now, ids, groupIds),
        schema: BUILT_SCHEMA,
        read: (stopReason, text) => readReading(stopReason, text, world, ids, now, request),
        maxTokens: BUILT_MAX_TOKENS,
        effort: "medium",
        messages: MESSAGES,
      },
      READINGS,
    );
    const { readings, doubt } = compare(results, world, now);
    const days = daysAhead(now);
    const shown = (reading: Reading) => {
      const { built, rules, windows, states } = settled(reading);
      const told = { ...world, states: statesWith(world, reading) };
      return {
        rules,
        windows,
        built: built.map((r) => said(r, namesIn(told), contextsIn(told, now), now, lang, days)),
        states: states.map((s) => saidState(s, built, now, lang, days, world.winterWeek)),
        message: remark(reading, lang),
      };
    };
    const answer = shown(readings[0]);
    const nothing =
      answer.rules.length + answer.windows.length + answer.built.length + answer.states.length ===
      0;
    if (nothing && answer.message === null) throw new HttpError(422, MESSAGES.unreadable);
    return {
      ...answer,
      alternatives: readings.length > 1 ? readings.map(shown) : [],
      doubt,
      left: userLeft,
    };
  }

  const request = readRulesRequest(body);
  if (!request) throw new HttpError(400, EMPTY);
  const { result, userLeft } = await runSkill(db, caller.id, {
    skill: "rules-ai",
    system: RULES_SYSTEM_PROMPT,
    message: buildRulesMessage(request, lang, now),
    schema: RULES_SCHEMA,
    read: (stopReason, text) => rulesFromAnswer(stopReason, text, now),
    maxTokens: RULES_MAX_TOKENS,
    retryIfCutOff: true,
    messages: MESSAGES,
  });
  return { ...result, left: userLeft };
});
