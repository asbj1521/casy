/**
 * The signed-in person's own account:
 *
 * - data: everything Casy holds about them, for the profile's "Your data"
 *   (_shared/myData.ts). Credentials only by kind, never their values.
 * - export: the same, with every stored busy time, as a file to keep.
 * - ai-consent: says yes (`on: true`, with the wording's `version` they read) or takes the yes back (`on: false`) to
 *   Casy's AI using content from their calendar (#120); see _shared/aiAccess.ts.
 * - ai-share: switches the sending of their corrections of the AI to Casy for
 *   review on or off (#122), without touching the yes.
 * - corrections-delete: deletes every correction they have sent (#122).
 * - reasons-delete: deletes every reason they gave for not being able to make a date (#66).
 * - apple-token: right after a Sign in with Apple in the app (#138), its
 *   one-time `code`, kept (as a refresh token) only so the sign-in can be
 *   revoked when the account is deleted; see _shared/appleSignIn.ts.
 * - push-register: the phone's APNs `token` (#139), after the person said yes
 *   to notifications in the app, with the `lang` to write them in.
 * - push-unregister: forgets the phone's `token` (signing out).
 * - push-settings: which notification kinds are switched off, and for how many
 *   phones; push-set: one `kind` switched on or off (`on`).
 * - rules-all: everything Dine regler shows, in one answer (#323): what rules,
 *   built, states, town, winter-week and available below each answer by
 *   themselves, which apps from before it still ask for.
 * - rules: their personal rules (#66); rules-set: the whole list replaced by
 *   `rules`, checked whole (_shared/personalRules.ts), answered as saved.
 * - built: their rules built from tests (#292), each in words with the days it
 *   is about (_shared/saidRule.ts); built-set: the whole list replaced by
 *   `built`, checked whole; built-say: `built` said the same way, nothing kept.
 * - rule-asks: the named things their rules are about ("a night shift", #301),
 *   for their phone to find; rule-times: `times`, when those are, by key.
 *   Times only, never a title (_shared/namedTime.ts).
 * - states: what their rules can ask about that no calendar holds (#293,
 *   "exams"), with its days; states-set: the whole list replaced by `states`,
 *   checked whole; states-say: `states` said the same way, nothing kept.
 *   built-say takes `states` too, for a rule about one not kept yet.
 * - town: the town they picked for the weather in their rules (#297), and the
 *   ones to pick from; town-set: another `town` by id, or null for none.
 * - winter-week: the week the winter holiday is in where they live (#298, 7 or
 *   8 nearly everywhere, any from 5 to 12), or null until picked; winter-week-set: another `week`, or null for none.
 * - available: their available windows (#66, times free despite their
 *   calendar); available-set: the whole list replaced by `available`, checked
 *   whole (_shared/availableWindows.ts), answered as saved.
 * - delete: deletes the account and everything it owns, after the page has
 *   asked them to type a word to confirm (sent as `confirm: true`, so a stray
 *   call can't do it). See _shared/accounts.ts for what goes and what stays.
 *
 * Only ever the caller's own account: the id comes from their verified login
 * (_shared/auth.ts), never from the request.
 */
import { deleteAccount } from "../_shared/accounts.ts";
import { setAiConsent, setAiSharing } from "../_shared/aiAccess.ts";
import { saveAppleSignIn } from "../_shared/appleSignIn.ts";
import {
  cleanToken,
  readPushSettings,
  registerDevice,
  setPushKind,
  unregisterDevice,
} from "../_shared/push.ts";
import { exportMyData, readMyData } from "../_shared/myData.ts";
import { cleanRules, storedRules } from "../_shared/personalRules.ts";
import { cleanWindows, storedWindows } from "../_shared/availableWindows.ts";
import { TOWNS, townOf } from "../_shared/towns.ts";
import { homeOf, travelByOf } from "../_shared/travel.ts";
import { winterWeekOf } from "../_shared/schoolHolidays.ts";
import { asksOf, cleanTimes, stillAsked } from "../_shared/namedTime.ts";
import { type BuiltRule, cleanBuiltRules, storedBuilt } from "../_shared/builtRules.ts";
import { contextsIn, namesIn, ruleWorld } from "../_shared/ruleWorld.ts";
import { daysAhead, said, type SaidRule, saidState, type SaidState } from "../_shared/saidRule.ts";
import { cleanStates, firstEnd, type RuleState, storedStates } from "../_shared/ruleStates.ts";
import { requireCaller } from "../_shared/auth.ts";
import { HttpError, serve } from "../_shared/http.ts";
import { type Lang, langOf } from "../_shared/i18n.ts";
import { type Db, supabaseAdmin } from "../_shared/supabaseAdmin.ts";

