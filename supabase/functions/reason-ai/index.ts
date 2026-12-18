/**
 * Say why you can't (#66): why someone turned a vote's dates down, typed or
 * spoken, in; a short line for the suggester and maybe a rule or two out, for
 * the person to approve. See _shared/reasonAi.ts.
 *
 * POST { text } -> { reason: { kind, line }, rules, left }
 *
 * Signed-in people only. Each call takes one of the person's daily calls for
 * this skill. Nothing is stored here, and nothing is sent to anyone.
 */
import { requireCaller } from "../_shared/auth.ts";
import { runSkill } from "../_shared/ai.ts";
import { HttpError, serve } from "../_shared/http.ts";
import { langOf } from "../_shared/i18n.ts";
import {
  buildReasonMessage,
  readReasonText,
  REASON_MAX_TOKENS,
  REASON_SCHEMA,
  REASON_SYSTEM_PROMPT,
  reasonFromAnswer,
} from "../_shared/reasonAi.ts";
import { supabaseAdmin } from "../_shared/supabaseAdmin.ts";

serve("reason-ai", async (req, body) => {
  const db = supabaseAdmin();
  const caller = await requireCaller(req, db);

  const text = readReasonText(body);
  if (!text) throw new HttpError(400, "Say why in a few words.");

  const now = Date.now();
  const { result, userLeft } = await runSkill(db, caller.id, {
    skill: "reason-ai",
    system: REASON_SYSTEM_PROMPT,
    message: buildReasonMessage(text, langOf(req), now),
    schema: REASON_SCHEMA,
    read: (stopReason, answer) => reasonFromAnswer(stopReason, answer, now),
    maxTokens: REASON_MAX_TOKENS,
    retryIfCutOff: true,
    messages: {
      usedUp: "You've told us as much as you can today. Try again tomorrow.",
      allUsedUp: "AI is used up for today. Try again tomorrow.",
      unavailable: "We couldn't read that right now. Try again.",
      unreadable: "We couldn't make anything of that. Try saying it another way.",
    },
  });
  return { ...result, left: userLeft };
});
