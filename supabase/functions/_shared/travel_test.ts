import { assertEquals } from "jsr:@std/assert@1";

import { builtBlocks, type BuiltRule, cleanBuilt, type Context } from "./builtRules.ts";
import { type EventInfo, needsPlan } from "./eventAsks.ts";
import { eventInfo, ownersAsking, type Plan } from "./eventReads.ts";
import { said, sayRule, type Names } from "./saidRule.ts";
import type { Db } from "./supabaseAdmin.ts";
import { asksWay, type Home, homeOf, type Minutes, wayKey, waysAsked } from "./travel.ts";
import {
  appleMap,
  type AskMap,
  buildPlaceMessage,
  minutesTo,
  readPlaces,
  setOut,
  travelTo,
} from "./travelTimes.ts";

const now = Date.parse("2027-03-28T10:00:00Z");
const [from, to] = [new Date("2027-04-07T16:00:00Z"), new Date("2027-04-07T18:00:00Z")]; // a Wednesday

function rule(any: unknown[], except: unknown[] = []): BuiltRule {
  const clean = cleanBuilt({ id: "r", effect: "never", any, except });
  if (!clean) throw new Error("not a rule: " + JSON.stringify({ any, except }));
  return clean;
}
const home: Home = { town: "aarhus", by: "car" };
const takes = (r: BuiltRule, ways: Record<string, [number, number]>, from_: Home = home) => {
  const travel = new Map(Object.entries(ways).map(([k, [min, max]]) => [k, { min, max }]));
  const event: EventInfo = { by: "me", minutes: 120, repeats: false, reads: new Map(), travel };
  const context: Context = { groupId: "g", memberIds: ["me"], now, event, home: from_ };
  return builtBlocks([r], context, from, to).length > 0;
};
const weekend = { fact: "weekday", days: [6, 7] };
const over40 = { fact: "travel", min: 41, max: 1440 };

Deno.test("far away only at weekends: taken only when every place it can be is too far", () => {
  const r = rule([[over40]], [[weekend]]);
  assertEquals(takes(r, { "aarhus:car": [52, 52] }), true);
  assertEquals(takes(r, { "aarhus:car": [40, 40] }), false);
  assertEquals(takes(r, { "aarhus:car": [10, 180] }), false, "it may be the near one");
  assertEquals(takes(r, {}), false, "nobody knows");
  assertEquals(takes(r, { "aarhus:transit": [90, 90] }), false, "not how they get around");
  assertEquals(takes(r, { "aarhus:car": [52, 52] }, { town: null, by: "car" }), false);
});

Deno.test("only close by: what isn't known keeps the date, and so does what may be close", () => {
  const r = rule([[]], [[{ fact: "travel", min: 0, max: 20 }]]);
  assertEquals(takes(r, { "aarhus:car": [35, 60] }), true);
  assertEquals(takes(r, { "aarhus:car": [15, 60] }), false);
  assertEquals(takes(r, {}), false);
});

Deno.test("a rule that says how goes by that, whatever way they picked", () => {
  const r = rule([[{ ...over40, by: "bike" }]]);
  assertEquals(takes(r, { "aarhus:car": [10, 10], "aarhus:bike": [50, 50] }), true);
  assertEquals(takes(r, { "aarhus:car": [50, 50] }), false);
  assertEquals([asksWay(r), asksWay(rule([[over40]]))], [false, true]);
  assertEquals(needsPlan(r), true);
});

Deno.test("a test that says nothing, or something unknown, is no test", () => {
  for (const t of [
    { fact: "travel", min: 0, max: 1440 },
    { fact: "travel", min: 50, max: 40 },
    { fact: "travel", min: 41.5, max: 1440 },
    { fact: "travel", min: 41, max: 2000 },
    { ...over40, by: "helicopter" },
  ]) {
    assertEquals(cleanBuilt({ id: "r", effect: "never", any: [[t]], except: [] }), null);
  }
  const not = rule([[{ fact: "travel", min: 0, max: 40, not: true }]]);
  assertEquals(not.any, [[{ fact: "travel", min: 41, max: 1440 }]]);
});

