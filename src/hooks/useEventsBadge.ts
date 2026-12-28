import { useQuery } from "@tanstack/react-query";

import { eventsQuery, needsYourAnswer } from "@/api/events";
import { useBlindDates } from "@/hooks/useBlindDates";
import { useEventAsks } from "@/hooks/useEventAsks";
import { useAuth } from "@/context/auth";

/**
 * The number on My events, in the header and on the home page's Aftaler button: the votes
 * with dates still waiting for your answer, the blind dates on without you (#311) and the
 * events you are asked to (#342).
 */
export function useEventsBadge(): number | undefined {
  const { user } = useAuth();
  const { data: events } = useQuery({ ...eventsQuery(user?.id ?? ""), enabled: !!user });
  const { joinable } = useBlindDates();
  const asks = useEventAsks();
  return events && events.filter((e) => needsYourAnswer(e)).length + joinable.length + asks.length;
}
