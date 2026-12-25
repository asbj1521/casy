/** What blind date's two screens (#311) are made of: BlindSheet and BlindJoinScreen. */
import type { ReactNode } from "react";
import { EyeOff } from "lucide-react";

import { useLang } from "@/i18n/lang";
import { formatLongDate, monthName, weekdayShortName } from "@/lib/format";
import { cn } from "@/lib/utils";
import { APP_TIME_ZONE, localDate } from "@/lib/zone";

/** The leaf's size and corners, its other side's too. */
export const LEAF = "h-[148px] w-[132px] rounded-[30px]";

/** A day as a leaf of a tear-off calendar: "FRE", 8, "januar". */
export function BlindLeaf({ start }: { start: string }) {
  const { lang } = useLang();
  const at = Date.parse(start);
  return (
    <div
      role="img"
      aria-label={formatLongDate(start, lang)}
      className={cn(
        LEAF,
        "flex flex-col items-center justify-center border bg-card shadow-[0_8px_24px_rgba(0,0,0,0.12)]",
      )}
    >
      <span className="text-[17px] font-bold uppercase leading-none tracking-[1px] text-primary">
        {weekdayShortName(at, lang).replace(".", "")}
      </span>
      <span className="text-[70px] font-semibold leading-[76px] tracking-[-2px] text-foreground">
        {localDate(at, APP_TIME_ZONE).day}
      </span>
      <span className="text-[15px] leading-none text-muted-foreground">{monthName(at, lang)}</span>
    </div>
  );
}

export function BlindHeading({ children }: { children: ReactNode }) {
  return (
    <h3 className="text-[1.75rem] font-bold leading-tight tracking-[-0.025em] text-foreground">
      {children}
    </h3>
  );
}

/** What stays hidden, small under the buttons. */
export function BlindNote({ children }: { children: ReactNode }) {
  return (
    <p className="mt-3.5 flex w-full items-start gap-2 px-2 text-left text-[0.8125rem] text-muted-foreground">
      <EyeOff aria-hidden className="mt-0.5 h-4 w-4 shrink-0" />
      {children}
    </p>
  );
}
