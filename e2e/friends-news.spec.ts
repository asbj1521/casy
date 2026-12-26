/**
 * Being told that people find each other by name (#334): what is new for an account from
 * before friends, the name to be found by for a new one, and nobody found before it.
 */
import { expect, test } from "./fixtures";
import type { FakeBackend } from "./backend";

const NEWS = "Nyt: venner";
const NAME = "Så dine venner kan finde dig";
const said = (backend: FakeBackend, action: string) =>
  backend.calls.filter((c) => c.body.action === action).map((c) => c.body);
const untold = (backend: FakeBackend, before: boolean) => {
  backend.world.findable = false;
  backend.world.beforeFriends = before;
};

test("an account from before is told what is new, once, with one way on", async ({
  page,
  backend,
}) => {
  untold(backend, true);
  backend.world.aiConsent = false;
  await page.goto("/");
  const news = page.getByRole("dialog", { name: NEWS });
  await expect(news.getByText("Emil, Freja og 3 andre er nu dine venner")).toBeVisible();
  await expect(news.getByText("Søg efter dine venner")).toBeVisible();
  await expect(news.getByRole("link", { name: "privatlivspolitikken" })).toHaveAttribute(
    "href",
    "/privacy",
  );
  // Nothing puts it away, and nobody is found before the button.
  await expect(news.getByRole("button")).toHaveText(["Fortsæt"]);
  await page.keyboard.press("Escape");
  await page.mouse.click(195, 20);
  await expect(news).toBeVisible();
  expect(said(backend, "be-found")).toHaveLength(0);
  await news.getByRole("button", { name: "Fortsæt" }).click();
  await expect(news).toBeHidden();
  expect(backend.world.findable).toBe(true);
  // The name is as it was, and the AI's question waits for another visit.
  expect(said(backend, "set-name")).toHaveLength(0);
  await page.waitForTimeout(1500);
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await page.reload();
  await expect(page.getByRole("dialog", { name: "Slå AI til?" })).toBeVisible();
  await expect(news).toBeHidden();
});

test("only friends you are in a group with are said to be new", async ({ page, backend }) => {
  untold(backend, true);
  backend.world.friends = [
    { profileId: "p-past", name: "Tilde", share: "on" },
    { profileId: "p-jonas", name: "Jonas", share: "on" },
    { profileId: "p-sara", name: "Sara", share: "asked" },
  ];
  await page.goto("/");
  await expect(page.getByText("Jonas er nu din ven")).toBeVisible();
});

test("without a friend it only says what is new, and asks for a missing name", async ({
  page,
  backend,
}) => {
  untold(backend, true);
  backend.world.friends = [];
  backend.world.unnamed = true;
  await page.goto("/");
  const news = page.getByRole("dialog", { name: NEWS });
  await expect(news.getByText("Søg efter dine venner")).toBeVisible();
  await expect(news.getByText("I er i gruppe sammen")).toHaveCount(0);
  const next = news.getByRole("button", { name: "Fortsæt" });
  await expect(next).toBeDisabled();
  await news.getByRole("textbox", { name: "Dit navn" }).fill("Mia Jensen");
  await next.click();
  await expect(news).toBeHidden();
  expect(said(backend, "set-name")).toMatchObject([{ name: "Mia Jensen" }]);
  expect(backend.world.findable).toBe(true);
});

test("a new account sees the name it is found by, and can change it", async ({ page, backend }) => {
  untold(backend, false);
  await page.goto("/");
  const sheet = page.getByRole("dialog", { name: NAME });
  const name = sheet.getByRole("textbox", { name: "Dit navn" });
  await expect(name).toHaveValue("Mia Jensen");
  await expect(sheet.getByRole("button", { name: "Tilføj profilbillede" })).toBeVisible();
  await expect(page.getByText("er nu dine venner")).toHaveCount(0);
  await name.fill(" ");
  await expect(sheet.getByRole("button", { name: "Fortsæt" })).toBeDisabled();
  await name.fill("Mia J");
  await name.press("Enter");
  await expect(sheet).toBeHidden();
  expect(said(backend, "set-name")).toMatchObject([{ name: "Mia J" }]);
  expect(said(backend, "be-found")).toHaveLength(1);
});

test("a failure can be put away, and it is asked again next time", async ({ page, backend }) => {
  untold(backend, true);
  await page.route(/functions\/v1\/groups/, (route) =>
    route.request().postData()?.includes("be-found")
      ? route.fulfill({
          status: 500,
          headers: { "access-control-allow-origin": "*" },
          json: {},
        })
      : route.fallback(),
  );
  await page.goto("/");
  const news = page.getByRole("dialog", { name: NEWS });
  await news.getByRole("button", { name: "Fortsæt" }).click();
  await expect(news.getByText("Vi kunne ikke gemme det. Prøv igen.")).toBeVisible();
  await news.getByRole("button", { name: "Ikke nu" }).click();
  await expect(news).toBeHidden();
  await page.reload();
  await expect(news).toBeVisible();
});