Deno.test("said the way people talk, and what is missing is asked for in turn", () => {
  const names: Names = { groups: new Map(), people: new Map(), states: new Map() };
  const both = (r: BuiltRule) => [sayRule(r, names, "da"), sayRule(r, names, "en")];
  const far = rule([[over40]], [[weekend]]);
  assertEquals(both(far), [
    "Aldrig når der er over 40 minutter dertil, undtagen i weekenden",
    "Never when it takes over 40 minutes to get there, except at weekends",
  ]);
  assertEquals(both(rule([[]], [[{ fact: "travel", min: 0, max: 20, by: "bike" }]])), [
    "Kun når der er højst 20 minutter dertil på cykel",
    "Only when it takes at most 20 minutes to get there by bike",
  ]);
  assertEquals(both(rule([[{ fact: "travel", min: 61, max: 1440, by: "transit" }]])), [
    "Aldrig når der er over 1 time dertil med bus og tog",
    "Never when it takes over 1 hour to get there by bus and train",
  ]);
  const contexts: Context[] = [{ groupId: null, memberIds: ["me"], now }];
  const depends = (more: Partial<Names>, r = far) =>
    said(r, { ...names, ...more }, contexts, now, "da").depends;
  assertEquals(depends({}), "town");
  assertEquals(depends({ town: "aarhus" }), "travelBy");
  assertEquals(depends({ town: "aarhus", travelBy: "car" }), "event");
  assertEquals(depends({ town: "aarhus" }, rule([[{ ...over40, by: "bike" }]])), "event");
});

Deno.test("every way that is asked about, each once, for those who can be somewhere", () => {
  const owners = [
    { rules: [rule([[over40]]), rule([[{ ...over40, by: "bike" }]])], home },
    { rules: [rule([[over40]])], home },
    { rules: [rule([[over40]])], home: { town: "koebenhavn", by: null } },
    { rules: [rule([[weekend]])], home: { town: "odense", by: "car" as const } },
    { rules: [rule([[over40]])] },
  ];
  assertEquals(waysAsked(owners), [
    { town: "aarhus", by: "car" },
    { town: "aarhus", by: "bike" },
  ]);
  assertEquals(homeOf({ town: "nowhere", travel_by: "car" }), { town: null, by: "car" });
  assertEquals(homeOf(null), { town: null, by: null });
});

// ---------------------------------------------------------------------------
// Looking it up.

Deno.test("the AI gets the plan's name and place, and its answer is only places", () => {
  assertEquals(
    buildPlaceMessage({ title: "Museum", place: "Louisiana" }),
    'The plan:\n{"name":"Museum","place":"Louisiana"}',
  );
  const places = [
    { name: " Tivoli, København ", country: "dk" },
    { name: "", country: "DK" },
    { name: "Roma", country: "Italy" },
    { name: "a fourth", country: "DK" },
  ];
  assertEquals(readPlaces("end_turn", JSON.stringify({ places })), [
    { name: "Tivoli, København", country: "DK" },
    { name: "Roma", country: "DK" },
  ]);
  assertEquals(readPlaces("max_tokens", JSON.stringify({ places })), null);
  assertEquals(readPlaces("end_turn", "no"), null);
});

Deno.test("an ordinary time to set out: the next Friday at six, Danish time", () => {
  assertEquals(setOut(Date.parse("2027-01-13T10:00:00Z")), "2027-01-15T17:00:00Z");
  assertEquals(setOut(Date.parse("2027-04-02T10:00:00Z")), "2027-04-09T16:00:00Z");
});

const TOWN = { lat: 56.16, lon: 10.2 };

/** A map that has these places at these coordinates, each `minutes` away. */
function fakeMap(places: Record<string, [number, number?]>, minutes: Record<string, number>) {
  const asked: [string, Record<string, string>][] = [];
  const map: AskMap = (path, query) => {
    asked.push([path, query]);
    if (path === "etas") {
      return Promise.resolve({
        etas: query.destinations.split("|").map((d) => {
          const time = minutes[`${query.transportType} ${d.split(".")[0]}`];
          return time === undefined ? {} : { expectedTravelTimeSeconds: time * 60 };
        }),
      });
    }
    const [geocode, search] = places[query.q] ?? [];
    const at = path === "geocode" ? geocode : search;
    return Promise.resolve({
      results: at === undefined ? [] : [{ coordinate: { latitude: at, longitude: 10 } }],
    });
  };
  return { map, asked };
}