serve("account", async (req, body) => {
  const db = supabaseAdmin();
  const caller = await requireCaller(req, db);
  const profileId = caller.id;

  switch (body.action) {
    case "data":
      return await readMyData(db, caller);
    case "export":
      return await exportMyData(db, caller);
    case "ai-consent": {
      if (typeof body.on !== "boolean") throw new HttpError(400, "on must be true or false");
      const shown = Number.isInteger(body.version) ? (body.version as number) : undefined;
      await setAiConsent(db, profileId, body.on, shown);
      return { outcome: body.on ? "given" : "withdrawn" };
    }
    case "ai-share": {
      if (typeof body.on !== "boolean") throw new HttpError(400, "on must be true or false");
      if (!(await setAiSharing(db, profileId, body.on))) {
        throw new HttpError(400, "Say yes to the AI using your calendar first.");
      }
      return { outcome: body.on ? "sharing" : "not sharing" };
    }
    case "corrections-delete": {
      const { error } = await db.from("ai_corrections").delete().eq("profile_id", profileId);
      if (error) throw error;
      return { outcome: "deleted" };
    }
    case "reasons-delete": {
      const { error } = await db.from("event_decline_reasons").delete().eq("profile_id", profileId);
      if (error) throw error;
      return { outcome: "deleted" };
    }
    case "apple-token": {
      if (typeof body.code !== "string" || !body.code) throw new HttpError(400, "code is required");
      await saveAppleSignIn(db, caller, body.code);
      return { outcome: "saved" };
    }
    case "push-register": {
      const lang = body.lang === "en" ? "en" : "da";
      await registerDevice(db, profileId, cleanToken(body.token), lang);
      return { outcome: "registered" };
    }
    case "push-unregister": {
      await unregisterDevice(db, profileId, cleanToken(body.token));
      return { outcome: "unregistered" };
    }
    case "push-settings":
      return await readPushSettings(db, profileId);
    case "push-set":
      return { off: await setPushKind(db, profileId, body.kind, body.on) };
    case "rules-all": {
      const { data, error } = await db
        .from("personal_rules")
        .select("rules, available, built, states, town, travel_by, winter_week")
        .eq("profile_id", profileId)
        .maybeSingle();
      if (error) throw error;
      const [built, states] = await Promise.all([
        inWords(db, profileId, storedBuilt(data?.built), langOf(req)),
        statesInWords(db, profileId, storedStates(data?.states), langOf(req)),
      ]);
      return {
        rules: storedRules(data?.rules),
        available: storedWindows(data?.available),
        built,
        states,
        ...townAnswer(data),
        week: winterWeekOf(data?.winter_week),
      };
    }
    case "rules": {
      const { data, error } = await db
        .from("personal_rules")
        .select("rules")
        .eq("profile_id", profileId)
        .maybeSingle();
      if (error) throw error;
      return { rules: storedRules(data?.rules) };
    }
    case "rules-set":
    case "rules-set-times": {
      const rules = cleanRules(body.rules);
      if (!rules) throw new HttpError(400, "Those rules can't be saved.");
      // Older clients omit the clock fields when saving unrelated edits.
      if (
        body.action === "rules-set" &&
        rules.some((r) => r.kind === "earlyStart" || r.kind === "restAfterLate")
      ) {
        const { data, error } = await db
          .from("personal_rules")
          .select("rules")
          .eq("profile_id", profileId)
          .maybeSingle();
        if (error) throw error;
        const previous = storedRules(data?.rules);
        for (const rule of rules) {
          if (rule.kind !== "earlyStart" && rule.kind !== "restAfterLate") continue;
          const old = previous.find((item) => item.id === rule.id);
          if (old?.kind === rule.kind && old.morning && !rule.morning) {
            rule.evening = old.evening;
            rule.morning = old.morning;
          }
        }
      }
      const { error } = await db
        .from("personal_rules")
        .upsert({ profile_id: profileId, rules, updated_at: new Date().toISOString() });
      if (error) throw error;
      return { rules };
    }
    case "built": {
      const { data, error } = await db
        .from("personal_rules")
        .select("built")
        .eq("profile_id", profileId)
        .maybeSingle();
      if (error) throw error;
      return { built: await inWords(db, profileId, storedBuilt(data?.built), langOf(req)) };
    }
    case "built-say":
    case "built-set": {
      const built = cleanBuiltRules(body.built);
      const unsaved = body.states === undefined ? undefined : cleanStates(body.states);
      if (!built || unsaved === null) throw new HttpError(400, "Those rules can't be saved.");
      if (body.action === "built-set") {
        // The times of what no rule asks about any more go with the rule (#301).
        const { data: kept, error: keptErr } = await db
          .from("personal_rules")
          .select("named")
          .eq("profile_id", profileId)
          .maybeSingle();
        if (keptErr) throw keptErr;
        const named = stillAsked(kept?.named, built);
        // Only these columns, as for the available windows below.
        const { error } = await db
          .from("personal_rules")
          .upsert(
            { profile_id: profileId, built, named, updated_at: new Date().toISOString() },
            { onConflict: "profile_id" },
          );
        if (error) throw error;
      }
      return { built: await inWords(db, profileId, built, langOf(req), unsaved) };
    }
    // What this person's phone is to find in their calendar, and what it found (#301).
    case "rule-asks":
    case "rule-times": {
      const { data, error } = await db
        .from("personal_rules")
        .select("built")
        .eq("profile_id", profileId)
        .maybeSingle();
      if (error) throw error;
      const asks = asksOf(storedBuilt(data?.built));
      if (body.action === "rule-asks") {
        // An app from before #299 can't tell which time is a thing's alone.
        return { asks: asks.filter((a) => !a.alone || body.alone === true) };
      }
      const named = cleanTimes(body.times, new Set(asks.map((a) => a.key)));
      if (!named)
        throw new HttpError(400, "times must be a list of what was asked, each with its spans");
      if (asks.length > 0) {
        const { error: failed } = await db
          .from("personal_rules")
          .update({ named, named_at: new Date().toISOString() })
          .eq("profile_id", profileId);
        if (failed) throw failed;
      }
      return { stored: Object.keys(named).length };
    }
    case "states": {
      const { data, error } = await db
        .from("personal_rules")
        .select("states")
        .eq("profile_id", profileId)
        .maybeSingle();
      if (error) throw error;
      return {
        states: await statesInWords(db, profileId, storedStates(data?.states), langOf(req)),
      };
    }
    case "states-say":
    case "states-set": {
      const states = cleanStates(body.states);
      if (!states) throw new HttpError(400, "Those periods can't be saved.");
      if (body.action === "states-set") {
        // Only these columns, as for the available windows below.
        const { error } = await db.from("personal_rules").upsert(
          {
            profile_id: profileId,
            states,
            states_end: firstEnd(states),
            updated_at: new Date().toISOString(),
          },
          { onConflict: "profile_id" },
        );
        if (error) throw error;
      }
      return { states: await statesInWords(db, profileId, states, langOf(req)) };
    }
    case "town": {
      const { data, error } = await db
        .from("personal_rules")
        .select("town, travel_by")
        .eq("profile_id", profileId)
        .maybeSingle();
      if (error) throw error;
      return townAnswer(data);
    }
    case "town-set": {
      const town = townOf(body.town)?.id ?? null;
      if (body.town !== null && town === null)
        throw new HttpError(400, "Pick a town from the list.");
      // Only this column, as for the available windows below.
      const { error } = await db
        .from("personal_rules")
        .upsert(
          { profile_id: profileId, town, updated_at: new Date().toISOString() },
          { onConflict: "profile_id" },
        );
      if (error) throw error;
      return { town };
    }
    case "travel-by-set": {
      const by = travelByOf(body.by);
      if (body.by !== null && by === null)
        throw new HttpError(400, "Pick how you get around from the list.");
      // Only this column, as for the available windows below.
      const { error } = await db
        .from("personal_rules")
        .upsert(
          { profile_id: profileId, travel_by: by, updated_at: new Date().toISOString() },
          { onConflict: "profile_id" },
        );
      if (error) throw error;
      return { by };
    }
    case "winter-week": {
      const { data, error } = await db
        .from("personal_rules")
        .select("winter_week")
        .eq("profile_id", profileId)
        .maybeSingle();
      if (error) throw error;
      return { week: winterWeekOf(data?.winter_week) };
    }
    case "winter-week-set": {
      const week = winterWeekOf(body.week);
      if (body.week !== null && week === null)
        throw new HttpError(400, "Pick a week from 5 to 12.");
      // Only this column, as for the available windows below.
      const { error } = await db
        .from("personal_rules")
        .upsert(
          { profile_id: profileId, winter_week: week, updated_at: new Date().toISOString() },
          { onConflict: "profile_id" },
        );
      if (error) throw error;
      return { week };
    }
    case "available": {
      const { data, error } = await db
        .from("personal_rules")
        .select("available")
        .eq("profile_id", profileId)
        .maybeSingle();
      if (error) throw error;
      return { available: storedWindows(data?.available) };
    }
    case "available-set": {
      const available = cleanWindows(body.available);
      if (!available) throw new HttpError(400, "Those times can't be saved.");
      // An upsert of only this column keeps the rules of an existing row; a new
      // row starts with none.
      const { error } = await db
        .from("personal_rules")
        .upsert(
          { profile_id: profileId, available, updated_at: new Date().toISOString() },
          { onConflict: "profile_id" },
        );
      if (error) throw error;
      return { available };
    }
    case "delete": {
      if (body.confirm !== true) throw new HttpError(400, "confirm must be true");
      const { leftGroups, deletedGroups } = await deleteAccount(db, profileId);
      console.log(
        `account ${profileId} deleted itself; left ${leftGroups} groups, ${deletedGroups} deleted`,
      );
      return { outcome: "deleted" };
    }
    default:
      throw new HttpError(400, "Unknown action");
  }
});

