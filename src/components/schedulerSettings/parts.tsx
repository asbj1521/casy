/** The scheduler settings' shared pickers and helpers (#160), used by all three layouts. */
import { Minus, Plus } from "lucide-react";

import { useT } from "@/i18n/lang";
import { haptic } from "@/lib/haptics";
import { cn } from "@/lib/utils";

/** A value you step through with minus and plus, never opening a menu. */
export function Stepper({
  value,
  values,
  format,
  onChange,
  lessLabel,
  moreLabel,
  fill = false,
  inRow = false,
  pressed = null,
}: {
  value: number;
  values: number[];
  format: (v: number) => string;
  onChange: (v: number) => void;
  lessLabel: string;
  moreLabel: string;
  /** As wide as its cell, the value centred between the buttons (the phone's flow). */
  fill?: boolean;
  /** At the end of a list row, no box: orange minus and plus (the Planlæg sheet, #173). */
  inRow?: boolean;
  /** A button being pressed by Casy as it fills the sheet in (#173). */
  pressed?: "less" | "more" | null;
}) {
  const i = values.indexOf(value);
  const step = (d: number) => {
    const next = values[i + d];
    if (next === undefined) return;
    haptic("select");
    onChange(next);
  };
  return (
    <div
      className={cn(
        "flex items-center",
        inRow ? "h-9" : "h-12 rounded-xl border bg-card",
        fill && "w-full justify-between",
      )}
    >
      <button
        type="button"
        onClick={() => step(-1)}
        disabled={i <= 0}
        aria-label={lessLabel}
        className={cn(
          "hit flex h-full w-10 items-center justify-center transition disabled:opacity-30",
          inRow ? "rounded-full text-primary" : "rounded-l-xl text-foreground hover:bg-secondary",
          pressed === "less" && "scale-110 bg-primary/15",
        )}
      >
        <Minus className="h-4 w-4" />
      </button>
      <span
        className={cn(
          "whitespace-nowrap text-center",
          // In a row, the same as the other rows' values.
          inRow
            ? "min-w-[3rem] text-sm text-muted-foreground"
            : "min-w-[4.5rem] text-base font-bold text-foreground",
        )}
      >
        {format(value)}
      </span>
      <button
        type="button"
        onClick={() => step(1)}
        disabled={i < 0 || i >= values.length - 1}
        aria-label={moreLabel}
        className={cn(
          "hit flex h-full w-10 items-center justify-center transition disabled:opacity-30",
          inRow ? "rounded-full text-primary" : "rounded-r-xl text-foreground hover:bg-secondary",
          pressed === "more" && "scale-110 bg-primary/15",
        )}
      >
        <Plus className="h-4 w-4" />
      </button>
    </div>
  );
}

/** Meeting or Tur / ferie, as two halves of one control. */
export function KindChoice({
  multiDay,
  onChange,
  fill = false,
}: {
  multiDay: boolean;
  onChange: (multiDay: boolean) => void;
  /** Two equal halves across the whole width (the phone's flow). */
  fill?: boolean;
}) {
  const t = useT();
  return (
    <div
      role="radiogroup"
      aria-label={t.settingsPanel.kind}
      className="flex h-12 items-center gap-1 rounded-xl border bg-secondary/60 p-1"
    >
      {[false, true].map((value) => (
        <button
          key={String(value)}
          type="button"
          role="radio"
          aria-checked={multiDay === value}
          onClick={() => onChange(value)}
          className={cn(
            "h-full whitespace-nowrap rounded-lg px-4 text-base font-bold transition-colors",
            fill && "flex-1",
            multiDay === value
              ? "bg-card text-foreground shadow-sm"
              : "text-muted-foreground hover:text-foreground",
          )}
        >
          {value ? t.settingsPanel.trip : t.settingsPanel.meeting}
        </button>
      ))}
    </div>
  );
}
