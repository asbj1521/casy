/**
 * The made-up world of the App Store's pictures (#202): four friends with
 * calm calendars, where everything points at one Friday. Its evening is the
 * first time everyone has, it is what the vote asks about, and what is agreed.
 * The browser tests' world (e2e/world.ts) is made to try everything, and
 * looks it: every day is half free, so no day stood out in a small picture.
 */
import type { World } from "../../e2e/world";
import { ME, PEOPLE, drawBusy } from "../../e2e/world";

export type StoreScene = "find" | "agreed";

const TEXT = {
  da: {
    group: "Vennerne",
    title: "Pizza",
    place: "Hos Sara",
    work: "Arbejde",
    choir: "Kor",
    family: "Familie",
    gym: "Yoga",
  },
  en: {
    group: "Old friends",
    title: "Pizza",
    place: "At Sara's",
    work: "Work",
    choir: "Choir",
    family: "Family",
    gym: "Yoga",
  },
};

/** The days everyone is free: evenings on weekdays, the whole day at weekends. */
const FREE = new Set([
  "2026-10-16",
  "2026-10-21",
  "2026-10-24",
  "2026-10-30",
  "2026-10-31",
  "2026-11-04",
  "2026-11-07",
]);

type Block = { start: string; end: string; category?: "work" | "school"; calendarId?: string };

/** A Danish hour of a day in UTC: summer time ends on 25 October 2026. */
function at(day: string, hour: number): string {
  const zone = day < "2026-10-25" ? 2 : 1;
  const [y, m, d] = day.split("-").map(Number);
  return new Date(Date.UTC(y, m - 1, d, 0, Math.round((hour - zone) * 60))).toISOString();
}

function calendars(scene: StoreScene): Record<string, Block[]> {
  const four = [ME.id, PEOPLE.jonas.id, PEOPLE.sara.id, PEOPLE.emil.id];
  const busy: Record<string, Block[]> = Object.fromEntries(four.map((id) => [id, []]));
  const add = (id: string, day: string, from: number, to: number, more: Partial<Block> = {}) =>
    busy[id].push({
      start: at(day, from),
      end: at(day, to),
      ...(id === ME.id ? { calendarId: "cal-private" } : {}),
      ...more,
    });
  for (let n = 0; n < 92; n++) {
    const date = new Date(Date.UTC(2026, 9, 1 + n));
    const day = date.toISOString().slice(0, 10);
    const dow = date.getUTCDay();
    const weekend = dow === 0 || dow === 6;
    if (scene === "agreed") {
      // Mia's own month on its own: a few things, so the one that lands is seen.
      if (dow === 1) add(ME.id, day, 17, 18.5, { calendarId: "cal-google" });
      if (dow === 3) add(ME.id, day, 17, 18);
      if (dow === 0 && n % 2 === 1) add(ME.id, day, 12, 15, { calendarId: "cal-family" });
      if (dow === 2 || dow === 4)
        add(ME.id, day, 9, 16, { category: "work", calendarId: "cal-work" });
      continue;
    }
    if (!weekend) {
      add(ME.id, day, 8.5, 16, { category: "work", calendarId: "cal-work" });
      add(PEOPLE.jonas.id, day, 8, 15, { category: "work" });
      add(PEOPLE.sara.id, day, 9, 14, { category: "school" });
      add(PEOPLE.emil.id, day, 10, 17, { category: "work" });
    }
    if (FREE.has(day)) continue;
    // Two of them, another two each day: with one alone the day would be nearly green.
    add(four[n % 4], day, weekend ? 8 : 16, 23);
    add(four[(n + 1) % 4], day, weekend ? 8 : 17, 23);
  }
  return busy;
}

/** `world` as the pictures have it. */
export function makeStoreWorld(world: World, lang: "da" | "en", scene: StoreScene) {
  const words = TEXT[lang];
  drawBusy(calendars(scene));
  world.invitations = [];
  world.connections = world.connections.filter((c) => c.id !== "conn-ics");
  const names: Record<string, string> = {
    "cal-work": words.work,
    "cal-private": words.gym,
    "cal-family": words.family,
    "cal-google": words.choir,
  };
  for (const source of world.connections.flatMap((c) => c.calendar_sources)) {
    source.custom_name = names[source.id] ?? source.custom_name;
    source.purpose ??= "personal";
  }
  const group = world.groups[0];
  group.name = words.group;
  group.description = null;
  world.groups = [group];
  world.friends = world.friends.filter((f) =>
    group.members.some((m) => m.profileId === f.profileId),
  );

  const vote = world.events.find((e) => e.id === "ev-boardgames")!;
  const party = world.events.find((e) => e.id === "ev-party")!;
  const sara = { id: PEOPLE.sara.id, name: PEOPLE.sara.name, isYou: false };
  for (const event of [vote, party]) {
    event.title = words.title;
    event.group = { ...event.group, name: words.group };
    event.place = words.place;
    event.note = null;
    event.createdBy = sara;
  }
  const yes = Object.fromEntries(
    [PEOPLE.jonas, PEOPLE.sara, PEOPLE.emil].map((p) => [p.id, "accepted" as const]),
  );
  vote.candidates = ["2026-10-16", "2026-10-21", "2026-10-30"].map((day, i) => ({
    id: `d-dinner-${i + 1}`,
    start: at(day, 18),
    end: at(day, 22),
    answers: { ...yes },
  }));
  party.currentDate = { id: "d-dinner", start: at("2026-10-16", 18), end: at("2026-10-16", 22) };
  world.events = scene === "agreed" ? [party] : [vote];
}