/** The town and the way around they picked, and the towns to pick from. */
function townAnswer(row: Parameters<typeof homeOf>[0]) {
  return { ...homeOf(row), towns: TOWNS.map(({ id, name }) => ({ id, name })) };
}

/** Rules as a screen shows them: in words, with the days each is about. */
async function inWords(
  db: Db,
  me: string,
  built: BuiltRule[],
  lang: Lang,
  unsaved: RuleState[] = [],
): Promise<SaidRule[]> {
  if (built.length === 0) return [];
  const world = await ruleWorld(db, me);
  const changed = new Set(unsaved.map((s) => s.id));
  world.states = [...unsaved, ...world.states.filter((s) => !changed.has(s.id))];
  const now = Date.now();
  const days = daysAhead(now);
  return built.map((r) => said(r, namesIn(world), contextsIn(world, now), now, lang, days));
}

/** States as a screen shows them: their days in words, and whether a rule asks about each. */
async function statesInWords(
  db: Db,
  me: string,
  states: RuleState[],
  lang: Lang,
): Promise<SaidState[]> {
  if (states.length === 0) return [];
  const { data, error } = await db
    .from("personal_rules")
    .select("built, winter_week")
    .eq("profile_id", me)
    .maybeSingle();
  if (error) throw error;
  const now = Date.now();
  const days = daysAhead(now);
  const rules = storedBuilt(data?.built);
  const week = winterWeekOf(data?.winter_week);
  return states.map((s) => saidState(s, rules, now, lang, days, week));
}
