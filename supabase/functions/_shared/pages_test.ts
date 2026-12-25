import { assertEquals, assertRejects } from "jsr:@std/assert@1";

import { type Count, readPages } from "./pages.ts";

/** A table of `size` rows behind an API that never hands back more than 1,000. */
function table(size: number, error: unknown = null) {
  const asked: { from: number; counted: boolean }[] = [];
  const ask = (count: Count) => ({
    range: (from: number, to: number) => {
      asked.push({ from, counted: count !== undefined });
      const end = Math.min(size, to + 1, from + 1000);
      const data = Array.from({ length: Math.max(0, end - from) }, (_, i) => from + i);
      return Promise.resolve({ data, error, count: count ? size : null });
    },
  });
  return { ask, asked };
}

Deno.test("every row comes back, once and in order, however many there are", async () => {
  for (const size of [0, 1, 999, 1000, 1001, 4321]) {
    const { rows, truncated } = await readPages<number>(table(size).ask);
    assertEquals(rows, [...Array(size).keys()]);
    assertEquals(truncated, false);
  }
});

Deno.test(
  "only the first page asks how many there are, and few rows are one question",
  async () => {
    const few = table(12);
    await readPages(few.ask);
    assertEquals(few.asked, [{ from: 0, counted: true }]);
    const many = table(2500);
    await readPages(many.ask);
    assertEquals(
      many.asked.map((a) => [a.from, a.counted]),
      [
        [0, true],
        [1000, false],
        [2000, false],
      ],
    );
  },
);

Deno.test("no more than the most pages are read, and it says so", async () => {
  const { rows, truncated } = await readPages<number>(table(2500).ask, 2);
  assertEquals([rows.length, truncated], [2000, true]);
  assertEquals((await readPages(table(2000).ask, 2)).truncated, false);
});

Deno.test("a question that fails is an error, never fewer rows", async () => {
  await assertRejects(() => readPages(table(5, new Error("no")).ask), Error, "no");
});
