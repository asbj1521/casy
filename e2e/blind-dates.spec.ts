/** Blind date (#311): the app asks a group to meet, and everyone answers in secret. */
import type { Page } from "@playwright/test";

import { expect, test } from "./fixtures";
import { addBlindDate } from "./world";

/** Friday 9 October, with the ring round it. */
const day = (page: Page) => page.getByRole("button", { name: "fredag 9. oktober, Blind date" });
const pill = (page: Page) => page.getByRole("button", { name: "Skal I ses fredag?" });
const question = (page: Page) => page.getByRole("dialog", { name: "Blind date" });

test("it is answered in secret, and looks the same whatever you said", async ({
  page,
  backend,
}) => {
  addBlindDate(backend.world, "asking");
  await page.goto("/");
  await expect(day(page)).toBeVisible();
  await pill(page).click();
  const sheet = question(page);
  await expect(sheet).toContainText("Vi har fundet en mulig dato");
  await expect(sheet).toContainText("Fredagsbar, fra kl. 17. Alle fire kan.");
  await expect(sheet.getByRole("img", { name: "Emil, Jonas, Sara og Dig" })).toBeVisible();
  await expect(sheet).toContainText("Ingen kan se, hvem der har svaret");

  await sheet.getByRole("button", { name: /^Jeg er på, hvis I er/ }).click();
  await expect(sheet).toContainText("Vi siger til, hvis Fredagsbar ses fredag.");
  const afterYes = await sheet.innerText();
  await sheet.getByRole("button", { name: "Ret svar" }).click();
  await sheet.getByRole("button", { name: /^Ikke denne gang/ }).click();
  await expect(sheet).toContainText("Dit svar er gemt væk");
  expect(await sheet.innerText()).toBe(afterYes);
  expect(backend.calls.filter((c) => c.body.action === "answer").map((c) => c.body)).toEqual([
    { action: "answer", id: "blind-1", yes: true },
    { action: "answer", id: "blind-1", yes: false },
  ]);

  // Answered: no pill, and the day opens the card again.
  await sheet.getByRole("button", { name: "Færdig" }).click();
  await expect(sheet).toBeHidden();
  await expect(pill(page)).toHaveCount(0);
  await day(page).click();
  await expect(question(page)).toContainText("Dit svar er gemt væk");
});

test("closed unanswered it stays, and too late is said", async ({ page, backend }) => {
  addBlindDate(backend.world, "asking");
  await page.goto("/");
  await day(page).click();
  await question(page).getByRole("button", { name: "Luk" }).click();
  await expect(question(page)).toBeHidden();
  await pill(page).click();
  backend.world.blindDates = [];
  await question(page)
    .getByRole("button", { name: /^Jeg er på/ })
    .click();
  await expect(question(page)).toContainText("Det er for sent at svare på den her.");
  await expect(pill(page)).toHaveCount(0);
});

