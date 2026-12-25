/**
 * Blind date (#311), the part nobody signed in can call: the database's
 * blind-dates job does, over pg_net, and proves it with the shared secret in
 * `x-sync-secret`, as push and rules-check. `do` is "run" (look at the answers
 * that are due, and on Sundays ask the groups) or "wake" (their phones, first).
 * The work goes on after a quick 202, as the database does not wait for it.
 */
import { blindGroups } from "../_shared/blindDates.ts";
import { catchUpWrites } from "../_shared/calendarWrites.ts";
import { afterResponse, HttpError, json, serve } from "../_shared/http.ts";
import { localAt } from "../_shared/personalRules.ts";
import { sameSecret } from "../_shared/pushQueue.ts";
import { encryptionKeyFromEnv } from "../_shared/secretBox.ts";
import { supabaseAdmin } from "../_shared/supabaseAdmin.ts";
import { DEFAULT_ZONE } from "../_shared/timezones.ts";
import { askGroups, lookAtAnswers, wakeGroups } from "./run.ts";

serve("blind-dates-run", async (req, body) => {
  const presented = req.headers.get("x-sync-secret");
  const expected = Deno.env.get("CALENDAR_SYNC_SECRET");
  if (!presented || !expected || !sameSecret(presented, expected)) {
    throw new HttpError(401, "Not allowed");
  }
  const db = supabaseAdmin();
  const groups = blindGroups();
  if (body.do === "wake") {
    afterResponse("blind dates, waking phones", () => wakeGroups(db, groups));
    return json({ queued: true }, 202);
  }
  const key = encryptionKeyFromEnv();
  afterResponse("blind dates", async () => {
    // The answers first: a question settled now makes room for the group's next.
    for (const proposalId of await lookAtAnswers(db, key)) {
      await catchUpWrites(db, key, { proposalId });
    }
    if (localAt(Date.now(), DEFAULT_ZONE).day.weekday === 7) await askGroups(db, groups);
  });
  return json({ queued: true }, 202);
});
