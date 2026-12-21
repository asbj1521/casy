import { assertEquals } from "jsr:@std/assert@1";
import { builtBlocks, type BuiltRule, cleanBuilt, cleanTest, Days, holds } from "./builtRules.ts";
import { forecastsFor, readForecast } from "./forecasts.ts";
import { checkDate } from "./ruleChecks.ts";
import { sayRule } from "./saidRule.ts";
import type { Db } from "./supabaseAdmin.ts";
import { TOWNS } from "./towns.ts";
import { type Hour, partsOf } from "./weather.ts";

const HOUR = 3_600_000;
const zone = "Europe/Copenhagen";
// A Tuesday, 04:00 in Denmark (summer time).
const now = Date.parse("2027-06-01T02:00:00Z");
const local = (day: number, hour: number) =>
  Date.parse("2027-05-31T22:00:00Z") + (day * 24 + hour) * HOUR;

/** Two days of fair weather by the hour, but for what is given. */
function forecast(other: (hour: number) => Partial<Hour> = () => ({}), hours = 48): Hour[] {
  return Array.from({ length: hours }, (_, i) => ({
    start: now + i * HOUR,
    end: now + (i + 1) * HOUR,
    temperature: 18,
    wind: 4,
    cloud: 10,
    wet: 0,
    falls: null,
    thunder: false,
    ...other(i + 4),
  }));
}
const rule = (any: unknown[], except: unknown[] = [], effect = "never"): BuiltRule =>
  cleanBuilt({ id: "r", effect, any, except })!;
const sky = (...is: string[]) => ({ fact: "sky", is });
const taken = (r: BuiltRule, hours: Hour[] | undefined, from: number, to: number) =>
  builtBlocks(
    [r],
    { groupId: "g", memberIds: ["me"], now, weather: hours && partsOf(hours, zone, now) },
    new Date(from),
    new Date(to),
  ).map((b) => [
    (Date.parse(b.start) - local(0, 0)) / HOUR,
    (Date.parse(b.end) - local(0, 0)) / HOUR,
  ]);

Deno.test("a test about the weather is stored only when it says something", () => {
  assertEquals(
    cleanTest({ fact: "sky", is: ["snow", "rain", "rain"] }) as unknown,
    sky("rain", "snow"),
  );
  assertEquals(cleanTest(sky("fog")), null);
  assertEquals(cleanTest({ fact: "temperature", min: -50, max: 50 }), null);
  assertEquals(cleanTest({ fact: "temperature", min: 20, max: 10 }), null);
  const warm = { fact: "temperature", min: 20, max: 50 };
  assertEquals(cleanTest({ ...warm, not: true }) as unknown, {
    fact: "temperature",
    min: -50,
    max: 19,
  });
  assertEquals(cleanTest({ fact: "wind", min: 10, max: 60, not: true }) as unknown, {
    fact: "wind",
    min: 0,
    max: 9,
  });
});

Deno.test("rain takes the part of the day it falls in, and one shower no more", () => {
  const rainy = forecast((h) => (h === 13 || h === 14 ? { wet: 1, falls: "rain", cloud: 90 } : {}));
  assertEquals(taken(rule([[sky("rain")]]), rainy, local(0, 5), local(1, 5)), [[11, 17]]);
  // A few drops are no rain.
  const drops = forecast((h) => (h === 13 ? { wet: 0.2, falls: "rain" } : {}));
  assertEquals(taken(rule([[sky("rain")]]), drops, local(0, 5), local(1, 5)), []);
  // One cloudy hour doesn't make the afternoon grey.
  const cloud = forecast((h) => (h === 15 ? { cloud: 100 } : {}));
  assertEquals(taken(rule([[]], [[sky("sunny")]]), cloud, local(0, 11), local(0, 17)), []);
});

