import { useT } from "@/i18n/lang";

/** How many wait for an answer, at the end of a list row; nothing when none do. */
export default function WaitingCount({ count }: { count: number }) {
  const t = useT();
  if (count === 0) return null;
  return (
    <span
      aria-label={t.nav.waitingForAnswer(count)}
      className="flex h-5 min-w-5 items-center justify-center rounded-full bg-primary px-1.5 text-xs font-semibold leading-none text-primary-foreground"
    >
      {count}
    </span>
  );
}
