/**
 * Something new at the same time as an event whose date is set (#343): what of
 * someone's busy time during the event wasn't there when the date was set.
 * Only times are compared, as that is all there is. calendar-sync/clashes.ts
 * reads and writes; the event_clashes table says what is kept.
 */

/** Busy time as [start, end), in epoch ms. */
export type Span = [number, number];

/** Less than this in all is no clash: a meeting that runs a little into the dinner. */
export const CLASH_FROM_MS = 15 * 60_000;

/** The blocks during the event, joined where they meet and cut to it, soonest first. */
export function during(event: Span, blocks: readonly { start: string; end: string }[]): Span[] {
  const inside = blocks
    .map((b): Span => [
      Math.max(event[0], Date.parse(b.start)),
      Math.min(event[1], Date.parse(b.end)),
    ])
    .filter(([start, end]) => end > start)
    .sort((a, b) => a[0] - b[0]);
  const out: Span[] = [];
  for (const [start, end] of inside) {
    const last = out.at(-1);
    if (last && start <= last[1]) last[1] = Math.max(last[1], end);
    else out.push([start, end]);
  }
  return out;
}

/** Whether `now` takes time of the event that `before` left free. Both from `during`. */
export function somethingNew(now: readonly Span[], before: readonly Span[]): boolean {
  let fresh = 0;
  for (const [start, end] of now) {
    const known = before.reduce(
      (sum, b) => sum + Math.max(0, Math.min(end, b[1]) - Math.max(start, b[0])),
      0,
    );
    fresh += end - start - known;
  }
  return fresh >= CLASH_FROM_MS;
}

/** What is kept of someone's busy time, read back; anything else is nothing. */
export function storedSpans(raw: unknown): Span[] {
  if (!Array.isArray(raw)) return [];
  return raw.filter(
    (s): s is Span => Array.isArray(s) && s.length === 2 && s.every((n) => Number.isFinite(n)),
  );
}

export interface Known {
  seen: Span[];
  settled: boolean;
  told: boolean;
}

/**
 * What to do about one person. Until every calendar of theirs has been read since the date
 * was set (`read`), what is there is only remembered: they said yes with it in view.
 */
export function judge(
  now: Span[],
  known: Known | null,
  read: boolean,
):
  { do: "remember"; settled: boolean } | { do: "tell" } | { do: "mark"; clashing: boolean } | null {
  if (!known?.settled) return { do: "remember", settled: read };
  const clashing = somethingNew(now, known.seen);
  if (known.told) return { do: "mark", clashing };
  return clashing ? { do: "tell" } : null;
}
