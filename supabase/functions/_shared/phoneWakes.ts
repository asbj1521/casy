/**
 * Waking phones so their calendars are fresh (#309). Only the phone can read
 * its calendars, so someone planning with a friend who hasn't opened the app
 * for a while searched old busy times. The groups function's `refresh` wakes
 * those phones with a notification nobody sees; the app reads the calendars
 * and sends them by itself (calendar-phone, with `woken`).
 *
 * Which phones, and how often at most, is claim_phone_wakes()'s to say (the
 * wake_phones migration). Apple promises nothing: a phone in Low Power Mode,
 * with background refresh off or with the app swiped away isn't woken, so
 * nobody waits for an answer. Whoever has a calendar more than two days old
 * is asked to open the app instead (ask_to_open(), in the database).
 */
import { type ApnsKey, apnsKeyFromEnv, deliverWake } from "./apns.ts";
import type { Db } from "./supabaseAdmin.ts";

interface PhoneToWake {
  id: string;
  token: string;
  environment: "production" | "sandbox" | null;
}

/** Wake these phones, all at once. Answers how many Apple took. */
export async function wake(db: Db, phones: PhoneToWake[], key: ApnsKey): Promise<number> {
  const took = await Promise.all(
    phones.map(async (phone) => {
      const outcome = await deliverWake(phone.token, phone.environment, key);
      if (outcome.result === "failed") {
        console.warn(`waking the phone of connection ${phone.id} failed: ${outcome.reason}`);
        return false;
      }
      const next =
        outcome.result === "gone"
          ? // The app is gone from it, or its address was replaced: the next send brings the new one.
            { wake_token: null, wake_environment: null }
          : outcome.environment !== phone.environment
            ? { wake_environment: outcome.environment }
            : null;
      if (next) {
        const { error } = await db
          .from("calendar_connections")
          .update(next)
          .eq("id", phone.id)
          .eq("wake_token", phone.token);
        if (error) console.error(`connection ${phone.id}: the wake's outcome wasn't kept`, error);
      }
      return outcome.result === "sent";
    }),
  );
  return took.filter(Boolean).length;
}

/**
 * The phones among these people's that are due, woken. Answers how many Apple
 * took; whatever goes wrong here, the caller's refresh goes on without it.
 */
export async function wakePhones(
  db: Db,
  profileIds: string[],
  readKey: () => ApnsKey = apnsKeyFromEnv,
): Promise<number> {
  try {
    const { data, error } = await db.rpc("claim_phone_wakes", { p_profile_ids: profileIds });
    if (error) throw error;
    const phones = (data ?? []) as PhoneToWake[];
    return phones.length === 0 ? 0 : await wake(db, phones, readKey());
  } catch (err) {
    console.error("waking phones failed", err);
    return 0;
  }
}
