/** Friends (#306, #334): finding anyone by name, asking, answering, and what a friend's sheet does. */
import { expect, test } from "./fixtures";
import type { FakeBackend } from "./backend";

const TILDE = { profileId: "p-past", name: "Tilde" };
const body = (backend: FakeBackend, action: string) =>
  backend.calls.find((c) => c.body.action === action)?.body;

test("Venner has your friends as faces, and the others from your groups to ask", async ({
  page,
  backend,
}) => {
  backend.world.friends = [
    ...backend.world.friends.filter((f) => f.name !== "Sara"),
    { ...TILDE, share: "asked" },
  ];
  await page.goto("/?profile");
  await page.getByRole("link", { name: "Venner", exact: true }).click();
  await expect(page).toHaveURL(/\?profile=friends$/);
  await expect(page.getByRole("button", { name: "Jonas", exact: true })).toBeVisible();
  await expect(page.getByRole("button", { name: "Sara", exact: true })).toHaveCount(0);
  await expect(page.getByRole("button", { name: /^Sara.*Tilføj/ })).toBeVisible();
  // Waiting for her answer.
  await expect(page.getByRole("button", { name: /^Tilde.*Spurgt/ })).toBeVisible();
});

test("a friend's last name is under the face too", async ({ page, backend }) => {
  backend.world.friends.push({ profileId: "p-alma", name: "Alma Holst", share: "on" });
  await page.goto("/?profile=friends");
  await expect(page.getByRole("button", { name: "Alma Holst", exact: true })).toHaveText(
    /Alma Holst$/,
  );
});

test("anyone is found by name and asked, with a group along, in one go", async ({
  page,
  backend,
}) => {
  await page.goto("/?profile=friends");
  await page.getByRole("textbox", { name: "Søg efter navn" }).fill("Fred");
  const frederik = page.getByRole("button", { name: /^Frederik Bak/ });
  await expect(frederik).toContainText("2 fælles venner");
  await frederik.click();
  const ask = page.getByRole("dialog", { name: "Tilføj ven" });
  await expect(ask.getByText(/^Siger Frederik ja, bliver I venner/)).toBeVisible();
  await ask.getByRole("checkbox", { name: /^Fredagsbar/ }).check();
  await ask.getByRole("button", { name: "Spørg Frederik" }).click();
  await expect(ask).toHaveCount(0);
  expect(body(backend, "share-ask")).toMatchObject({
    profileId: "p-frederik",
    groupId: "g-friday",
  });
  await expect(page.getByText("Spurgt")).toBeVisible();
  // Each name is asked for once, not at every letter.
  expect(backend.calls.filter((c) => c.body.action === "find-people")).toHaveLength(1);
});

test("those you know are found at the first letter, and nobody is said", async ({ page }) => {
  await page.goto("/?profile=friends");
  const search = page.getByRole("textbox", { name: "Søg efter navn" });
  await search.fill("J");
  await expect(page.getByRole("button", { name: /^Jonas.*Ven$/ })).toBeVisible();
  await search.fill("Xqzw");
  await expect(page.getByText("Vi fandt ingen med det navn")).toBeVisible();
  await page.getByRole("button", { name: "Ryd søgningen" }).click();
  await expect(page.getByRole("button", { name: "Jonas", exact: true })).toBeVisible();
});

test("without a name you give one before asking a stranger", async ({ page, backend }) => {
  backend.world.unnamed = true;
  await page.goto("/?profile=friends");
  await page.getByRole("textbox", { name: "Søg efter navn" }).fill("Fred");
  await page.getByRole("button", { name: /^Frederik Bak/ }).click();
  const ask = page.getByRole("dialog", { name: "Tilføj ven" });
  const send = ask.getByRole("button", { name: "Spørg Frederik" });
  await expect(send).toBeDisabled();
  await ask.getByRole("textbox", { name: "Dit navn" }).fill("Mia Jensen");
  await send.click();
  await expect(ask).toHaveCount(0);
  expect(body(backend, "set-name")).toMatchObject({ name: "Mia Jensen" });
  expect(body(backend, "share-ask")).toMatchObject({ profileId: "p-frederik" });
});