Deno.test("the shortest and the longest of every place it can be", async () => {
  const { map, asked } = fakeMap(
    { "Tivoli, København": [1], "Tivoli Friheden, Aarhus": [2, 3] },
    { "Automobile 1": 186, "Automobile 2": 12, "Automobile 3": 13, "Transit 1": 190 },
  );
  const places = [
    { name: "Tivoli, København", country: "DK" },
    { name: "Tivoli Friheden, Aarhus", country: "DK" },
  ];
  assertEquals(
    await minutesTo(places, TOWN, ["car", "transit"], map, now),
    new Map<"car" | "transit", Minutes | null>([
      ["car", { min: 12, max: 186 }],
      // One of them can't be reached that way: it may be the one they mean.
      ["transit", null],
    ]),
  );
  assertEquals(asked.length, 6);
  assertEquals(asked[0][1].searchLocation, "56.16,10.2");
});

Deno.test("a way the map doesn't answer about takes none of the others with it", async () => {
  const { map } = fakeMap({ Bornholm: [1] }, { "Automobile 1": 224 });
  const slow: AskMap = (path, query) =>
    query.transportType === "Cycling" ? Promise.reject(new Error("slow")) : map(path, query);
  const quiet = console.error;
  console.error = () => {};
  try {
    const place = [{ name: "Bornholm", country: "DK" }];
    assertEquals(
      [...(await minutesTo(place, TOWN, ["car", "bike"], slow, now))],
      [["car", { min: 224, max: 224 }]],
    );
  } finally {
    console.error = quiet;
  }
});

Deno.test("no place, one that isn't found, and one a flight away", async () => {
  const { map } = fakeMap({ "ARoS, Aarhus": [2] }, { "Automobile 2": 16 });
  const away = (places: { name: string; country: string }[]) =>
    minutesTo(places, TOWN, ["car"], map, now).then((m) => m.get("car"));
  assertEquals(await away([]), null);
  assertEquals(await away([{ name: "Café Nowhere", country: "DK" }]), null);
  assertEquals(await away([{ name: "Roma", country: "IT" }]), { min: 1440, max: 1440 });
  const both = [
    { name: "ARoS, Aarhus", country: "DK" },
    { name: "Roma", country: "IT" },
  ];
  assertEquals(await away(both), { min: 16, max: 1440 });
});

Deno.test("a guess with another name is left out, but not a town that may be meant", async () => {
  const hit = (name: string, latitude: number, locality: string) => ({
    results: [{ name, coordinate: { latitude, longitude: 10 }, structuredAddress: { locality } }],
  });
  const away = async (name: string, geocode: unknown, search: unknown) => {
    const { map } = fakeMap({}, { "Automobile 1": 140, "Automobile 2": 6 });
    const own: AskMap = (path, query) =>
      path === "geocode"
        ? Promise.resolve(geocode)
        : path === "search"
          ? Promise.resolve(search)
          : map(path, query);
    return (await minutesTo([{ name, country: "DK" }], TOWN, ["car"], own, now)).get("car");
  };
  assertEquals(
    await away("Skagen", hit("Skagen", 1, "Skagen"), hit("Skagen Clothing", 2, "Aarhus C")),
    { min: 140, max: 140 },
  );
  assertEquals(
    await away("Lyngby", hit("Lyngby", 1, "Give"), hit("Kgs. Lyngby", 2, "Kongens Lyngby")),
    { min: 6, max: 140 },
  );
  assertEquals(await away("Klinten", hit("Klintevej", 2, "Aarhus"), hit("Klint", 1, "Borre")), {
    min: 6,
    max: 140,
  });
});

const KEY = btoa("k".repeat(32));
type Row = { id: string; shortest: number | null; longest: number | null; read_at: string };

/** travel_reads as a map, and who has said yes to the AI. */
function fakeDb(yes: string[]) {
  const rows = new Map<string, Row>();
  const db = {
    from: (table: string) => ({
      select: () => ({
        eq: (_: string, id: string) => ({
          maybeSingle: () =>
            Promise.resolve({
              data: table === "ai_consent" && yes.includes(id) ? { version: 99 } : null,
              error: null,
            }),
        }),
        in: (_: string, ids: string[]) => ({
          gt: () => Promise.resolve({ data: ids.flatMap((i) => rows.get(i) ?? []), error: null }),
        }),
      }),
      upsert: (list: Row[]) => {
        for (const r of list) rows.set(r.id, r);
        return Promise.resolve({ error: null });
      },
    }),
  } as unknown as Db;
  return { db, rows };
}
const plan: Plan = {
  title: "Udstilling",
  place: "ARoS",
  note: "",
  kind: "meeting",
  minutes: 120,
  repeats: false,
};
const ways = [
  { town: "aarhus", by: "car" as const },
  { town: "odense", by: "transit" as const },
];
/** The AI with one answer, counting how often it is asked. */
function fakeAi(places: unknown[]) {
  const seen: string[] = [];
  const run: Parameters<typeof travelTo>[5] = (_db, _by, call) => {
    seen.push(call.message);
    return Promise.resolve({ result: call.read("end_turn", JSON.stringify({ places }))! });
  };
  return { run, seen };
}

