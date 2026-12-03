/**
 * The site's footer (how it works, terms, privacy): only while signed out.
 * Signed in, the profile lists the same
 * links, and a footer under a short page showed up above the tab bar on some
 * pages and not on others.
 */
import { expect, test } from "./fixtures";

const PRIVACY = { name: "Privatliv", exact: true };

test.describe("signed in", () => {
  test("a phone has none, whatever the page, and the profile has the links", async ({ page }) => {
    for (const path of ["/groups", "/events", "/"]) {
      await page.goto(path);
      await expect(
        page
          .getByRole("main")
          .or(page.getByRole("dialog"))
          .or(page.getByRole("button", { name: "Planlæg" }))
          .first(),
      ).toBeVisible();
      await expect(page.getByRole("contentinfo")).toHaveCount(0);
    }
    await page.goto("/profile");
    await expect(page.getByRole("link", { name: "Privatliv" })).toBeVisible();
  });
});

test.describe("signed out", () => {
  test.use({ signedIn: false });

  test("the home page has the privacy link: on the welcome (#278)", async ({ page }) => {
    await page.goto("/");
    const area = page.getByRole("main");
    await expect(area.getByRole("link", PRIVACY)).toBeVisible();
  });
});
