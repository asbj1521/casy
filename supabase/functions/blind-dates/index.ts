/**
 * Blind date (#311): the app asks a group to meet, and everyone answers in
 * secret. Every action answers the caller's own blind dates (list.ts), so a yes
 * and a no look the same from the outside too.
 *
 * - list: what they are asked about.
 * - answer: `id` and `yes`; it can be changed until it is settled. Kept
 *   encrypted (_shared/blindDates.ts) and never sent back to anybody.
 * - join: `id` and `yes`, to "Er du med?" once it has become something.
 */
import { requireCaller } from "../_shared/auth.ts";
import { sealAnswer } from "../_shared/blindDates.ts";
import { catchUpWrites } from "../_shared/calendarWrites.ts";
import { afterResponse, HttpError, requireString, serve } from "../_shared/http.ts";
import { langOf } from "../_shared/i18n.ts";
import { encryptionKeyFromEnv } from "../_shared/secretBox.ts";
import { supabaseAdmin } from "../_shared/supabaseAdmin.ts";
import { listBlindDates } from "./list.ts";

const ID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

serve("blind-dates", async (req, body) => {
  const action = requireString(body, "action");
  const db = supabaseAdmin();
  const { id: me } = await requireCaller(req, db);
  const list = async () => ({ blindDates: await listBlindDates(db, me, langOf(req)) });
  if (action === "list") return await list();

  if (action !== "answer" && action !== "join") {
    throw new HttpError(400, `Unknown action "${action}"`);
  }
  const id = requireString(body, "id");
  if (!ID.test(id)) throw new HttpError(400, "id must be a uuid");
  const { yes } = body;
  if (typeof yes !== "boolean") throw new HttpError(400, "yes must be true or false");
  const key = encryptionKeyFromEnv();

  const { data: taken, error } =
    action === "answer"
      ? await db.rpc("blind_answer", {
          p_id: id,
          p_profile_id: me,
          p_answer: await sealAnswer(id, me, yes, key),
        })
      : await db.rpc("blind_join", { p_id: id, p_profile_id: me, p_yes: yes });
  if (error) throw error;
  if (!taken) throw new HttpError(409, "It's too late to answer this one.", await list());

  if (action === "join" && yes) {
    // Into their own calendar, if they have that on.
    afterResponse("calendar writes after joining a blind date", async () => {
      const { data: event, error: readErr } = await db
        .from("event_proposals")
        .select("id")
        .eq("blind_id", id)
        .maybeSingle();
      if (readErr) throw readErr;
      if (event) await catchUpWrites(db, key, { proposalId: event.id as string });
    });
  }
  return await list();
});
