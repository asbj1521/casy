import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";

import {
  answerEventAsk,
  eventAsksQuery,
  eventAsksQueryKey,
  eventsQuery,
  type EventAsk,
} from "@/api/events";
import { useAuth } from "@/context/auth";

const NONE: EventAsk[] = [];

/** The events you are asked to (#342). What can't be read says nothing. */
export function useEventAsks(): EventAsk[] {
  const userId = useAuth().user?.id ?? "";
  const { data = NONE } = useQuery({ ...eventAsksQuery(userId), enabled: !!userId });
  return data;
}

/**
 * Your answer to one. A yes makes it an event of yours, there before it leaves this list; a
 * failure reads the list again, as the usual cause is that it was called off or moved.
 */
export function useAskAnswer(id: string) {
  const userId = useAuth().user?.id ?? "";
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: async (yes: boolean) => {
      const asks = await answerEventAsk(id, yes);
      if (yes) await queryClient.fetchQuery({ ...eventsQuery(userId), staleTime: 0 });
      queryClient.setQueryData(eventAsksQueryKey(userId), asks);
    },
    onError: () => void queryClient.invalidateQueries({ queryKey: eventAsksQueryKey(userId) }),
  });
}
