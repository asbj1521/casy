import type { CSSProperties, ReactNode } from "react";

import { blindLines, blindRingPath, type BlindMark } from "@/lib/blindDates";
import { cn } from "@/lib/utils";

const WIDTH = 2.2;

/**
 * A day with a blind date's ring round its number (#311): a line for each of
 * those asked, whole once it is on. While it knocks the ring winds back and
 * clicks one line round, and as it lands the day bumps and a thin ring spreads
 * out of it (index.css, `blind-`); the number stays upright. The month's day
 * and the pill's have the same animation from the same moment. With no `mark`
 * only the number.
 */
export default function BlindRing({
  mark,
  size = 32,
  knocking = false,
  children,
}: {
  mark?: BlindMark;
  size?: number;
  knocking?: boolean;
  children: ReactNode;
}) {
  if (!mark) return children;
  const knocks = knocking && mark.knocks;
  return (
    <span
      data-knocks={knocks || undefined}
      className={cn(
        "relative flex shrink-0 items-center justify-center",
        knocks && "animate-blind-bump",
      )}
      style={{ width: size, height: size }}
    >
      <span
        aria-hidden
        className={cn(
          "absolute inset-0 rounded-full border-[1.5px] border-primary opacity-0",
          knocks && "animate-blind-spread",
        )}
      />
      <svg
        aria-hidden
        viewBox={`0 0 ${size} ${size}`}
        className={cn(
          "pointer-events-none absolute inset-0 h-full w-full text-primary",
          knocks && "animate-blind-turn",
        )}
        style={{ "--blind-step": `${360 / blindLines(mark.lines)}deg` } as CSSProperties}
      >
        <path
          d={blindRingPath(mark, size, WIDTH)}
          fill="none"
          stroke="currentColor"
          strokeWidth={WIDTH}
          strokeLinecap="round"
        />
      </svg>
      <span className="relative flex">{children}</span>
    </span>
  );
}
