/**
 * My events: leaving, a suggester's choice, and a vote's dates answered with
 * buttons, keys (a computer) or a swipe (a phone).
 */

import { expect, test } from "./fixtures";

test("a phone swipes through a vote's dates over the home page's day view", async ({
  page,
  backend,
}) => {
  await page.goto("/events");
  // The vote's row goes straight to swiping (#103), over the day view now (#172, #176).
  await page.getByRole("button", { name: /Brætspilsaften/ }).click();
  await expect(page).toHaveURL(/\/\?vote=ev-boardgames$/);

  const answers = () => backend.calls.filter((c) => c.body.action === "answer");
  for (let i = 1; i <= 3; i++) {
    const card = page.getByText(`Dato ${i} af 3`, { exact: true });
    // Measured once it holds still: the card before may still be flying off,
    // and the new one can be swapped in between a check and a measurement.
    let box: { x: number; y: number; width: number } | null = null;
    await expect(async () => {
      box = await card.boundingBox();
      expect(box).not.toBeNull();
    }).toPass();
    const { x, y, width } = box!;
    await page.mouse.move(x + width / 2, y + 40);
    await page.mouse.down();
    await page.mouse.move(x + width / 2 + 120, y + 40, { steps: 8 });
    await page.mouse.move(x + width / 2 + 260, y + 40, { steps: 8 });
    await page.mouse.up();
    // Each swipe is saved before the next card is touched.
    await expect.poll(() => answers().length).toBe(i);
  }
  expect(answers().every((c) => c.body.response === "accepted")).toBe(true);
  // Thanks, then back to the month.
  await expect(page.getByText("Tak, du har svaret").first()).toBeVisible();
  await expect(page).toHaveURL(/\/$/);
  await expect(page.getByRole("button", { name: "Vis Oktober" })).toHaveCount(0);
  await expect(page.getByRole("region", { name: "Brætspilsaften" })).toHaveCount(0);
});