Deno.test("past the forecast, or without one, no date is taken", () => {
  const only = rule([[]], [[sky("sunny")]]);
  assertEquals(taken(only, undefined, local(0, 5), local(9, 5)), []);
  const grey = forecast(() => ({ cloud: 100 }), 24);
  // It ends at 04:00 the next day: that night is not covered whole, but for the hour we forgive.
  assertEquals(taken(only, grey, local(0, 5), local(9, 5)), [[5, 29]]);
  const days = new Days(local(0, 5), local(3, 5));
  const context = { groupId: null, memberIds: [], now, weather: partsOf(grey, zone, now) };
  const truth = holds(only, days.range, (t) => days.truth(t, context));
  assertEquals(truth.may.at(-1)?.[1], days.range[1]);
});

Deno.test("degrees and wind are the part of the day's own", () => {
  const warm = forecast((h) => ({
    temperature: h >= 11 && h < 17 ? 23 : 15,
    wind: h >= 17 ? 12 : 3,
  }));
  const swim = rule([[]], [[{ fact: "temperature", min: 20, max: 50 }]]);
  assertEquals(taken(swim, warm, local(0, 5), local(0, 23)), [
    [5, 11],
    [17, 23],
  ]);
  const sail = rule([[{ fact: "wind", min: 10, max: 60 }]]);
  assertEquals(taken(sail, warm, local(0, 5), local(0, 23)), [[17, 23]]);
});

Deno.test("six hours at a time read as well as one", () => {
  const start = Date.parse("2027-06-03T00:00:00Z");
  const step = (n: number, wet: number) => ({
    time: new Date(start + n * 6 * HOUR).toISOString(),
    data: {
      instant: { details: { air_temperature: 12, wind_speed: 5, cloud_area_fraction: 95 } },
      next_6_hours: { summary: { symbol_code: "sleet" }, details: { precipitation_amount: wet } },
    },
  });
  const series = [0, 6, 6, 0, 0].map((wet, n) => step(n, wet));
  // The last one has nothing ahead of it, as in the real answer.
  const last = {
    time: new Date(start + 30 * HOUR).toISOString(),
    data: { instant: series[0].data.instant },
  };
  const hours = readForecast({ properties: { timeseries: [...series, last] } });
  assertEquals(hours.length, 5);
  assertEquals(hours[1].falls, "sleet");
  const parts = partsOf(hours, zone, start);
  assertEquals(
    parts.map((p) => p.sky),
    [
      ["cloudy"],
      ["cloudy", "rain", "snow"],
      ["cloudy", "rain", "snow"],
      ["cloudy", "rain", "snow"],
      ["cloudy"],
    ],
  );
  assertEquals(readForecast({ error: "no" }), []);
  assertEquals(readForecast({ properties: { timeseries: [{ time: "x" }, null] } }), []);
});

Deno.test("a sentence says what the rule does", () => {
  const names = { groups: new Map(), people: new Map(), states: new Map() };
  const say = (r: BuiltRule) => [sayRule(r, names, "da"), sayRule(r, names, "en")];
  assertEquals(say(rule([[sky("rain", "snow")]])), [
    "Aldrig når der er regn eller sne",
    "Never when it is raining or snowing",
  ]);
  assertEquals(say(rule([[]], [[sky("sunny")]])), [
    "Kun når der er solskin eller klart vejr",
    "Only when it is sunny or clear",
  ]);
  assertEquals(say(rule([[{ fact: "temperature", min: -50, max: 9 }]])), [
    "Aldrig når der er under 10 grader",
    "Never when it is under 10 degrees",
  ]);
  assertEquals(say(rule([[{ fact: "wind", min: 10, max: 60 }]])), [
    "Aldrig når vinden er mindst 10 m/s",
    "Never when the wind is at least 10 m/s",
  ]);
});

