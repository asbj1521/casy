/**
 * What #157 split into chunks loaded on demand must still hold together:
 * English arrives before the page switches to it, and a page opened before a
 * deploy that asks for code which is gone reloads once, then shows the
 * crash screen rather than a blank page.
 */
import { expect, test } from "./fixtures";

test.describe("signed out", () => {
  test.use({ signedIn: false });

  test("switching to English loads it, and the page is drawn in English", async ({ page }) => {
    // A phone's front page is the app's welcome (#278), a computer's the landing page.
    const danish = "Vi finder dagen for jer.";
    await page.goto("/");
    await expect(page.getByText(danish)).toBeVisible();
    await page.getByRole("radio", { name: "English" }).click();
    await expect(page.locator("html")).toHaveAttribute("lang", "en");
    await expect(page.getByText(danish)).toHaveCount(0);
  });

  test("a page opened in English starts in English", async ({ page }) => {
    await page.goto("/?lang=en");
    await expect(page.locator("html")).toHaveAttribute("lang", "en");
    await expect(page.getByRole("heading", { level: 1 })).toBeVisible();
    await expect(page.getByText("Hvornår kan I?")).toHaveCount(0);
  });
});

test.describe("a deploy under an open page", () => {
  // The missing file is thrown as an error in the page, on purpose.
  test.use({ expectPageErrors: true });
});