test("a friend is put in a group from their sheet, at once", async ({ page, backend }) => {
  await page.goto("/?profile=friends");
  await page.getByRole("button", { name: "Jonas", exact: true }).click();
  const jonas = page.getByRole("dialog", { name: "Jonas" });
  await jonas.getByRole("button", { name: "Føj til en gruppe" }).click();
  const add = page.getByRole("dialog", { name: "Føj til en gruppe" });
  await expect(add.getByRole("checkbox", { name: /^Fredagsbar/ })).toHaveCount(0);
  await expect(add.getByRole("button", { name: "Tilføj Jonas" })).toBeDisabled();
  await add.getByRole("checkbox", { name: /^Løbeklubben/ }).check();
  await add.getByRole("button", { name: "Tilføj Jonas" }).click();
  await expect(jonas.getByRole("link", { name: "Løbeklubben" })).toBeVisible();
  expect(body(backend, "share-ask")).toMatchObject({
    profileId: "p-jonas",
    groupId: "g-running",
  });
});

test("a friend's sheet leads to the group you share", async ({ page }) => {
  await page.goto("/?profile=friends");
  await page.getByRole("button", { name: "Jonas", exact: true }).click();
  const sheet = page.getByRole("dialog", { name: "Jonas" });
  await sheet.getByRole("link", { name: "Fredagsbar" }).click();
  await expect(sheet).toHaveCount(0);
  await expect(page.getByRole("heading", { name: "Fredagsbar" })).toBeVisible();
});

test("a request is taken back, asked first, and the person can be asked anew", async ({
  page,
  backend,
}) => {
  backend.world.friends.push({ profileId: "p-frederik", name: "Frederik Bak", share: "asked" });
  await page.goto("/?profile=friends");
  await page.getByRole("button", { name: /^Frederik Bak.*Spurgt/ }).click();
  await expect(page.getByText(/^Træk din anmodning til Frederik Bak tilbage\?/)).toBeVisible();
  expect(body(backend, "share-withdraw")).toBeUndefined();
  await page.getByRole("button", { name: "Træk tilbage" }).click();
  await expect(page.getByText("Frederik Bak")).toHaveCount(0);
  expect(body(backend, "share-withdraw")).toMatchObject({ profileId: "p-frederik" });
  await page.getByRole("textbox", { name: "Søg efter navn" }).fill("Fred");
  await expect(page.getByRole("button", { name: /^Frederik Bak.*Tilføj/ })).toBeVisible();
});

test("a yes that came first isn't taken back, and says so", async ({ page, backend }) => {
  backend.world.friends.push({ ...TILDE, share: "asked" });
  await page.goto("/?profile=friends");
  await page.getByRole("button", { name: /^Tilde.*Spurgt/ }).click();
  backend.world.friends.at(-1)!.share = "on";
  await page.getByRole("button", { name: "Træk tilbage" }).click();
  await expect(page.getByText("That question is no longer open.")).toBeVisible();
  await page.getByRole("button", { name: "Annuller" }).click();
  await expect(page.getByRole("button", { name: "Tilde", exact: true })).toBeVisible();
});

test("any friend can be removed, asked first, and is then someone from your groups", async ({
  page,
  backend,
}) => {
  await page.goto("/?profile=friends");
  await page.getByRole("button", { name: "Jonas", exact: true }).click();
  const jonas = page.getByRole("dialog", { name: "Jonas" });
  await jonas.getByRole("button", { name: "Fjern ven" }).click();
  await expect(page.getByText(/^Fjern Jonas som ven\?/)).toBeVisible();
  expect(body(backend, "remove-friend")).toBeUndefined();
  await page.getByRole("button", { name: "Fjern", exact: true }).click();
  await expect(jonas).toHaveCount(0);
  await expect(page.getByRole("button", { name: /^Jonas.*Tilføj/ })).toBeVisible();
  expect(body(backend, "remove-friend")).toMatchObject({ profileId: "p-jonas" });
});

