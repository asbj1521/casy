import { Navigate, useLocation } from "react-router-dom";

/**
 * Connecting and managing calendars' old address (/calendar-overview/accounts):
 * the Kalendere sheet on the home page has it (#219), so it leads there, what
 * the link carried kept. Coming back from Google or Outlook lands here too.
 */
export default function CalendarAccounts() {
  const { search } = useLocation();
  const params = new URLSearchParams(search);
  params.set("calendars", "accounts");
  return <Navigate to={`/?${params}`} replace />;
}
