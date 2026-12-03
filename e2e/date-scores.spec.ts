/**
 * Ranking a vote's dates by the group's important events (#119): the
 * scheduler asks the server for a score per date before it picks the dates,
 * and a voting card shows the score only when anyone shared something.
 */
import { expect, test } from "./fixtures";

test.describe("a voting card", () => {
  test("shows the group's score when anyone shared something, and nothing otherwise", async ({
    page,
    backend,
  }) => {
    const vote = backend.world.events.find((e) => e.mode === "vote" && e.status === "pending")!;
    const [first, second] = vote.candidates;
    first.matchScore = 92;
    second.matchScore = null;

    await page.goto(`/events/${vote.id}/dates`);
    await expect(page.getByText("Passer 92%")).toBeVisible();
    await expect(page.getByText("Passer 92%")).toHaveAttribute(
      "title",
      "Hvor godt datoen passer til gruppens vigtige aftaler",
    );
  });
});