test.describe("a phone's Aftaler (#103, #177)", () => {
  test("rows in three groups: what needs you, what is to come soonest first, what is over", async ({
    page,
  }) => {
    await page.goto("/events");
    const sheet = page.getByRole("dialog", { name: "Mine aftaler" });
    const group = (title: string) =>
      sheet.locator("section").filter({ has: page.getByRole("heading", { name: title }) });
    await expect(group("Svar nu").locator("li")).toHaveCount(1);
    await expect(group("Svar nu")).toContainText("Brætspilsaften");
    const coming = group("Kommende").locator("li");
    await expect(coming.first()).toContainText("Løbetur");
    await expect(coming.last()).toContainText("Julefrokost");
    await expect(group("Tidligere")).toContainText("Hyttetur");
    await expect(page.getByText("Aflyst", { exact: true })).toHaveCount(0);
  });

  test("a vote opens as a screen in the sheet, where a date's cross changes your answer", async ({
    page,
    backend,
  }) => {
    await page.goto("/events");
    await page.getByRole("button", { name: /Biograf/ }).click();
    await expect(page).toHaveURL(/\/\?events=ev-cinema$/);
    const sheet = page.getByRole("dialog", { name: "Løbeklubben" });
    // Your answer on each date, a tick and a cross; nobody chooses while it votes.
    await expect(sheet.getByRole("button", { name: /^Jeg kan ikke: / })).toHaveCount(2);
    await expect(sheet.getByRole("button", { name: "Vælg" })).toHaveCount(0);
    // Freja hasn't answered: her face says so.
    await expect(
      sheet.getByRole("listitem", { name: "Freja: Har ikke svaret endnu" }),
    ).toBeVisible();

    const cross = sheet.getByRole("button", { name: /^Jeg kan ikke: fre\. 23\./ });
    await expect(cross).toHaveAttribute("aria-pressed", "false");
    await cross.click();
    await expect
      .poll(() => backend.calls.find((c) => c.body.action === "answer")?.body)
      .toMatchObject({ proposalId: "ev-cinema", dateId: "d-cin-2", response: "declined" });
    await expect(cross).toHaveAttribute("aria-pressed", "true");

    // "‹ Aftaler" back to the rows.
    await sheet.getByRole("button", { name: "Aftaler" }).click();
    await expect(page).toHaveURL(/\/\?events$/);
    await expect(page.getByRole("dialog", { name: "Mine aftaler" })).toBeVisible();
  });

  test("a vote shows who it waits for, and a date opens to who said what (#258)", async ({
    page,
  }) => {
    await page.goto("/?events=ev-cinema");
    const sheet = page.getByRole("dialog", { name: "Løbeklubben" });
    // The event's name beside its first date, the time said once under it,
    // and the dates alone in their rows (#258).
    await expect(sheet.getByText("Biograf", { exact: true })).toBeVisible();
    await expect(sheet.getByText("20:00-22:30", { exact: true })).toHaveCount(1);
    // Those still to answer stand apart, at the end of the faces.
    const faces = sheet.getByRole("listitem", { name: /: (Har|Kan)/ });
    await expect(faces).toHaveText([/Dig$/, /Freja$/, /Oliver$/]);
    await expect(faces.nth(1)).toHaveAccessibleName(/^Freja: Har ikke svaret endnu/);

    // Each date shows who can, as faces; a tap opens who said what.
    const friday = sheet.getByRole("button", { name: /^fre\. 16\. okt\./ });
    await expect(friday).toHaveAttribute("aria-expanded", "false");
    await expect(friday.getByRole("img", { name: "2 kan" })).toBeVisible();
    await friday.click();
    await expect(friday).toHaveAttribute("aria-expanded", "true");
    await expect(sheet.getByText("Kan", { exact: true })).toBeVisible();
    await expect(sheet.getByText("Mangler svar", { exact: true })).toBeVisible();
    // Nobody said no to it: that group is left out.
    await expect(sheet.getByText("Kan ikke", { exact: true })).toHaveCount(0);
    await expect(sheet.getByText("Oliver", { exact: true }).last()).toBeVisible();
    // Your answer on the row still answers, and doesn't open or close it.
    await sheet.getByRole("button", { name: /^Jeg kan ikke: fre\. 23\./ }).click();
    await expect(friday).toHaveAttribute("aria-expanded", "true");
    await friday.click();
    await expect(sheet.getByText("Mangler svar", { exact: true })).toHaveCount(0);
  });

  test("the suggester reminds those the vote waits for, once a day (Påmind)", async ({
    page,
    backend,
  }) => {
    await page.goto("/?events=ev-cinema");
    const sheet = page.getByRole("dialog", { name: "Løbeklubben" });
    // Freja and Oliver still have dates to answer.
    const remind = sheet.getByRole("button", { name: "Påmind 2" });
    await remind.click();
    await expect
      .poll(() => backend.calls.find((c) => c.body.action === "remind")?.body)
      .toMatchObject({ proposalId: "ev-cinema" });
    // It rests until a day has passed, also after the list comes back.
    await expect(sheet.getByRole("button", { name: "Påmindet" })).toBeDisabled();
    await page.reload();
    await expect(
      page.getByRole("dialog", { name: "Løbeklubben" }).getByRole("button", { name: "Påmindet" }),
    ).toBeDisabled();
  });

  test("a reminder says who it couldn't reach, and stays when nobody got it (#339)", async ({
    page,
    backend,
  }) => {
    backend.world.noPhone = ["p-oliver", "p-freja"];
    await page.goto("/?events=ev-cinema");
    const sheet = page.getByRole("dialog", { name: "Løbeklubben" });
    await sheet.getByRole("button", { name: "Påmind 2" }).click();
    await expect(sheet.getByText(/^Vi kan ikke give .* besked\.$/)).toBeVisible();
    await expect(sheet.getByRole("button", { name: "Send til gruppechatten" })).toBeVisible();
    await expect(sheet.getByRole("button", { name: "Påmind 2" })).toBeEnabled();
  });

  test("a vote whose suggester is gone is anyone's to choose or call off (#339)", async ({
    page,
    backend,
  }) => {
    const vote = backend.world.events.find((e) => e.id === "ev-cinema")!;
    vote.createdBy = { id: null, name: "Sofie", isYou: false, gone: true };
    for (const date of vote.candidates) {
      for (const i of vote.invitees) date.answers[i.profileId] = "accepted";
      date.answers["p-freja"] = "declined";
    }
    await page.goto("/?events=ev-cinema");
    const sheet = page.getByRole("dialog", { name: "Løbeklubben" });
    await expect(sheet.getByRole("button", { name: "Vælg", exact: true }).first()).toBeVisible();
    await expect(sheet.getByRole("button", { name: "Forlad aftale" })).toBeVisible();
    await sheet.getByRole("button", { name: "Aflys aftale" }).click();
    await expect(page.getByText("Aflys aftalen for alle?")).toBeVisible();
  });

  test("only the suggester can remind", async ({ page, backend }) => {
    const cinema = backend.world.events.find((e) => e.id === "ev-cinema")!;
    cinema.createdBy = { id: "p-freja", name: "Freja", isYou: false };
    await page.goto("/?events=ev-cinema");
    const sheet = page.getByRole("dialog", { name: "Løbeklubben" });
    await expect(sheet.getByText("Biograf", { exact: true })).toBeVisible();
    await expect(sheet.getByRole("button", { name: /^Påmind/ })).toHaveCount(0);
  });

  test("the suggester changes a vote's deadline, or settles it now (#179)", async ({
    page,
    backend,
  }) => {
    await page.goto("/?events=ev-cinema");
    const sheet = page.getByRole("dialog", { name: "Løbeklubben" });
    // A deadline set: taken away, and the vote then waits for everyone.
    await sheet.getByRole("button", { name: /^Svarfrist/ }).click();
    await page
      .getByRole("dialog", { name: "Svarfrist" })
      .getByRole("radio", { name: "Ingen frist" })
      .click();
    await expect
      .poll(() => backend.calls.find((c) => c.body.action === "deadline")?.body)
      .toMatchObject({ proposalId: "ev-cinema", answerDays: null });
    await expect(sheet.getByText("Afgøres, når alle har svaret.")).toBeVisible();

    // Afgør nu, asked first: settled with the answers so far.
    await sheet.getByRole("button", { name: "Afgør nu" }).click();
    await page.getByRole("button", { name: "Afgør nu" }).last().click();
    await expect
      .poll(() => backend.calls.find((c) => c.body.action === "settle")?.body)
      .toMatchObject({ proposalId: "ev-cinema" });
    await expect(sheet.getByRole("button", { name: /^Svarfrist/ })).toHaveCount(0);
  });

  test("an agreed event's screen shows your day, which opens in the day view", async ({ page }) => {
    // An old link to one event leads to its screen in the sheet.
    await page.goto("/events/ev-party");
    await expect(page).toHaveURL(/\/\?events=ev-party$/);
    // The group is the title; the event's name and time are beside its date (#258).
    const sheet = page.getByRole("dialog", { name: "Fredagsbar" });
    await expect(sheet.getByText("Julefrokost").first()).toBeVisible();
    await expect(sheet.getByText("18:00-23:00").first()).toBeVisible();
    await expect(
      sheet.getByRole("listitem", { name: /^Dig: Har sagt ja\. Du foreslog den$/ }),
    ).toBeVisible();
    await sheet.getByRole("button", { name: "Åbn dagen i din kalender" }).click();
    await expect(page).toHaveURL(/\/\?day=2026-11-28$/);
    await expect(page.getByRole("region", { name: "Lørdag 28. november" })).toBeVisible();
  });
});

