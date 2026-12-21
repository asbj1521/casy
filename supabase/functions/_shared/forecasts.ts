/**
 * Forecasts for the towns people picked (#297), from MET Norway
 * (api.met.no, CC BY 4.0), kept in `forecasts` and shared by everyone in a
 * town. MET is asked for a town, never told who or how many ask.
 *
 * Their terms: say which app calls and how to reach it, don't ask again before
 * the answer runs out, and send back when it was made. `WEATHER_CONTACT` is
 * that way to reach us ("https://... name@..."). Until it is set nothing is
 * ever asked, and rules about the weather say "don't know".
 */
import type { BuiltRule } from "./builtRules.ts";
import { asksWeather, type Hour, type Part, partsOf } from "./weather.ts";
import type { Db } from "./supabaseAdmin.ts";
import { DEFAULT_ZONE } from "./timezones.ts";
import { type Town, townOf } from "./towns.ts";

const URL_OF = (t: Town) =>
  `https://api.met.no/weatherapi/locationforecast/2.0/compact?lat=${t.lat}&lon=${t.lon}`;

/** Forecasts are made a few times a day: no point asking more often. */
const FRESH_MS = 2 * 3_600_000;
/** Past this a kept one says nothing any more. */
const STALE_MS = 24 * 3_600_000;
const RETRY_MS = 15 * 60_000;
const TIMEOUT_MS = 4_000;

const number = (v: unknown): v is number => typeof v === "number" && Number.isFinite(v);

/** MET's answer as the hours in it; empty when it isn't what we expect. */
export function readForecast(body: unknown): Hour[] {
  const series = (body as { properties?: { timeseries?: unknown } })?.properties?.timeseries;
  if (!Array.isArray(series)) return [];
  const out: Hour[] = [];
  for (let i = 0; i < series.length; i++) {
    const start = Date.parse(series[i]?.time);
    const next = Date.parse(series[i + 1]?.time);
    const data = series[i]?.data;
    const now = data?.instant?.details;
    if (!Number.isFinite(start)) continue;
    // Hour by hour for the first days, then every six.
    const hourly = data?.next_1_hours && (!Number.isFinite(next) || next - start <= 3_600_000);
    const ahead = hourly ? data.next_1_hours : data?.next_6_hours;
    const wet = ahead?.details?.precipitation_amount;
    if (!ahead || !number(wet)) continue;
    if (![now?.air_temperature, now?.wind_speed, now?.cloud_area_fraction].every(number)) continue;
    const length = (hourly ? 1 : 6) * 3_600_000;
    const symbol = String(ahead.summary?.symbol_code ?? "");
    out.push({
      start,
      end: Number.isFinite(next) ? Math.min(next, start + length) : start + length,
      temperature: now.air_temperature,
      wind: now.wind_speed,
      cloud: now.cloud_area_fraction,
      // Six hours of rain, though only part of them are this stretch's.
      wet: Number.isFinite(next) ? wet * Math.min(1, (next - start) / length) : wet,
      falls:
        wet <= 0
          ? null
          : symbol.includes("snow")
            ? "snow"
            : symbol.includes("sleet")
              ? "sleet"
              : "rain",
      thunder: symbol.includes("thunder"),
    });
  }
  return out.filter((h) => h.end > h.start);
}

interface Row {
  town: string;
  hours: Hour[];
  /** When it was got, and when it may be asked for again. */
  fetched_at: string | null;
  again_at: string;
  made: string | null;
}

/** How far a forecast reaches, and a day more: a search past it asks for none. */
const REACH_MS = 11 * 86_400_000;

/** The forecasts these people's rules need for a time from `from`: none when no rule asks. */
export function forecastsNear(
  db: Db,
  people: readonly { rules: readonly BuiltRule[]; town?: string | null }[],
  from: number,
  now = Date.now(),
): Promise<Map<string, Part[]>> {
  const towns =
    from < now + REACH_MS ? people.filter((p) => p.rules.some(asksWeather)).map((p) => p.town) : [];
  return forecastsFor(db, towns, now);
}

/**
 * The forecasts for these towns, by town, those we have one for. A stale one
 * is asked for again first; when that fails the kept one stands for a day.
 * Never throws: without a forecast nobody knows, which is an answer.
 */
export async function forecastsFor(
  db: Db,
  towns: readonly (string | null | undefined)[],
  now = Date.now(),
  get: typeof fetch = fetch,
  contact = Deno.env.get("WEATHER_CONTACT"),
): Promise<Map<string, Part[]>> {
  const out = new Map<string, Part[]>();
  const wanted = [...new Set(towns)].flatMap((id) => townOf(id) ?? []);
  if (wanted.length === 0) return out;
  try {
    const { data, error } = await db
      .from("forecasts")
      .select("town, hours, fetched_at, again_at, made")
      .in(
        "town",
        wanted.map((t) => t.id),
      );
    if (error) throw error;
    const kept = new Map((data as Row[]).map((r) => [r.town, r]));
    await Promise.all(
      wanted.map(async (town) => {
        let row = kept.get(town.id);
        if (contact && (!row || Date.parse(row.again_at) <= now)) {
          row = (await ask(db, town, row, now, get, contact)) ?? row;
        }
        if (!row?.fetched_at || now - Date.parse(row.fetched_at) > STALE_MS) return;
        out.set(town.id, partsOf(row.hours, DEFAULT_ZONE, now));
      }),
    );
  } catch (err) {
    console.error("forecasts: none", err);
  }
  return out;
}

async function ask(
  db: Db,
  town: Town,
  before: Row | undefined,
  now: number,
  get: typeof fetch,
  contact: string,
): Promise<Row | null> {
  let row: Row;
  try {
    const answer = await get(URL_OF(town), {
      headers: {
        "User-Agent": contact,
        ...(before?.made ? { "If-Modified-Since": before.made } : {}),
      },
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    const expires = Date.parse(answer.headers.get("expires") ?? "") || 0;
    const again_at = new Date(Math.max(expires, now + FRESH_MS)).toISOString();
    const fetched_at = new Date(now).toISOString();
    if (answer.status === 304 && before) {
      row = { ...before, fetched_at, again_at };
    } else {
      if (!answer.ok) throw new Error(`MET answered ${answer.status}`);
      const hours = readForecast(await answer.json());
      if (hours.length === 0) throw new Error("no hours in MET's answer");
      row = {
        town: town.id,
        hours,
        fetched_at,
        again_at,
        made: answer.headers.get("last-modified"),
      };
    }
  } catch (err) {
    console.error(`forecasts: ${town.id} not renewed`, err);
    row = {
      ...(before ?? { town: town.id, hours: [], fetched_at: null, made: null }),
      again_at: new Date(now + RETRY_MS).toISOString(),
    };
  }
  const { error } = await db.from("forecasts").upsert(row, { onConflict: "town" });
  if (error) console.error(`forecasts: ${town.id} not kept`, error);
  return row;
}
