import { lazy, Suspense } from "react";
import { Navigate, useLocation } from "react-router-dom";

import { useDocumentTitle } from "@/hooks/useDocumentTitle";
import { useT } from "@/i18n/lang";
import { loadPage } from "@/pages/lazyPages";

const PhoneCalendar = lazy(loadPage.phoneCalendar);

/**
 * My calendar: your own busy time drawn like the iPhone's month view
 * (PhoneCalendar, #104), with the calendars and how each counts in a sheet.
 * It is the home page (#169), at /, and its old address (/calendar-overview)
 * leads there, sheets (?plan, ?calendars) and all. The AI's yes is asked by
 * the home page itself, after the import card (#205).
 */
export default function CalendarOverview() {
  const t = useT();
  useDocumentTitle(t.nav.home);
  const { pathname, search } = useLocation();
  if (pathname !== "/") return <Navigate to={{ pathname: "/", search }} replace />;
  return (
    <Suspense fallback={<div className="min-h-screen bg-background" />}>
      <PhoneCalendar />
    </Suspense>
  );
}
