/**
 * Small helpers about connecting a calendar: whether anything is connected
 * yet, and the address parameter that opens the calendars with one provider
 * ready (?connect=).
 */
import type { CalendarConnectionStatus } from "@/api/calendars";
import type { CalendarProvider } from "@/types";

/** At least one account is linked and working (a failed or half-made one doesn't count). */
export function hasConnectedCalendar(connections: CalendarConnectionStatus[]): boolean {
  return connections.some((c) => c.status === "connected");
}

/** The address parameter that opens the calendars page with one provider ready. */
export const CONNECT_PARAM = "connect";

const PROVIDERS: readonly CalendarProvider[] = ["apple", "google", "outlook", "ics"];

/** The provider a link asked to have ready (?connect=apple), if it named a real one. */
export function readyProvider(params: URLSearchParams): CalendarProvider | null {
  const asked = params.get(CONNECT_PARAM);
  return PROVIDERS.find((p) => p === asked) ?? null;
}
