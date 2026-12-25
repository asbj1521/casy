/**
 * Blind date (#311): the app asks a group to meet, and everyone answers in
 * secret. Through the blind-dates function, whose every action answers your own
 * blind dates as they are now.
 */
import { queryOptions } from "@tanstack/react-query";

import { currentMessages } from "@/i18n/current";
import { callFunction } from "@/lib/supabaseFunctions";

/** One you are asked about, as only you are shown it. */
export interface BlindDate {
  id: string;
  group: { id: string; name: string; pictureUrl: string | null };
  start: string;
  end: string;
  /** `asking` until it is settled; `on` when it became something and you aren't in it yet. */
  state: "asking" | "on";
  /** Asking: whether you have answered. Never what, or that anybody else has. */
  answered?: boolean;
  /** Asking: whether everyone in the group can that day. */
  everyone?: boolean;
  /** Asking: those asked, you last. */
  people?: { profileId: string; name: string; isYou: boolean; avatarUrl?: string | null }[];
  /** On: how many are, never who. */
  going?: number;
}

export const blindDatesQueryKey = (userId: string) => ["blind-dates", userId] as const;

export const blindDatesQuery = (userId: string) =>
  queryOptions({
    queryKey: blindDatesQueryKey(userId),
    queryFn: async () => {
      const { blindDates } = await callFunction<{ blindDates: BlindDate[] }>("blind-dates", {
        body: { action: "list" },
        errorMessage: currentMessages().api.blindDates,
      });
      return blindDates;
    },
  });

/** Your secret answer (`answer`), or to "Er du med?" once it is on (`join`). */
export async function sendBlindAnswer(
  action: "answer" | "join",
  id: string,
  yes: boolean,
): Promise<BlindDate[]> {
  const { blindDates } = await callFunction<{ blindDates: BlindDate[] }>("blind-dates", {
    body: { action, id, yes },
    errorMessage: currentMessages().api.blindAnswer,
  });
  return blindDates;
}
