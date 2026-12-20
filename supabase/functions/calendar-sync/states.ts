/**
 * Deletes the days of people's states that have passed (#293): a state can be
 * about health or family, so its days are kept no longer than they are used
 * (_shared/ruleStates.ts). Run with the scheduled sync; `states_end` says whose
 * turn it is, so nearly every run reads nothing.
 */
import { storedBuilt } from "../_shared/builtRules.ts";
import { addDays, localAt } from "../_shared/personalRules.ts";
import { firstEnd, storedStates, withoutPast } from "../_shared/ruleStates.ts";
import type { Db } from "../_shared/supabaseAdmin.ts";
import { DEFAULT_ZONE } from "../_shared/timezones.ts";

const AT_A_TIME = 200;

export async function forgetPastStates(db: Pick<Db, "from">, now = Date.now()): Promise<number> {
  const yesterday = addDays(localAt(now, DEFAULT_ZONE).day, -1).iso;
  const { data, error } = await db
    .from("personal_rules")
    .select("profile_id, built, states, updated_at")
    .lt("states_end", yesterday)
    .limit(AT_A_TIME);
  if (error) throw error;
  for (const row of data ?? []) {
    const states = withoutPast(storedStates(row.states), storedBuilt(row.built), now);
    const { error: failed } = await db
      .from("personal_rules")
      .update({ states, states_end: firstEnd(states) })
      .eq("profile_id", row.profile_id)
      // Changed by its owner meanwhile: theirs stands, and the next run looks again.
      .eq("updated_at", row.updated_at);
    if (failed) throw failed;
  }
  return data?.length ?? 0;
}