test.describe("somebody who asks", () => {
  const alma = {
    profileId: "p-alma",
    name: "Alma Holst",
    share: "asks" as const,
    group: { id: "g-board", name: "Brætspil", pictureUrl: null, memberCount: 6, friends: 2 },
  };

  test("is counted on the way in", async ({ page, backend }) => {
    backend.world.friends = [{ ...TILDE, share: "asks" }];
    backend.world.invitations = [];
    await page.goto("/");
    await expect(
      page.getByRole("button", { name: "Profil" }).getByLabel("1 venter på dit svar"),
    ).toBeVisible();
  });

  test("is answered, and a yes opens the group it put you in", async ({ page, backend }) => {
    backend.world.friends.push(alma);
    await page.goto("/?profile=friends");
    await page.getByRole("button", { name: /^Alma Holst vil være venner.*Brætspil/ }).click();
    const question = page.getByRole("dialog", { name: "Venneanmodning" });
    await expect(question.getByText("Alma Holst vil være venner")).toBeVisible();
    await expect(question.getByText("Du kommer med i Brætspil")).toBeVisible();
    await expect(question.getByText("6 medlemmer, 2 af dem er dine venner")).toBeVisible();
    await question.getByRole("button", { name: "Bliv venner" }).click();
    await expect(question).toHaveCount(0);
    await expect(page).toHaveURL(/profile=groups\/g-board$/);
    await expect(page.getByRole("heading", { name: "Brætspil" })).toBeVisible();
    expect(body(backend, "share-answer")).toMatchObject({ yes: true, groupId: "g-board" });
  });

  test("her notification opens her question, and a no only takes it away", async ({
    page,
    backend,
  }) => {
    backend.world.friends.push({ ...TILDE, share: "asks" });
    await page.goto("/profile/friends?from=p-past");
    const question = page.getByRole("dialog", { name: "Venneanmodning" });
    await question.getByRole("button", { name: "Nej tak" }).click();
    await expect(question).toHaveCount(0);
    await expect(page.getByRole("button", { name: /^Tilde vil være venner/ })).toHaveCount(0);
    await expect(page.getByRole("button", { name: "Tilde", exact: true })).toHaveCount(0);
    expect(body(backend, "share-answer")).toMatchObject({ yes: false });
  });

  test("can be reported and blocked from the question", async ({ page, backend }) => {
    backend.world.friends.push({ ...TILDE, share: "asks" });
    await page.goto("/?profile=friends");
    await page.getByRole("button", { name: /^Tilde vil være venner/ }).click();
    const question = page.getByRole("dialog", { name: "Venneanmodning" });
    await question.getByRole("button", { name: "Rapportér eller bloker" }).click();
    const report = page.getByRole("dialog", { name: "Rapportér" });
    await expect(report.getByRole("switch", { name: /^Bloker også Tilde/ })).toBeChecked();
    await report.getByRole("radio", { name: "Spam eller reklame" }).check();
    await report.getByRole("button", { name: "Send" }).click();
    await expect(report.getByText("Tak. Vi kigger på det.")).toBeVisible();
    await report.getByRole("button", { name: "Luk" }).click();
    await expect(question).toHaveCount(0);
    await expect(page.getByRole("button", { name: /^Tilde/ })).toHaveCount(0);
    expect(body(backend, "block")).toMatchObject({ profileId: "p-past" });
  });
});

