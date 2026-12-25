/**
 * Reading more rows than the database's API hands back at once (#324). It
 * gives at most 1,000 per question, and says nothing when some are missing:
 * whatever can grow past that as people join is read here. Rows embedded in
 * others aren't counted.
 */

/** PostgREST's row cap per request (max_rows). */
export const PAGE_SIZE = 1000;

/** What the first page adds to its question: how many rows there are in all. */
export type Count = { count: "exact" } | undefined;

interface Question {
  range(
    from: number,
    to: number,
  ): PromiseLike<{ data: unknown; error: unknown; count: number | null }>;
}

/**
 * Every row `ask` finds, or those of the first `maxPages` pages, and then
 * `truncated` is true. The first page says how many rows there are, so all the
 * others are asked for at once. `ask` gives `count` on to its select and sorts
 * by something no two rows share, or a row could be on two pages or on none.
 */
export async function readPages<Row>(
  ask: (count: Count) => Question,
  maxPages = Infinity,
): Promise<{ rows: Row[]; truncated: boolean }> {
  const read = async (page: number) => {
    const { data, error, count } = await ask(page === 0 ? { count: "exact" } : undefined).range(
      page * PAGE_SIZE,
      (page + 1) * PAGE_SIZE - 1,
    );
    if (error) throw error;
    return { rows: (data ?? []) as Row[], count };
  };
  const first = await read(0);
  const needed = Math.ceil((first.count ?? first.rows.length) / PAGE_SIZE);
  const more = Math.max(0, Math.min(needed, maxPages) - 1);
  const rest = await Promise.all(Array.from({ length: more }, (_, i) => read(i + 1)));
  return { rows: [first, ...rest].flatMap((p) => p.rows), truncated: needed > maxPages };
}
