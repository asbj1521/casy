/** Asked to an event whose date is set (#342), and something new at the same time as one (#343). */
import type { Page } from "@playwright/test";

import { expect, test } from "./fixtures";
import { addEventAsk, leaveEmilOut } from "./world";

const sheet = (page: Page) => page.getByRole("dialog");

test("asked to a dinner, it is in Svar nu, and a yes makes it mine", async ({ page, backend }) => {
  addEventAsk(backend.world);
  await page.goto("/?events");
  await sheet(page)
    .getByRole("button", { name: /Middag.*Er du med\?/ })
    .click();
  await expect(page).toHaveURL(/\?events=ev-asked$/);
  await expect(sheet(page)).toContainText("Sara spørger, om du er med.");
  await expect(sheet(page)).toContainText("19:00-22:00");
  // Nothing else to do on it yet.
  await expect(sheet(page)).not.toContainText("Rapportér");
  await sheet(page).getByRole("button", { name: "Jeg er med" }).click();
  await expect(sheet(page).getByRole("button", { name: /Tilføj til min kalender/ })).toBeVisible();
  // A no of mine moves nothing for those who agreed on it: I leave it instead.
  await expect(sheet(page)).not.toContainText("Kan ikke alligevel");
  await expect(sheet(page)).toContainText("Forlad aftale");
  expect(backend.calls.filter((c) => c.name === "events").map((c) => c.body)).toContainEqual({
    action: "ask-answer",
    proposalId: "ev-asked",
    yes: true,
  });
});

test("a no takes it off the list, and nothing else happens", async ({ page, backend }) => {
  addEventAsk(backend.world);
  await page.goto("/?events=ev-asked");
  await sheet(page).getByRole("button", { name: "Ikke denne gang" }).click();
  await expect(sheet(page).getByText("Kommende")).toBeVisible();
  await expect(sheet(page)).not.toContainText("Middag");
});

test("somebody who isn't on an agreed event is asked", async ({ page, backend }) => {
  leaveEmilOut(backend.world);
  await page.goto("/?events=ev-party");
  await sheet(page).getByRole("button", { name: "1 i gruppen er ikke med" }).click();
  await page.getByRole("button", { name: "Spørg, om de er med" }).click();
  await expect(page.getByRole("listitem", { name: /^Emil: / })).toBeVisible();
  await expect(page.getByRole("dialog", { name: "Hvem skal med?" })).toBeHidden();
  await expect(sheet(page)).not.toContainText("ikke med");
  expect(backend.world.events.find((e) => e.id === "ev-party")?.asked).toEqual([
    { profileId: "p-emil", no: false },
  ]);
});

test("something new at the same time is said once more on the event, until I still come", async ({
  page,
  backend,
}) => {
  backend.world.events.find((e) => e.id === "ev-party")!.clash = true;
  await page.goto("/?events=ev-party");
  await expect(sheet(page)).toContainText("Du har fået noget andet på samme tid");
  await sheet(page).getByRole("button", { name: "Jeg kommer stadig" }).click();
  await expect(sheet(page)).not.toContainText("Du har fået noget andet på samme tid");
});