Deno.test("the same plan is looked up once, and nothing readable is kept", async () => {
  const { db, rows } = fakeDb(["me"]);
  const { run, seen } = fakeAi([{ name: "ARoS, Aarhus", country: "DK" }]);
  const { map, asked } = fakeMap({ "ARoS, Aarhus": [2] }, { "Automobile 2": 16 });
  const first = await travelTo(db, "me", plan, ways, KEY, run, map, now);
  assertEquals([...first], [[wayKey("aarhus", "car"), { min: 16, max: 16 }]]);
  const calls = asked.length;
  // What couldn't be told is kept too, so it isn't asked for again.
  assertEquals(await travelTo(db, "me", plan, ways, KEY, run, map, now), first);
  assertEquals([seen.length, asked.length, rows.size], [1, calls, 2]);
  const text = JSON.stringify([...rows.values()]).toLowerCase();
  assertEquals(
    ["aros", "aarhus", "odense", "udstilling"].filter((w) => text.includes(w)),
    [],
  );
  // Later checks only look at what is kept.
  assertEquals(await travelTo(db, "me", plan, ways, KEY, null, null, now), first);
});

Deno.test("without the planner's yes, a map or an answer nothing is known", async () => {
  const { run, seen } = fakeAi([{ name: "ARoS, Aarhus", country: "DK" }]);
  const { map } = fakeMap({ "ARoS, Aarhus": [2] }, { "Automobile 2": 16 });
  const no = fakeDb([]);
  assertEquals((await travelTo(no.db, "me", plan, ways, KEY, run, map, now)).size, 0);
  const me = fakeDb(["me"]);
  assertEquals((await travelTo(me.db, "me", plan, ways, KEY, run, null, now)).size, 0);
  assertEquals(seen.length, 0);
  const quiet = console.error;
  console.error = () => {};
  try {
    const down: AskMap = () => Promise.reject(new Error("down"));
    assertEquals((await travelTo(me.db, "me", plan, ways, KEY, run, down, now)).size, 0);
  } finally {
    console.error = quiet;
  }
  // Asked for again in an hour, not in the next search.
  assertEquals(
    [...me.rows.values()].map((r) => [r.shortest, r.read_at]),
    ways.map(() => [null, "2027-03-21T11:00:00.000Z"]),
  );
});

Deno.test("nothing is looked up for a plan with a name of our own and no place", async () => {
  const owners = ownersAsking([{ id: "mette", rules: [rule([[over40]])], home }]);
  assertEquals(owners[0].home, home);
  const { run, seen } = fakeAi([]);
  const bare = { ...plan, title: "Dinner", place: "" };
  const info = await eventInfo(fakeDb(["me"]).db, "me", bare, owners, () => KEY, run);
  assertEquals([info.travel?.size, seen.length], [0, 0]);
});

Deno.test("no map without its key, and no place in what is logged when it is down", async () => {
  const names = ["APPLE_MAPS_KEY_ID", "APPLE_MAPS_KEY", "APPLE_TEAM_ID"];
  for (const name of names) Deno.env.delete(name);
  assertEquals(appleMap(), null);
  const { privateKey } = (await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: "P-256" },
    true,
    ["sign", "verify"],
  )) as CryptoKeyPair;
  const bytes = new Uint8Array(await crypto.subtle.exportKey("pkcs8", privateKey));
  names.forEach((n) => Deno.env.set(n, "x"));
  Deno.env.set("APPLE_MAPS_KEY", btoa(String.fromCharCode(...bytes)));
  const seen: string[] = [];
  const map = appleMap((url) => {
    seen.push(String(url));
    return String(url).includes("/token")
      ? Promise.resolve(Response.json({ accessToken: "t", expiresInSeconds: 1800 }))
      : Promise.reject(new TypeError(`error sending request for url (${url})`));
  })!;
  const said = await map("search", { q: "Hemmeligt sted" }).then(
    () => "",
    (err) => String(err),
  );
  names.forEach((n) => Deno.env.delete(n));
  assertEquals(seen.length, 2);
  assertEquals(said, "Error: Apple's map didn't answer search (TypeError)");
});
