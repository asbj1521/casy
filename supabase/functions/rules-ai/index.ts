/**
 * Say your rules (#66): what someone wants for their own time, typed or
 * spoken, in; rules and available windows out, for them to check before
 * anything is saved (account's rules-set and available-set). See
 * _shared/rulesAi.ts for what is sent and how the answer is checked.
 *
 * POST { text, earlier?, current? } -> { rules, windows, message, left }
 *
 * Signed-in people only. Each call takes one of the person's daily calls for
 * this skill (runSkill in _shared/ai.ts). Nothing is stored here.
 */
import { requireCaller } from "../_shared/auth.ts";
import { runSkill } from "../_shared/ai.ts";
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
import { supabaseAdmin } from "../_shared/supabaseAdmin.ts";

serve("rules-ai", async (req, body) => {
  const db = supabaseAdmin();
  const caller = await requireCaller(req, db);

  const request = readRulesRequest(body);
  if (!request) throw new HttpError(400, "Say what you want for your time in a few words.");

  const now = Date.now();
  const { result, userLeft } = await runSkill(db, caller.id, {
    skill: "rules-ai",
    system: RULES_SYSTEM_PROMPT,
    message: buildRulesMessage(request, langOf(req), now),
    schema: RULES_SCHEMA,
    read: (stopReason, text) => rulesFromAnswer(stopReason, text, now),
    maxTokens: RULES_MAX_TOKENS,
    retryIfCutOff: true,
    messages: {
      usedUp: "You've told us as much as you can today. Try again tomorrow.",
      allUsedUp: "AI is used up for today. Try again tomorrow.",
      unavailable: "We couldn't read that right now. Try again.",
      unreadable: "We couldn't make a rule of that. Try saying it another way.",
    },
  });
  return { ...result, left: userLeft };
});