Deno.test("a forecast that turns against an agreed date is told, and one that suits isn't", () => {
  const date = { start: local(1, 13), end: local(1, 15) };
  const days = new Days(date.start, date.end);
  const check = (hours?: Hour[]) =>
    checkDate(
      [rule([[sky("rain")]])],
      {
        groupId: "g",
        memberIds: ["me"],
        now,
        coming: new Map(),
        weather: hours && partsOf(hours, zone, now),
      },
      date,
      days,
    ).map((f) => f.kind);
  assertEquals(check(), []);
  assertEquals(check(forecast()), []);
  assertEquals(check(forecast(() => ({ wet: 1, falls: "rain" }))), ["unmet"]);
});

// ---------------------------------------------------------------------------
// Getting them.

interface Saved {
  town: string;
  hours: Hour[];
  fetched_at: string | null;
  again_at: string;
  made: string | null;
}
/** Just enough of a database for `forecasts`. */
function table(rows: Saved[] = []) {
  const db = {
    from: () => ({
      select: () => ({
        in: (_: string, towns: string[]) =>
          Promise.resolve({ data: rows.filter((r) => towns.includes(r.town)), error: null }),
      }),
      upsert: (row: Saved) => {
        rows = [...rows.filter((r) => r.town !== row.town), row];
        return Promise.resolve({ error: null });
      },
    }),
  };
  return { db: db as unknown as Db, rows: () => rows };
}
const BODY = JSON.stringify({
  properties: {
    timeseries: Array.from({ length: 30 }, (_, i) => ({
      time: new Date(now + i * HOUR).toISOString(),
      data: {
        instant: { details: { air_temperature: 12, wind_speed: 5, cloud_area_fraction: 5 } },
        next_1_hours: {
          summary: { symbol_code: "clearsky_day" },
          details: { precipitation_amount: 0 },
        },
      },
    })),
  },
});

Deno.test(
  "a town is asked for once, says who calls, and is not asked for again too soon",
  async () => {
    const asked: { url: string; headers: Record<string, string> }[] = [];
    let answer = () =>
      new Response(BODY, {
        headers: { expires: new Date(now + HOUR / 2).toUTCString(), "last-modified": "then" },
      });
    const get = ((url: string, init: RequestInit) => {
      asked.push({ url, headers: init.headers as Record<string, string> });
      return Promise.resolve(answer());
    }) as unknown as typeof fetch;
    const { db, rows } = table();
    const ask = (at: number, contact: string | undefined = "test") =>
      forecastsFor(db, ["aarhus", "aarhus", "nowhere", null], at, get, contact);

    assertEquals((await ask(now)).get("aarhus")?.[1].sky, ["sunny"]);
    assertEquals(asked, [
      {
        url: "https://api.met.no/weatherapi/locationforecast/2.0/compact?lat=56.16&lon=10.2",
        headers: { "User-Agent": "test" },
      },
    ]);
    await ask(now + HOUR);
    assertEquals(asked.length, 1);

    // Unchanged: the kept one is good for as long again.
    answer = () => new Response(null, { status: 304 });
    await ask(now + 3 * HOUR);
    assertEquals(asked[1].headers["If-Modified-Since"], "then");
    assertEquals(rows()[0].hours.length, 30);

    // Down: what we have stands for a day, and it isn't asked for at every turn.
    answer = () => new Response("no", { status: 503 });
    assertEquals((await ask(now + 6 * HOUR)).has("aarhus"), true);
    await ask(now + 6 * HOUR + 60_000);
    assertEquals(asked.length, 3);
    assertEquals((await ask(now + 28 * HOUR)).has("aarhus"), false);
  },
);

Deno.test("without a way to reach us, nothing is asked", async () => {
  const get = (() => {
    throw new Error("asked");
  }) as unknown as typeof fetch;
  assertEquals((await forecastsFor(table().db, ["aarhus"], now, get, "")).size, 0);
});

Deno.test("the towns are Danish, each once", () => {
  assertEquals(new Set(TOWNS.map((t) => t.id)).size, TOWNS.length);
  assertEquals(
    TOWNS.filter(
      (t) => t.lat < 54.5 || t.lat > 57.8 || t.lon < 8 || t.lon > 15.2 || !/^[a-z-]+$/.test(t.id),
    ),
    [],
  );
});
