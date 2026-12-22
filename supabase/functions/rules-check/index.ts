/**
 * Once a day: the dates coming closer against the rules of those going (#296,
 * events/ruleNotes.ts), for what someone wanted to be asked or told, and the
 * groups it has been a while since for those whose rules find a day (#299,
 * events/nudges.ts).
 *
 * Only the database calls it (the rules-check job, over pg_net), and proves it
 * is the database with the shared secret in `x-sync-secret`, as push does. The
 * work goes on after a quick 202, as the database does not wait for the result.
 */
import { afterResponse, HttpError, json, serve } from "../_shared/http.ts";
import { sameSecret } from "../_shared/pushQueue.ts";
import { supabaseAdmin } from "../_shared/supabaseAdmin.ts";
import { checkNudges } from "../events/nudges.ts";
import { checkNearDates } from "../events/ruleNotes.ts";

serve("rules-check", async (req) => {
  const presented = req.headers.get("x-sync-secret");
  const expected = Deno.env.get("CALENDAR_SYNC_SECRET");
  if (!presented || !expected || !sameSecret(presented, expected)) {
    throw new HttpError(401, "Not allowed");
  }
  const db = supabaseAdmin();
  afterResponse("rules check", async () => {
    const told = await checkNearDates(db);
    if (told > 0) console.log(`rules check: ${told} told`);
  });
  afterResponse("nudges", async () => {
    const told = await checkNudges(db);
    if (told > 0) console.log(`nudges: ${told} told`);
  });
  return json({ queued: true }, 202);
});