test.describe("where, a note and which calendar (#338, #340)", () => {
  test("whoever suggested a vote writes where it is and a note", async ({ page, backend }) => {
    await page.goto("/events");
    await page.getByRole("button", { name: /Biograf/ }).click();
    await expect(page.getByRole("button", { name: "Åbn i Kort" })).toHaveCount(0);
    await page.getByRole("button", { name: "Hvor" }).click();
    await page.getByRole("textbox", { name: "Hvor" }).fill("Palads");
    await page.getByRole("button", { name: "Gem", exact: true }).click();
    await expect(page.getByRole("button", { name: "Åbn i Kort" })).toBeVisible();
    await page.getByRole("button", { name: "Note" }).click();
    await page.getByRole("textbox", { name: "Note" }).fill("Husk popcorn");
    await page.getByRole("button", { name: "Gem", exact: true }).click();
    // The row, not the words alone: the sheet they were written in is still closing.
    await expect(page.getByRole("button", { name: "Husk popcorn" })).toBeVisible();
    const cinema = backend.world.events.find((e) => e.id === "ev-cinema");
    expect(cinema).toMatchObject({ place: "Palads", note: "Husk popcorn" });
  });

  for (const always of [false, true]) {
    test(`with no primary calendar it asks, ${always ? "and stops when told to" : "for this event alone"}`, async ({
      page,
      backend,
    }) => {
      backend.world.primary = null;
      await page.goto("/events");
      await page.getByRole("button", { name: /Løbetur/ }).click();
      await page.getByRole("button", { name: "Tilføj til min kalender" }).click();
      await page.getByRole("radio", { name: "Arbejde" }).check();
      if (always) await page.getByRole("checkbox", { name: "Brug altid den her" }).check();
      await page.getByRole("button", { name: "Tilføj", exact: true }).click();
      await expect(page.getByRole("button", { name: "Lagt i Arbejde" })).toBeVisible();
      const calls = backend.calls.filter(
        (c) => c.name === "calendar-primary" && c.body.action === "set",
      );
      expect(calls.map((c) => c.body.calendarId)).toEqual(always ? ["cal-work"] : []);
    });
  }
});
