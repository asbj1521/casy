import { CalendarCheck, CalendarSearch } from "lucide-react";

import GlassButton from "@/components/ui/GlassButton";
import { useT } from "@/i18n/lang";

/** Nothing to show: cancelled events are in no section, so this can follow a non-empty answer. */
export default function NoEvents() {
  const t = useT();
  // A phone plans from My calendar (#127): straight into its Planlæg sheet.
  // No card (#153): what it is, one line, and the way to plan, in glass.
  return (
    <div className="mt-16 flex flex-col items-center text-center">
      <CalendarCheck className="h-10 w-10 text-primary" />
      <p className="mt-3 text-[1.0625rem] font-semibold text-foreground">{t.events.emptyTitle}</p>
      <p className="mt-1 max-w-xs text-[0.9375rem] text-muted-foreground">
        {t.events.emptyBodyPhone}
      </p>
      <GlassButton icon={CalendarSearch} to="/?plan" className="mt-5">
        {t.planFromCalendar.button}
      </GlassButton>
    </div>
  );
}