test("one that is on without you is joined in Mine aftaler, and becomes your event", async ({
  page,
  backend,
}) => {
  addBlindDate(backend.world, "on");
  await page.goto("/?events");
  const sheet = page.getByRole("dialog");
  await sheet.getByRole("button", { name: /Er du med fredag\?.*Fredagsbar\. 2 er på/ }).click();
  await expect(page).toHaveURL(/\?events=blind(:|%3A)blind-1$/);
  await expect(sheet).toContainText("Fredag bliver til noget");
  await expect(sheet).toContainText("Blind date fra kl. 17. To er på. Er du med?");
  // Who they are is only for those on it.
  await expect(sheet).not.toContainText("Jonas");
  await sheet.getByRole("button", { name: "Jeg er med" }).click();
  await expect(page).toHaveURL(/\?events=ev-blind$/);
  await expect(sheet).toContainText("I ses fredag");
  await expect(sheet).toContainText("Jonas");
  await expect(sheet).toContainText("Vi har spurgt alle, der kan.");
  await expect(sheet.getByRole("button", { name: "Rapporter" })).toHaveCount(0);

  // Anyone on it writes what they will do; it is then its name.
  await sheet.getByRole("button", { name: /Hvad skal I/ }).click();
  const what = page.getByRole("dialog", { name: "Hvad skal I" });
  await what.getByRole("textbox").fill("Bowling");
  await what.getByRole("button", { name: "Gem" }).click();
  await expect(what).toBeHidden();
  await expect(sheet).toContainText("Bowling");
  await sheet.getByRole("button", { name: "Aftaler" }).click();
  await expect(sheet.getByRole("button", { name: /Bowling.*Fredagsbar\. 3 er med/ })).toBeVisible();
  await expect(sheet).not.toContainText("Er du med");

  // You said it yourself: it is not said again over the month.
  await sheet.getByRole("button", { name: "Færdig" }).click();
  await expect(sheet).toBeHidden();
  await page.waitForTimeout(2000);
  await expect(page.getByText("Fredag bliver til noget")).toHaveCount(0);
});

test("not this time goes back to the list without it", async ({ page, backend }) => {
  addBlindDate(backend.world, "on");
  await page.goto("/");
  await day(page).click();
  const sheet = page.getByRole("dialog");
  await sheet.getByRole("button", { name: "Ikke denne gang" }).click();
  await expect(sheet).toContainText("Mine aftaler");
  await expect(sheet).not.toContainText("Er du med");
});

test("out of one you are on is asked first", async ({ page, backend }) => {
  addBlindDate(backend.world, "in");
  await page.goto("/?events=ev-blind");
  await page.getByRole("button", { name: "Jeg kan ikke alligevel" }).click();
  await expect(page.getByText("Skal vi melde dig fra?", { exact: false })).toBeVisible();
  await page.getByRole("button", { name: "Meld mig fra" }).click();
  await expect
    .poll(() => backend.calls.find((c) => c.body.action === "leave")?.body)
    .toMatchObject({ action: "leave", proposalId: "ev-blind" });
});

test("a group of three has the switch, and it stays off", async ({ page, backend }) => {
  await page.goto("/?profile=groups/g-running");
  const sheet = page.getByRole("dialog");
  const toggle = sheet.getByRole("switch", { name: "Blind date" });
  await expect(toggle).toBeChecked();
  await expect(sheet).toContainText("Ingen ser, hvad du svarer.");
  await toggle.click();
  await expect(toggle).not.toBeChecked();
  await expect
    .poll(() => backend.calls.find((c) => c.body.action === "set-prime-dates")?.body)
    .toEqual({ action: "set-prime-dates", groupId: "g-running", on: false });
});

test("no switch while the group has no blind dates", async ({ page, backend }) => {
  for (const g of backend.world.groups) g.blindDates = false;
  await page.goto("/?profile=groups/g-running");
  const sheet = page.getByRole("dialog");
  await expect(sheet.getByText("Freja").first()).toBeVisible();
  await expect(sheet.getByRole("switch")).toHaveCount(0);
  await expect(sheet).not.toContainText("Blind date");
});

test("the ring and the pill knock together, then rest", async ({ page, backend }) => {
  await page.emulateMedia({ reducedMotion: "no-preference" });
  addBlindDate(backend.world, "asking");
  await page.goto("/");
  // Both start as the month is in sight, in the same moment.
  await expect(page.locator("[data-knocks]")).toHaveCount(2);
  const starts = await page.evaluate(() =>
    document
      .getAnimations()
      .filter((a) => (a as CSSAnimation).animationName?.startsWith("blind-"))
      .map((a) => Number(a.startTime)),
  );
  expect(starts).toHaveLength(6);
  expect(Math.max(...starts) - Math.min(...starts)).toBeLessThan(20);
  await expect(page.locator("[data-knocks]")).toHaveCount(0, { timeout: 20_000 });
});