test.describe("a friend link (#226)", () => {
  const added = (c: { body: Record<string, unknown> }) => c.body.action === "add-friend";

  test("Venner makes one to send", async ({ page, backend }) => {
    await page.goto("/?profile=friends");
    await page.getByRole("button", { name: "Send et link til appen" }).click();
    const sheet = page.getByRole("dialog", { name: "Send et link til appen" });
    // Sending it is your yes, so what it shows is said before there is a link.
    await expect(sheet.getByText(/^Siger din ven ja, ser I/)).toBeVisible();
    await sheet.getByRole("button", { name: "Lav et link" }).click();
    await expect(sheet.getByText("casy.app/friend/test-friend-token")).toBeVisible();
    expect(body(backend, "friend-link")).toMatchObject({ share: true });
  });

  test("a tap on its page is the yes", async ({ page, backend }) => {
    await page.goto("/friend/a-token");
    await expect(
      page.getByRole("heading", { name: "Sara vil være venner", exact: true }),
    ).toBeVisible();
    // What it shows, before the yes.
    await expect(page.getByText(/^I ser, hvornår hinanden er optaget/)).toBeVisible();
    await page.getByRole("button", { name: "Bliv venner" }).click();
    await expect.poll(() => backend.calls.find(added)?.body).toMatchObject({ share: true });
    await expect(page).toHaveURL(/\?profile=friends$/);
    // There is a Sara in a group already, so both go by their whole names.
    await expect(page.getByRole("button", { name: "Sara Ny", exact: true })).toBeVisible();
  });

  test("one used before you, or from before, asks whoever made it", async ({ page }) => {
    for (const token of ["used-token", "older-token"]) {
      await page.goto(`/friend/${token}`);
      await page.getByRole("button", { name: "Bliv venner" }).click();
      await expect(page.getByText("Sara Ny")).toBeVisible();
      await expect(page.getByText("Spurgt").first()).toBeVisible();
      await expect(page.getByRole("button", { name: "Sara Ny", exact: true })).toHaveCount(0);
    }
  });

  test("your own says so", async ({ page }) => {
    await page.goto("/friend/own-token");
    await page.getByRole("button", { name: "Bliv venner" }).click();
    await expect(page.getByText("This is your own friend link.")).toBeVisible();
  });

  test("back from signing up, the yes already given counts once", async ({ page, backend }) => {
    await page.addInitScript(() => {
      if (sessionStorage.getItem("said")) return;
      sessionStorage.setItem("said", "1");
      localStorage.setItem("casy-friend-yes", JSON.stringify({ token: "a-token", at: Date.now() }));
    });
    await page.goto("/friend/a-token?add=1");
    await expect(page).toHaveURL(/\?profile=friends$/);
    expect(backend.calls.filter(added)).toHaveLength(1);
    expect(await page.evaluate(() => localStorage.getItem("casy-friend-yes"))).toBeNull();
  });

  test("an address alone is never a yes: without one said here, it asks", async ({
    page,
    backend,
  }) => {
    await page.goto("/friend/a-token?add=1");
    await expect(page.getByRole("button", { name: "Bliv venner" })).toBeEnabled();
    expect(backend.calls.some(added)).toBe(false);
  });

  test.describe("signed out", () => {
    test.use({ signedIn: false });

    test("says who asks, and goes through sign-up", async ({ page }) => {
      await page.goto("/friend/a-token");
      await expect(page.getByRole("heading", { name: /^Sara vil være venner/ })).toBeVisible();
      await page.getByRole("button", { name: "Bliv venner" }).click();
      await expect(page).toHaveURL(/\/sign-in\?signup=1&next=%2Ffriend%2Fa-token%3Fadd%3D1/);
      // Kept here until then, not in the address.
      expect(await page.evaluate(() => localStorage.getItem("casy-friend-yes"))).toContain(
        '"token":"a-token"',
      );
    });

    test("an expired one says so", async ({ page }) => {
      await page.goto("/friend/expired-token");
      await expect(page.getByRole("heading", { name: "Invitationen virker ikke" })).toBeVisible();
    });
  });
});

test("a yes to a group that has filled up makes you friends, and says you aren't in it", async ({
  page,
  backend,
}) => {
  backend.world.friends.push({
    ...TILDE,
    share: "asks",
    group: { id: "g-full", name: "Koret", pictureUrl: null, memberCount: 20, friends: 1 },
  });
  await page.goto("/?profile=friends");
  await page.getByRole("button", { name: /^Tilde/ }).click();
  const answer = page.getByRole("dialog", { name: "Venneanmodning" });
  await answer.getByRole("button", { name: "Bliv venner" }).click();
  await expect(answer.getByText("I er venner nu")).toBeVisible();
  await expect(answer.getByText("Koret er fuld, så du kom ikke med")).toBeVisible();
  await expect(answer.getByRole("button", { name: "Bliv venner" })).toHaveCount(0);
  await answer.getByRole("button", { name: "Luk" }).click();
  await expect(answer).toHaveCount(0);
  await expect(page.getByRole("button", { name: "Tilde", exact: true })).toBeVisible();
});
