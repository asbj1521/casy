import { useMemo } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";

import {
  blindDatesQuery,
  blindDatesQueryKey,
  sendBlindAnswer,
  type BlindDate,
} from "@/api/blindDates";
import { eventsQuery, type SuggestedEvent } from "@/api/events";
import { useAuth } from "@/context/auth";
import { blindHome, type BlindHome } from "@/lib/blindDates";

const NO_BLIND_DATES: BlindDate[] = [];
const NO_EVENTS: SuggestedEvent[] = [];

/**
 * Your blind dates (#311) as the home page and Mine aftaler show them. What
 * can't be read says nothing: they are something extra, never in the way.
 */
export function useBlindDates(): BlindHome & { list: BlindDate[] } {
  const userId = useAuth().user?.id ?? "";
  const { data: list = NO_BLIND_DATES, dataUpdatedAt } = useQuery({
    ...blindDatesQuery(userId),
    enabled: !!userId,
  });
  const { data: events = NO_EVENTS } = useQuery({ ...eventsQuery(userId), enabled: !!userId });
  return useMemo(
    () => ({ list, ...blindHome(list, events, dataUpdatedAt) }),
    [list, events, dataUpdatedAt],
  );
}

/**
 * Your secret answer (`answer`), or to "Er du med?" (`join`). The answer is
 * the list as it is now; a failure reads it again, since the usual cause is
 * that it has been settled meanwhile.
 */
export function useBlindAnswer(action: "answer" | "join", id: string) {
  const userId = useAuth().user?.id ?? "";
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: async (yes: boolean) => {
      const list = await sendBlindAnswer(action, id, yes);
      // A yes makes it an event of yours: there before it leaves this list.
      const events =
        action === "join" && yes
          ? await queryClient.fetchQuery({ ...eventsQuery(userId), staleTime: 0 })
          : null;
      queryClient.setQueryData(blindDatesQueryKey(userId), list);
      return events?.find((e) => e.blind?.id === id) ?? null;
    },
    onError: () => void queryClient.invalidateQueries({ queryKey: blindDatesQueryKey(userId) }),
  });
}
