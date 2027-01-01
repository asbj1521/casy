/**
 * A stand-in for Casy's Edge Functions: each function and action answered
 * from the made-up world (world.ts), the way the real one answers. Actions
 * that change something change the world, so the next list shows it, as on
 * the live site. Anything it doesn't know is reported, and fails the test
 * (fixtures.ts), rather than quietly answering nothing.
 */
import type { CalendarConnectionStatus } from "@/api/calendars";
import type { EventResponse, SuggestedEvent } from "@/api/events";
import type { PlanAnswer } from "@/api/planAi";
import type { EntriesProposal } from "@/api/entries";
import type { AiPlan } from "@/lib/aiPlan";
import type { CasyEntry } from "@/lib/casyEntries";
// A rule's words and days are the real server's: the app shows them as they come.
import { asksOf, cleanTimes, storedTimes } from "../supabase/functions/_shared/namedTime.ts";
import {
  type BuiltRule,
  builtBlocks,
  cleanBuiltRules,
} from "../supabase/functions/_shared/builtRules.ts";
import {
  cleanStates,
  type RuleState,
  statesById,
} from "../supabase/functions/_shared/ruleStates.ts";
import { said, saidState } from "../supabase/functions/_shared/saidRule.ts";
import { winterWeekOf } from "../supabase/functions/_shared/schoolHolidays.ts";
import { TOWNS, townOf } from "../supabase/functions/_shared/towns.ts";
import { homeOf, travelByOf } from "../supabase/functions/_shared/travel.ts";
import {
  adminOverview,
  askedEvent,
  blindEvent,
  groupBusy,
  ME,
  myData,
  myOverview,
  NOW,
  PEOPLE,
  type World,
} from "./world";

/** One transparent pixel, for an invite with a picture. */
const PICTURE =
  "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==";

export interface FunctionCall {
  name: string;
  params: URLSearchParams;
  body: Record<string, unknown>;
}

export type Answer = { status: number; json: unknown };

const ok = (json: unknown): Answer => ({ status: 200, json });

/** An account just connected (a link, an Apple account): one calendar, synced now, nothing busy yet. */
function connectionOf(
  provider: "ics" | "apple",
  label: string,
  n: number,
): CalendarConnectionStatus {
  return {
    id: `conn-${provider}-${n + 1}`,
    provider,
    status: "connected",
    account_label: label,
    error_message: null,
    created_at: NOW,
    last_synced_at: NOW,
    last_sync_attempt_at: NOW,
    sync_error: null,
    needs_reconnect: false,
    calendar_sources: [
      {
        id: `cal-${provider}-${n + 1}`,
        display_name: provider === "apple" ? "Kalender" : label,
        custom_name: null,
        purpose: null,
        purpose_source: null,
        priority: "normal",
        writable: provider === "apple",
        external_id: null,
      },
    ],
    busyCount: 0,
  };
}
const fail = (status: number, error: string): Answer => ({ status, json: { error } });

/** A vote's deadline as the server sets it (#179): none for null, 3 days for an older app. */
function answerBy(days: unknown): string | null {
  if (days === null) return null;
  const n = typeof days === "number" ? days : 3;
  return new Date(Date.parse(NOW) + n * 24 * 60 * 60 * 1000).toISOString();
}

/** As `may_run_event` (#339): the suggester, or anyone left once they are gone. */
const runsEvent = (event: SuggestedEvent) => event.createdBy.isYou || event.createdBy.gone === true;

export class FakeBackend {
  /** What a sign-in with Apple's token answers for the account (#245); null: the usual person. */
  appleUser: Record<string, unknown> | null = null;
  /** An Apple sign-in or link Supabase turns down, as its error body (#245). */
  appleFails: { error_code: string; msg: string } | null = null;
  /** Calls nobody answers, as "function action": the test fails if any. */
  readonly unknown: string[] = [];
  /** Every call made, in order, for tests that check what the page sent. */
  readonly calls: FunctionCall[] = [];

  readonly world: World;
  private eventLevels = new Map<string, string>();

  constructor(world: World) {
    this.world = world;
  }

  answer(call: FunctionCall): Answer {
    this.calls.push(call);
    const action = typeof call.body.action === "string" ? call.body.action : "";
    const answer = this.route(call, action);
    if (!answer) {
      this.unknown.push(`${call.name} ${action}`.trim());
      return fail(404, `The test backend doesn't know ${call.name} ${action}`);
    }
    return answer;
  }

  private changed() {
    this.world.version++;
  }

  private route({ name, params, body }: FunctionCall, action: string): Answer | undefined {
    const w = this.world;
    switch (name) {
      case "groups":
        return this.groups(action, body);
      case "events":
        return this.events(action, body);
      case "blind-dates":
        return this.blindDates(action, body);
      case "calendar-status":
        return ok({ connections: w.connections });
      case "calendar-busy": {
        const data = myOverview(w, params.get("from") ?? NOW, params.get("to") ?? NOW);
        return ok({
          ...data,
          blocks: data.blocks.map((b) => ({
            ...b,
            eventPriority: this.eventLevels.get(
              [b.calendarId, Date.parse(b.start), Date.parse(b.end)].join("/"),
            ),
          })),
        });
      }
      case "calendar-primary":
        if (action === "get") return ok({ primary: w.primary });
        if (action === "set") {
          const id = body.calendarId as string | null;
          w.primary = id ? { calendarId: id, autoAdd: w.primary?.autoAdd ?? false } : null;
          return ok({ primary: w.primary });
        }
        if (action === "auto-add" && w.primary) {
          w.primary = { ...w.primary, autoAdd: body.autoAdd === true };
          return ok({ primary: w.primary });
        }
        return undefined;
      case "calendar-set-purpose": {
        if (action === "event-priority") {
          const key = [
            body.calendarId,
            Date.parse(String(body.start)),
            Date.parse(String(body.end)),
          ].join("/");
          if (body.level === "inherit") this.eventLevels.delete(key);
          else this.eventLevels.set(key, String(body.level));
          return ok({ level: body.level });
        }
        // A category picked or cleared by hand is the owner's for good (#118).
        const source = w.connections
          .flatMap((c) => c.calendar_sources)
          .find((s) => s.id === body.calendarId);
        if (source && "purpose" in body) {
          source.purpose = body.purpose as typeof source.purpose;
          source.purpose_source = "user";
          (source as { category_name?: string | null }).category_name =
            (body.categoryName as string | null | undefined) ?? null;
          this.changed();
        }
        if (source && "priority" in body) {
          source.priority = body.priority as typeof source.priority;
          this.changed();
        }
        if (source && "included" in body) {
          (source as { included?: boolean }).included = body.included as boolean;
          this.changed();
        }
        if (source && "name" in body) {
          const name = typeof body.name === "string" ? body.name.trim() : "";
          source.custom_name = name || null;
          this.changed();
        }
        return ok({});
      }
      case "calendar-add-ics": {
        // As the real one, without fetching: a link that starts like a feed is
        // one calendar with nothing busy yet, anything else is refused.
        const url = typeof body.url === "string" ? body.url.trim() : "";
        if (!/^(https?|webcal):\/\//i.test(url))
          return fail(400, "That doesn't look like a calendar link.");
        const label = (typeof body.name === "string" && body.name.trim()) || "Kalenderlink";
        w.connections.push(connectionOf("ics", label, w.connections.length));
        this.changed();
        return ok({ connectionId: `conn-ics-${w.connections.length}`, label, busyBlocks: 0 });
      }
      case "calendar-add-apple": {
        const username = typeof body.username === "string" ? body.username.trim() : "";
        if (body.password !== "abcd-efgh-ijkl-mnop") {
          return fail(400, "Apple didn't accept that password.");
        }
        w.connections.push(connectionOf("apple", username, w.connections.length));
        this.changed();
        return ok({
          connectionId: `conn-apple-${w.connections.length}`,
          label: username,
          calendars: 1,
          busyBlocks: 0,
          skippedEvents: 0,
        });
      }
      case "calendar-categorize": {
        // As the real one, without the AI: every untouched calendar in a
        // connected account becomes "school", guessed.
        const categorized = w.connections
          .filter((c) => c.status === "connected")
          .flatMap((c) => c.calendar_sources)
          .filter((s) => s.purpose === null && s.purpose_source === null)
          .map((s) => {
            s.purpose = "school";
            s.purpose_source = "ai";
            return { calendarId: s.id, purpose: s.purpose };
          });
        if (categorized.length > 0) this.changed();
        return ok({ categorized });
      }
      case "event-profile":
        // As the real one, without the AI: every event an evening out.
        return ok({
          profile: {
            v: 1,
            effects: ["alcohol"],
            runsLate: true,
            strain: "moderate",
            recoveryDays: 0,
            outdoors: false,
            daylight: false,
            confidence: "medium",
            reason: "",
          },
          left: 39,
        });
      case "calendar-label": {
        // Only the iPhone app labels events, which the browser tests can't
        // be; answered as the real one would, every event an ordinary one.
        const events = (Array.isArray(body.events) ? body.events : []) as {
          title?: string;
          allDay?: boolean;
        }[];
        // A title that starts with "Fly" is a flight, so the app's trip reading has one (#282).
        const labels = events.map((e) => ({
          kind: /^fly\b/i.test(e.title ?? "") ? "flight" : "other",
          importance: "normal",
          prepDays: 0,
          avoidBefore: [],
          recoveryDays: 0,
          strain: "light",
          // What an all-day event takes (#310): an internship the working hours, else no idea.
          ...(e.allDay ? { takes: /^praktik/i.test(e.title ?? "") ? "daytime" : "unsure" } : {}),
          confidence: "low",
          reason: "",
        }));
        return ok({ labels, left: 19 });
      }
      case "trip-legs": {
        // Only the iPhone app reads trips: every event a flight from home to Oslo.
        const events = Array.isArray(body.events) ? body.events : [];
        const legs = events.map(() => ({
          mode: "flight",
          from: "HOME",
          to: "Oslo",
          confidence: "high",
        }));
        return ok({ legs, left: 19 });
      }
      case "app-version":
        return ok({
          minVersion: w.minAppVersion,
          storeUrl: "https://apps.apple.com/dk/app/casy/id0000000000",
        });
      case "calendar-sync":
        return ok({ results: w.connections.map(() => ({ ok: true })) });
      case "calendar-disconnect":
        w.connections = w.connections.filter((c) => c.id !== body.connectionId);
        if (
          !w.connections.some((c) => c.calendar_sources.some((s) => s.id === w.primary?.calendarId))
        )
          w.primary = null;
        this.changed();
        return ok({});
      case "calendar-phone": {
        // Only the iPhone app sends the phone's calendars. A plain update is
        // answered as for a phone whose connection was removed, unless the app's
        // own test connected one (conn-phone, #282); connecting makes one.
        // Or the one a parity shot made this phone's (#202), so its page keeps its month.
        const phoneId = w.connections.some((c) => c.id === "conn-phone")
          ? "conn-phone"
          : w.phoneConnection;
        const phone = phoneId !== undefined;
        if (action === "writes") return ok(phone ? { tasks: [], check: [] } : { gone: true });
        if (action === "written") return ok({});
        const sent = Array.isArray(body.calendars)
          ? (body.calendars as {
              id?: string;
              blocks?: { start: string; end: string; guess?: string }[];
            }[])
          : [];
        // The all-day events the phone's AI said something about (#310) are drawn with it.
        for (const c of sent) {
          const source = w.connections
            .find((k) => k.id === "conn-phone")
            ?.calendar_sources.find((s) => s.external_id === c.id);
          if (!source) continue;
          w.guessed = (c.blocks ?? [])
            .filter((b) => b.guess && w.aiConsent && !w.aiConsentOld)
            .map((b) => ({ calendarId: source.id, ...b }));
        }
        const busyBlocks = sent.reduce((n, c) => n + (c.blocks?.length ?? 0), 0);
        if (phone) return ok({ connectionId: phoneId, calendars: sent.length, busyBlocks });
        return body.create === true
          ? ok({ connectionId: "c-phone", calendars: 1, busyBlocks: 0 })
          : ok({ gone: true });
      }
      case "day-facts":
        return ok({ saved: true });
      case "oauth-google-start":
      case "oauth-outlook-start":
        return ok({ url: `https://consent.test/${name}` });
      case "account":
        if (action === "data") return ok(myData(w));
        if (action === "export") return ok({ ...myData(w), busyTimes: [] });
        if (action === "ai-consent") {
          w.aiConsent = body.on === true;
          // Without the wording they read, as from an app from before it was sent: an older one.
          w.aiConsentOld = typeof body.version !== "number";
          return ok({ outcome: w.aiConsent ? "given" : "withdrawn" });
        }
        if (action === "apple-token") return ok({ outcome: "saved" });
        if (action === "push-register") return ok({ outcome: "registered" });
        if (action === "push-unregister") return ok({ outcome: "unregistered" });
        if (action === "push-settings") return ok({ off: w.pushOff, devices: 1 });
        // Personal rules (#66): kept as sent; the real function checks them whole.
        // Everything Dine regler shows, in one answer (#323).
        if (action === "rules-all") {
          return ok({
            rules: w.rules,
            available: w.available,
            built: this.inWords(w.built, params),
            states: this.statesInWords(w.states, params),
            ...homeOf({ town: w.town, travel_by: w.travelBy }),
            towns: TOWNS.map(({ id, name }) => ({ id, name })),
            week: w.winterWeek,
          });
        }
        if (action === "rules") return ok({ rules: w.rules });
        if (action === "rules-set" || action === "rules-set-times") {
          if (!Array.isArray(body.rules)) return fail(400, "Those rules can't be saved.");
          w.rules = body.rules;
          return ok({ rules: w.rules });
        }
        // Rules built from tests (#292): checked and said as the real function does.
        if (action === "rule-asks") return ok({ asks: asksOf(w.built) });
        if (action === "rule-times") {
          const named = cleanTimes(body.times, new Set(asksOf(w.built).map((a) => a.key)));
          if (!named) return fail(400, "Tiderne kunne ikke gemmes.");
          w.ruleTimes = named;
          return ok({ stored: Object.keys(named).length });
        }
        if (action === "built") return ok({ built: this.inWords(w.built, params) });
        if (action === "built-say" || action === "built-set") {
          const built = cleanBuiltRules(body.built);
          const unsaved = cleanStates(body.states ?? []);
          if (!built || !unsaved) return fail(400, "Reglerne kunne ikke gemmes.");
          if (action === "built-set") w.built = built;
          return ok({ built: this.inWords(built, params, unsaved) });
        }
        // States told once (#293), checked and said as the real function does.
        if (action === "states") return ok({ states: this.statesInWords(w.states, params) });
        if (action === "states-say" || action === "states-set") {
          const states = cleanStates(body.states);
          if (!states) return fail(400, "Perioderne kunne ikke gemmes.");
          if (action === "states-set") w.states = states;
          return ok({ states: this.statesInWords(states, params) });
        }
        // The town for the weather in the rules (#297), from the real list.
        if (action === "town") {
          return ok({
            ...homeOf({ town: w.town, travel_by: w.travelBy }),
            towns: TOWNS.map(({ id, name }) => ({ id, name })),
          });
        }
        if (action === "town-set") {
          if (body.town !== null && !townOf(body.town)) return fail(400, "Vælg en by fra listen.");
          w.town = townOf(body.town)?.id ?? null;
          return ok({ town: w.town });
        }
        // How they get around (#305).
        if (action === "travel-by-set") {
          w.travelBy = travelByOf(body.by);
          if (!w.travelBy) return fail(400, "Vælg fra listen, hvordan du kommer rundt.");
          return ok({ by: w.travelBy });
        }
        // The week of the winter holiday (#298).
        if (action === "winter-week") return ok({ week: w.winterWeek });
        if (action === "winter-week-set") {
          const week = winterWeekOf(body.week);
          if (body.week !== null && week === null) return fail(400, "Vælg en uge fra 5 til 12.");
          w.winterWeek = week;
          return ok({ week });
        }
        // Available windows (#66): kept as sent, like the rules.
        if (action === "available") return ok({ available: w.available });
        if (action === "available-set") {
          if (!Array.isArray(body.available)) return fail(400, "Those times can't be saved.");
          w.available = body.available;
          return ok({ available: w.available });
        }
        if (action === "push-set") {
          w.pushOff =
            body.on === true
              ? w.pushOff.filter((k) => k !== body.kind)
              : [...new Set([...w.pushOff, String(body.kind)])];
          return ok({ off: w.pushOff });
        }
        if (action === "reasons-delete") {
          for (const event of w.events) this.reason(event, null);
          return ok({ outcome: "deleted" });
        }
        if (action === "delete") return ok({});
        return undefined;
      case "admin":
        if (action === "status") return ok({ isAdmin: w.admin !== false });
        if (!w.admin) return fail(403, "Kun for administratorer.");
        if (action === "pushTest") return ok({ sent: 1, failed: [] });
        if (action === "reports") return ok({ reports: w.reports });
        if (action === "reportHandled") {
          w.reports = w.reports.filter((r) => r.id !== body.id);
          return ok({ outcome: "handled" });
        }
        // A reported profile picture taken down (#187): gone from the report too.
        if (action === "removeGroupPicture") {
          const g = w.groups.find((x) => x.id === body.groupId);
          if (g) g.pictureUrl = null;
          for (const r of w.reports) if (r.groupId === body.groupId) r.pictureUrl = null;
          return ok({ outcome: "removed" });
        }
        if (action === "removeAvatar") {
          for (const r of w.reports) {
            if (r.content.memberId === body.memberId) r.pictureUrl = null;
          }
          return ok({ outcome: "removed" });
        }
        if (action === "overview") {
          const overview = adminOverview(w);
          return ok({
            ...overview,
            users: overview.users.filter((u) => !w.adminDeleted.has(u.id)),
          });
        }
        // Admin mode's actions (#198's native Admin): what the real function
        // answers, the world changed as far as the overview shows it.
        if (action === "deleteGroup") return ok({ outcome: "deleted" });
        if (action === "removeMember") return ok({ outcome: "left" });
        if (action === "deleteUser") {
          w.adminDeleted.add(String(body.profileId));
          return ok({ outcome: "deleted", leftGroups: 1, deletedGroups: 0 });
        }
        if (action === "syncUser") return ok({ synced: 1, failed: 0, busyBlocks: 3 });
        if (action === "syncConnection") return ok({ ok: true, busyBlocks: 3 });
        if (action === "wakePhones") {
          const phones = w.adminConnections.filter((c) => c.provider === "device");
          const can = phones.filter((c) => c.canWake);
          // The first answers at once, the others not at all.
          can.forEach((c, i) => {
            c.wokenAt = NOW;
            if (i === 0) Object.assign(c, { answeredAt: NOW, lastSyncedAt: NOW });
          });
          return ok({ woken: can.length, refused: 0, cannot: phones.length - can.length });
        }
        if (action === "setAiTester") {
          const id = String(body.profileId);
          if (body.allowed) w.testers.add(id);
          else w.testers.delete(id);
          return ok({ tester: body.allowed === true });
        }
        return undefined;
      case "plan-ai":
        return this.planAi(body);
      case "entries-ai":
        return this.entriesAi(body);
      case "rules-ai":
        return body.built === true ? this.builtRulesAi(body, params) : this.rulesAi(body);
      case "reason-ai":
        return this.reasonAi(body);
      case "calendar-entries":
        return this.calendarEntries(action, body);
      case "plan-presets":
        return this.planPresets(action, body);
      case "pictures":
        return this.pictures(action, body);
      default:
        return undefined;
    }
  }

  /**
   * Say your rules (#66), always the same proposals: a first description is
   * two rules and a window, more adds Sundays free; "eksamen" is asked about,
   * and "bare noget vrøvl" can't be read. Rule kinds are the app's alone, so
   * they are untyped here.
   */
  private rulesAi(body: Record<string, unknown>): Answer {
    if (body.text === "bare noget vrøvl") {
      return fail(422, "Vi kunne ikke få en regel ud af det. Prøv at sige det på en anden måde.");
    }
    if (body.text === "ro til min eksamen") {
      return ok({ rules: [], windows: [], message: "Hvornår er din eksamen?", left: 29 });
    }
    const current = body.current as { rules: unknown[]; windows: unknown[] } | undefined;
    if (current) {
      const sunday = { id: "ai-sunday", kind: "dayFree", strength: "never", days: [7] };
      return ok({ ...current, rules: [...current.rules, sunday], message: null, left: 28 });
    }
    return ok({
      rules: [
        { id: "ai-mornings", kind: "notBefore", strength: "never", time: "10:00", days: [6, 7] },
        { id: "ai-week", kind: "perWeek", strength: "never", max: 2 },
      ],
      windows: [
        {
          id: "ai-fridays",
          from: "2026-11-01",
          to: "2026-11-30",
          days: [5],
          includeNever: false,
          start: "17:00",
          end: "23:00",
        },
      ],
      message: null,
      left: 29,
    });
  }

  /** Everyone's time in a group, with Mia's never rules taken out of hers; a plan named "Middag" is a dinner. */
  private busyWithRules(body: Record<string, unknown>) {
    const w = this.world;
    const [from, to] = [body.from, body.to] as string[];
    const groupId = typeof body.groupId === "string" ? body.groupId : null;
    const answer = groupBusy(
      w,
      groupId ?? (body.profileIds as string[]),
      from,
      to,
      body.maybe === true,
    );
    const rules = w.built.filter((r) => r.effect === "never");
    if (rules.length === 0 || !answer.busy[ME.id]) return answer;
    const title = (body.plan as { title?: string } | undefined)?.title;
    const context = {
      groupId,
      memberIds: Object.keys(answer.busy),
      now: Date.parse(NOW),
      states: statesById(w.states),
      named: storedTimes(w.ruleTimes),
      winterWeek: w.winterWeek,
      event: {
        by: ME.id,
        minutes: null,
        repeats: null,
        reads: new Map([["is:dinner", title === undefined ? null : title === "Middag"]]),
      },
    };
    const blocks = builtBlocks(rules, context, new Date(from), new Date(to));
    answer.busy[ME.id].push(...blocks.map(({ start, end }) => ({ start, end })));
    return { ...answer, aboutPlan: true };
  }

  private statesInWords(
    states: RuleState[],
    params: URLSearchParams,
    rules: BuiltRule[] = this.world.built,
  ) {
    const lang = params.get("lang") === "da" ? "da" : "en";
    return states.map((s) =>
      saidState(s, rules, Date.parse(NOW), lang, undefined, this.world.winterWeek),
    );
  }

  private inWords(built: BuiltRule[], params: URLSearchParams, unsaved: RuleState[] = []) {
    const kept = this.world.states.filter((s) => !unsaved.some((u) => u.id === s.id));
    const all = [...unsaved, ...kept];
    const states = statesById(all);
    const groups = this.world.groups;
    const named = storedTimes(this.world.ruleTimes);
    const { winterWeek } = this.world;
    const now = Date.parse(NOW);
    const names = {
      groups: new Map(groups.map((g) => [g.id, g.name])),
      people: new Map(groups.flatMap((g) => g.members.map((m) => [m.profileId, m.name] as const))),
      states: new Map(all.map((s) => [s.id, s.name])),
      town: this.world.town ?? undefined,
      travelBy: this.world.travelBy,
      winterWeek,
    };
    const contexts = [
      ...groups.map((g) => ({
        groupId: g.id,
        memberIds: g.members.map((m) => m.profileId),
        now,
        states,
        named,
        winterWeek,
      })),
      { groupId: null, memberIds: [ME.id], now, states, named, winterWeek },
    ];
    const lang = params.get("lang") === "da" ? "da" : "en";
    return built.map((rule) => said(rule, names, contexts, now, lang));
  }

  /**
   * Say any rule (#292): "ikke fredagsbar uden Freja" is one rule of several
   * tests, "ikke løb tidligt" is read in two ways to pick between, "kun når
   * jeg ikke har børnene" tells of a state without days (#293), then asked for
   * and answered with "lige uger", "kun fredage med Freja" asks who comes, and everything else is as for an older app.
   */
  private builtRulesAi(body: Record<string, unknown>, params: URLSearchParams): Answer {
    const said = (message: string | null, ...built: BuiltRule[]) => ({
      rules: [],
      windows: [],
      states: [] as unknown[],
      built: this.inWords(built, params),
      message,
    });
    const one = { alternatives: [], doubt: null, left: 29 };
    if (body.text === "ikke fredagsbar uden Freja") {
      const rule: BuiltRule = {
        id: "ai-friday",
        effect: "never",
        any: [
          [
            { fact: "group", groups: ["g-friday"] },
            { fact: "weekday", days: [5] },
            { fact: "month", months: [10, 11] },
            { fact: "clock", from: "05:00", to: "19:00" },
          ],
        ],
        except: [[{ fact: "member", people: ["p-freja"] }]],
      };
      return ok({ ...said(null, rule), ...one });
    }
    if (body.text === "ikke løb tidligt") {
      const running = { fact: "group", groups: ["g-running"] } as const;
      const early = { fact: "clock", from: "05:00", to: "10:00" } as const;
      const readings = [
        [running, early],
        [running, early, { fact: "weekday", days: [6, 7] } as const],
      ].map((all, i) =>
        said(null, {
          id: `ai-run-${i}`,
          effect: "never",
          any: [all.map((t) => ({ ...t })) as BuiltRule["any"][number]],
          except: [],
        }),
      );
      const doubt = { at: "2026-10-08T07:00:00.000Z", group: "Løbeklubben" };
      return ok({ ...readings[0], alternatives: readings, doubt, left: 28 });
    }
    if (body.text === "ikke dagen efter en nattevagt") {
      const rule: BuiltRule = {
        id: "ai-night",
        effect: "never",
        any: [
          [{ fact: "named", kinds: ["shift"], words: [], night: true, when: "after", days: 1 }],
        ],
        except: [],
      };
      return ok({ ...said(null, rule), ...one });
    }
    if (body.text === "drop fitness for fredagsbaren") {
      const rule: BuiltRule = {
        id: "ai-can",
        effect: "can",
        any: [
          [
            { fact: "group", groups: ["g-friday"] },
            {
              fact: "named",
              kinds: [],
              words: ["fitness"],
              night: false,
              when: "during",
              days: 0,
              alone: true,
            },
          ],
        ],
        except: [],
      };
      return ok({ ...said(null, rule), ...one });
    }
    if (body.text === "fredagsbar er altid to timer på Café Viggo") {
      const rule: BuiltRule = {
        id: "ai-set",
        effect: "set",
        any: [[{ fact: "group", groups: ["g-friday"] }]],
        except: [],
        set: [
          { fact: "starts", hour: 19 },
          { fact: "lasts", minutes: 120 },
          { fact: "where", place: "Café Viggo" },
        ],
      };
      return ok({ ...said(null, rule), ...one });
    }
    if (body.text === "find en lørdag, hvis jeg ikke har set fredagsbaren i seks uger") {
      const rule: BuiltRule = {
        id: "ai-nudge",
        effect: "nudge",
        any: [[{ fact: "group", groups: ["g-friday"] }]],
        except: [],
        set: [
          { fact: "unmet", days: 42 },
          { fact: "weekday", days: [6] },
          { fact: "starts", hour: 19 },
        ],
      };
      return ok({ ...said(null, rule), ...one });
    }
    if (body.text === "sig altid ja til fredagsbar") {
      const rule: BuiltRule = {
        id: "ai-yes",
        effect: "yes",
        any: [[{ fact: "group", groups: ["g-friday"] }]],
        except: [],
      };
      return ok({ ...said(null, rule), ...one });
    }
    if (body.text === "kun hvis jeg har fået løn") {
      const rule: BuiltRule = {
        id: "ai-paid",
        effect: "never",
        any: [[]],
        except: [[{ fact: "answer", question: "Har du fået løn?" }]],
      };
      return ok({ ...said(null, rule), ...one });
    }
    if (body.text === "over 40 minutter væk kun i weekenden") {
      const rule: BuiltRule = {
        id: "ai-far",
        effect: "never",
        any: [[{ fact: "travel", min: 41, max: 1440 }]],
        except: [[{ fact: "weekday", days: [6, 7] }]],
      };
      return ok({ ...said(null, rule), ...one });
    }
    if (body.text === "ikke i regnvejr") {
      const rule: BuiltRule = {
        id: "ai-rain",
        effect: "never",
        any: [[{ fact: "sky", is: ["rain"] }]],
        except: [],
      };
      return ok({ ...said(null, rule), ...one });
    }
    if (body.text === "ikke i vinterferien") {
      const rule: BuiltRule = {
        id: "ai-winter",
        effect: "never",
        any: [[{ fact: "schoolHoliday", when: "on", days: 0, names: ["winter"] }]],
        except: [],
      };
      return ok({ ...said(null, rule), ...one });
    }
    if (body.text === "kun middag i weekenden") {
      const rule: BuiltRule = {
        id: "ai-dinner",
        effect: "never",
        any: [
          [
            { fact: "event", is: ["dinner"], words: [] },
            { fact: "weekday", days: [1, 2, 3, 4, 5] },
          ],
        ],
        except: [],
      };
      return ok({ ...said(null, rule), ...one });
    }
    if (body.text === "kun fredage med Freja") {
      const rule: BuiltRule = {
        id: "ai-freja",
        effect: "never",
        any: [[{ fact: "weekday", days: [5] }]],
        except: [[{ fact: "coming", people: ["p-freja"], all: false }]],
      };
      return ok({ ...said(null, rule), ...one });
    }
    if (body.text === "kun når jeg ikke har børnene" || body.text === "lige uger") {
      const days = body.text === "lige uger";
      const kids: RuleState = {
        id: "ai-kids",
        name: "Børnene er her",
        when: days ? [[{ fact: "parity", odd: false }]] : [],
      };
      const rule: BuiltRule = {
        id: "ai-child-free",
        effect: "never",
        any: [[{ fact: "state", state: kids.id }]],
        except: [],
      };
      return ok({
        ...said(days ? null : 'Hvilke dage gælder "Børnene er her"?'),
        built: this.inWords([rule], params, [kids]),
        states: this.statesInWords([kids], params, [rule]),
        ...one,
      });
    }
    const answer = this.rulesAi(body);
    if (answer.status !== 200) return answer;
    const current = body.current as { built?: BuiltRule[]; states?: RuleState[] } | undefined;
    const states = cleanStates(current?.states ?? []) ?? [];
    const rules = current?.built ?? [];
    return ok({
      ...(answer.json as object),
      built: this.inWords(rules, params, states),
      states: this.statesInWords(states, params, rules),
      alternatives: [],
      doubt: null,
    });
  }

  /**
   * Say why you can't (#66), always the same line and a rule to keep;
   * "bare ikke den fredag" holds for nothing more, so it has no rule, and
   * "bare noget vrøvl" can't be read.
   */
  private reasonAi(body: Record<string, unknown>): Answer {
    if (body.text === "bare noget vrøvl") {
      return fail(422, "Vi kunne ikke få noget ud af det. Prøv at sige det på en anden måde.");
    }
    if (body.text === "bare ikke den fredag") {
      const reason = { kind: "family", line: "Jeg er sammen med min familie den fredag" };
      return ok({ reason, rules: [], left: 8 });
    }
    return ok({
      reason: { kind: "work", line: "Jeg har eksamen de næste to uger" },
      rules: [
        {
          id: "ai-exam",
          kind: "quiet",
          strength: "never",
          from: "2026-10-07",
          to: "2026-10-21",
          evenings: false,
        },
      ],
      left: 9,
    });
  }

  /** Mia's own reason on an event, put in place of the one before, or taken away. */
  private reason(event: SuggestedEvent, reason: { kind: string; line: string | null } | null) {
    const others = (event.reasons ?? []).filter((r) => r.profileId !== ME.id);
    const reasons = reason ? [...others, { profileId: ME.id, ...reason }] : others;
    if (reasons.length > 0) event.reasons = reasons;
    else delete event.reasons;
    this.changed();
  }

  /**
   * Tell Casy (#116), always the same proposals: a first description is a
   * week away in October (whole days); more details add a course one evening.
   */
  private entriesAi(body: Record<string, unknown>): Answer {
    if (body.text === "bare noget vrøvl") {
      return fail(
        422,
        "Vi kunne ikke få en kalenderpost ud af det. Prøv at sige det på en anden måde.",
      );
    }
    const trip: CasyEntry = {
      kind: "away",
      label: "Rejse",
      start: "2026-10-11T22:00:00.000Z", // Monday 12 October 00:00, Danish time
      end: "2026-10-19T22:00:00.000Z", // Tuesday 20 October 00:00
      allDay: true,
    };
    const course: CasyEntry = {
      kind: "busy",
      label: "Kursus",
      start: "2026-10-22T16:00:00.000Z", // Thursday 22 October 18:00
      end: "2026-10-22T20:00:00.000Z", // 22:00
      allDay: false,
    };
    const current = Array.isArray(body.current) ? (body.current as CasyEntry[]) : null;
    // Doing what was said (#348), only for an app that asks for it.
    const said = body.detailed === true ? this.entriesSaid(body, course) : undefined;
    if (said) return ok({ message: null, remember: [], left: 29, ...said });
    const proposal: EntriesProposal = {
      entries: current ? [...current, course] : [trip],
      message: null,
      left: 29,
    };
    return ok(proposal);
  }

  /**
   * What the app's own tests say (#348): a calendar named, a name to remember and
   * its next time, something that repeats, and a calendar that isn't there.
   */
  private entriesSaid(body: Record<string, unknown>, course: CasyEntry) {
    const text = String(body.text);
    const habits = (body.habits ?? []) as { when: string; label: string }[];
    const weekly = { every: "week", interval: 1, monthBy: "weekday" };
    if (text.includes("kald det MÅNEN")) {
      return {
        entries: [{ ...course, label: "MÅNEN", purpose: "work", calendar: "test" }],
        remember: [{ when: "arbejde", label: "MÅNEN", calendar: "test" }],
      };
    }
    if (text.includes("arbejde igen")) {
      const i = habits.findIndex((h) => h.when === "arbejde");
      const label = habits[i]?.label ?? "Arbejde";
      return { entries: [{ ...course, label, ...(i >= 0 ? { habit: i + 1 } : {}) }] };
    }
    if (text.includes("fodbold hver torsdag")) {
      const football = {
        ...course,
        label: "Fodbold",
        repeat: weekly,
        place: "Hallen",
        reminder: 60,
      };
      return { entries: [{ ...football, calendar: "test" }] };
    }
    if (text.includes("kalenderen Ukendt")) {
      return { entries: [{ ...course, calendar: "Ukendt" }] };
    }
    return undefined;
  }

  /** Entries kept and deleted again, as calendar-entries does. */
  private calendarEntries(action: string, body: Record<string, unknown>): Answer | undefined {
    const w = this.world;
    if (action === "add") {
      const saved = (body.entries as CasyEntry[]).map((e, i) => ({
        ...e,
        id: `entry-${w.entries.length + i + 1}`,
      }));
      w.entries.push(...saved);
      this.changed();
      return ok({ entries: saved });
    }
    if (action === "delete") {
      const before = w.entries.length;
      w.entries = w.entries.filter((e) => e.id !== body.id);
      this.changed();
      return ok({ deleted: w.entries.length < before });
    }
    return undefined;
  }

  /**
   * Profile pictures (#187), as the pictures function keeps them: the JPEG
   * the page made, shown back as a data link (the real one is a signed link
   * to storage), on Mia in every group as well.
   */
  private pictures(action: string, body: Record<string, unknown>): Answer | undefined {
    const w = this.world;
    const mine = (avatarUrl: string | null) => {
      w.avatarUrl = avatarUrl;
      for (const g of w.groups) {
        for (const m of g.members) if (m.isYou) m.avatarUrl = avatarUrl;
      }
      this.changed();
      return ok({ avatarUrl });
    };
    if (action === "set-avatar") {
      const image = String(body.image ?? "");
      // A JPEG starts FF D8 FF, which is "/9j/" in base64.
      if (!image.startsWith("/9j/"))
        return fail(400, "Det billede kan ikke bruges. Prøv et andet.");
      return mine(`data:image/jpeg;base64,${image}`);
    }
    if (action === "remove-avatar") return mine(null);
    // A group's picture (#188), for any member.
    if (action === "set-group-picture" || action === "remove-group-picture") {
      const group = w.groups.find((g) => g.id === body.groupId);
      if (!group) return fail(403, "You are not in that group.");
      const image = String(body.image ?? "");
      if (action === "set-group-picture" && !image.startsWith("/9j/")) {
        return fail(400, "Det billede kan ikke bruges. Prøv et andet.");
      }
      group.pictureUrl = action === "set-group-picture" ? `data:image/jpeg;base64,${image}` : null;
      this.changed();
      return ok({ pictureUrl: group.pictureUrl });
    }
    return undefined;
  }

  /** Genveje (#175), kept and changed as plan-presets does. */
  private planPresets(action: string, body: Record<string, unknown>): Answer | undefined {
    const w = this.world;
    if (action === "list") return ok({ presets: w.presets });
    if (action === "save") {
      const fields = {
        name: String(body.name).trim(),
        plan: body.plan,
        updatedAt: NOW,
      };
      // Its picture (#186) goes with it: a JPEG, null to take it off, left out to keep it.
      const picture = body.picture as string | null | undefined;
      if (typeof picture === "string" && !picture.startsWith("/9j/")) {
        return fail(400, "Det billede kan ikke bruges. Prøv et andet.");
      }
      const pictureUrl = typeof picture === "string" ? `data:image/jpeg;base64,${picture}` : null;
      let savedId = body.id as string | null;
      if (savedId) {
        const preset = w.presets.find((p) => p.id === savedId);
        if (!preset) return fail(404, "Genvejen findes ikke længere.");
        Object.assign(preset, fields, picture !== undefined && { pictureUrl });
      } else {
        if (w.presets.length >= 12)
          return fail(400, "Du kan højst have 12 genveje. Slet en først.");
        savedId = `00000000-0000-4000-8000-${String(w.presets.length + 1).padStart(12, "0")}`;
        w.presets.push({ id: savedId, ...fields, pictureUrl });
      }
      return ok({ presets: w.presets, savedId });
    }
    if (action === "delete") {
      w.presets = w.presets.filter((p) => p.id !== body.id);
      return ok({ presets: w.presets });
    }
    return undefined;
  }

  /**
   * Planning with AI (#100), always the same plans: a first description is a
   * Friday dinner in November without Jonas (and a Peter nobody in the group
   * is), with a question about the time; more details move it to December.
   */
  private planAi(body: Record<string, unknown>): Answer {
    // Text that isn't about an event, as the real function answers it.
    if (body.text === "bare noget vrøvl") {
      return fail(422, "Vi kunne ikke få en aftale ud af det. Prøv at sige det på en anden måde.");
    }
    const nothing: AiPlan = {
      kind: null,
      startHour: null,
      anyTime: null,
      startWindow: null,
      durationMinutes: null,
      weekdays: null,
      days: null,
      startWeekday: null,
      months: null,
      title: null,
      place: null,
      note: null,
      people: { without: [], optional: [], required: [] },
      atLeast: null,
      assumed: [],
      questions: [],
    };
    const evening = (startHour: number) => ({ ...nothing, startHour, anyTime: false });
    // Three questions at once: more than any box has room for, so the panel
    // must reach over the chart whatever the fonts measure (#124).
    if (body.text === "mange spørgsmål") {
      const meeting = (startHour: number) => ({
        ...nothing,
        kind: "meeting" as const,
        startHour,
        anyTime: false,
        durationMinutes: 120,
      });
      const ask = (question: string) => ({
        question,
        options: [
          { label: "Om eftermiddagen", patch: meeting(15) },
          { label: "Om aftenen", patch: meeting(19) },
          { label: "Sent om aftenen", patch: meeting(21) },
        ],
      });
      const answer: PlanAnswer = {
        plan: {
          ...meeting(15),
          title: "Noget",
          assumed: ["startHour"],
          questions: [ask("Hvornår?"), ask("Hvornår helst?"), ask("Hvornår ellers?")],
        },
        left: 21,
      };
      return ok(answer);
    }
    // No time said, so a window of starts, guessed (#133).
    if (body.text === "middag så tidligt som muligt") {
      const answer: PlanAnswer = {
        plan: {
          ...nothing,
          kind: "meeting",
          startHour: 18,
          anyTime: false,
          startWindow: { from: 18 * 60, to: 21 * 60 },
          durationMinutes: 180,
          title: "Middag",
          assumed: ["startHour", "startWindow", "durationMinutes"],
        },
        left: 41,
      };
      return ok(answer);
    }
    // Weekday mornings in October, when everyone works: no date at all, but
    // an evening or a weekend would do (#135).
    if (body.text === "møde om formiddagen på hverdage i oktober") {
      const answer: PlanAnswer = {
        plan: {
          ...nothing,
          kind: "meeting",
          startHour: 10,
          anyTime: false,
          durationMinutes: 120,
          weekdays: [1, 2, 3, 4, 5],
          months: { from: "2026-10", to: "2026-10" },
          title: "Møde",
        },
        left: 41,
      };
      return ok(answer);
    }
    // A date that bounds it: from today until 5 November, exact days (#134).
    if (body.text === "tivoli før halloween slutter den 5. november") {
      const answer: PlanAnswer = {
        plan: {
          ...nothing,
          kind: "meeting",
          startHour: 18,
          anyTime: false,
          startWindow: { from: 18 * 60, to: 21 * 60 },
          durationMinutes: 180,
          months: { from: "2026-10-07", to: "2026-11-05", days: true },
          title: "Tivoli",
          assumed: ["startHour", "startWindow", "durationMinutes"],
        },
        left: 41,
      };
      return ok(answer);
    }
    // A question whose options are long enough to wrap: what the box must
    // still fit beside the answer (#124).
    if (body.text === "te hos mormor og morfar") {
      const meeting = (startHour: number, durationMinutes: number) => ({
        ...nothing,
        kind: "meeting" as const,
        startHour,
        anyTime: false,
        durationMinutes,
      });
      const answer: PlanAnswer = {
        plan: {
          ...meeting(15, 90),
          title: "Te hos mormor og morfar",
          assumed: ["startHour", "durationMinutes"],
          questions: [
            {
              question: "Hvad for en plan er det?",
              options: [
                { label: "Te og kage en eftermiddag", patch: meeting(15, 90) },
                { label: "En hyggeaften", patch: meeting(18, 180) },
                {
                  label: "En hel weekend der",
                  patch: { ...nothing, kind: "trip", days: 2, startWeekday: 6 },
                },
              ],
            },
          ],
        },
        left: 21,
      };
      return ok(answer);
    }
    const plan: AiPlan =
      body.current === null
        ? {
            ...nothing,
            kind: "meeting",
            startHour: 18,
            anyTime: false,
            durationMinutes: 180,
            weekdays: [5],
            months: { from: "2026-11", to: "2026-11" },
            title: "Middag",
            people: { without: ["Jonas", "Peter"], optional: [], required: [] },
            assumed: ["startHour"],
            questions: [
              {
                question: "Hvornår på aftenen?",
                options: [
                  { label: "Kl. 18", patch: evening(18) },
                  { label: "Kl. 19", patch: evening(19) },
                ],
              },
            ],
          }
        : { ...nothing, months: { from: "2026-12", to: "2026-12" } };
    const answer: PlanAnswer = { plan, left: 41 };
    return ok(answer);
  }

  /**
   * Somebody asked to be friends, and to come along in a group (#334): asking back is a yes,
   * and a friend is in the group at once. False for someone who can't be asked.
   */
  private bringIn(profileId: string, group?: World["groups"][number]): boolean {
    const w = this.world;
    let friend = w.friends.find((f) => f.profileId === profileId);
    if (!friend) {
      const known = [...w.people, ...w.groups.flatMap((g) => g.members)].find(
        (p) => p.profileId === profileId && p.profileId !== ME.id,
      );
      if (!known) return false;
      friend = { profileId, name: known.name, avatarUrl: known.avatarUrl ?? null };
      w.friends.push(friend);
    }
    if (friend.share !== "on") friend.share = friend.share === "asks" ? "on" : "asked";
    if (friend.share === "on" && group && !group.members.some((m) => m.profileId === profileId))
      group.members.push({ profileId, name: friend.name, isYou: false, joinedAt: NOW });
    return true;
  }

  private groups(action: string, body: Record<string, unknown>): Answer | undefined {
    const w = this.world;
    const group = w.groups.find((g) => g.id === body.groupId);
    const whoami = () => ({
      name: w.name,
      unnamed: w.unnamed,
      findable: w.findable,
      searchable: w.searchable,
      needsName: w.unnamed,
      beforeFriends: w.beforeFriends,
      aiAllowed: true,
      aiTester: w.aiTester || w.admin !== false,
      aiConsent: w.aiConsent,
      aiConsentCurrent: w.aiConsent && !w.aiConsentOld,
      avatarUrl: w.avatarUrl,
    });
    switch (action) {
      // Plans with friends (#285) only to an app that asks, as the groups function.
      case "list":
        return ok({
          groups: body.withHidden === true ? w.groups : w.groups.filter((g) => !g.hidden),
        });
      // Planlæg with friends picked one by one (#285): their hidden group, made once.
      case "plan-with": {
        const ids = (body.profileIds as string[]) ?? [];
        const picked = w.friends.filter((f) => f.share === "on" && ids.includes(f.profileId));
        if (picked.length === 0 || picked.length !== ids.length) {
          return fail(400, "You can only plan with your friends.");
        }
        const everyone = [ME.id, ...ids].sort().join(",");
        const found = w.groups.find(
          (g) =>
            g.hidden &&
            g.members
              .map((m) => m.profileId)
              .sort()
              .join(",") === everyone,
        );
        if (found) return ok({ groups: w.groups, groupId: found.id });
        const id = `g-with-${w.groups.length}`;
        w.groups.push({
          id,
          name: [ME.name, ...picked.map((f) => f.name)].join(", "),
          description: null,
          createdAt: NOW,
          createdBy: ME.id,
          hidden: true,
          members: [
            { profileId: ME.id, name: ME.name, isYou: true, joinedAt: NOW },
            ...picked.map((f) => ({
              profileId: f.profileId,
              name: f.name,
              isYou: false,
              joinedAt: NOW,
            })),
          ],
          invited: [],
        });
        this.changed();
        return ok({ groups: w.groups, groupId: id });
      }
      case "preview":
        if (body.token === "expired-token") {
          return fail(410, "That invite link has expired. Ask for a new one.");
        }
        return ok({
          group: {
            id: "g-invited",
            name: "Sommerhuset",
            description: "Vi finder en weekend",
            memberCount: 4,
            invitedBy: body.token === "orphan-token" ? null : "Sara",
            pictureUrl: body.token === "picture-token" ? PICTURE : null,
          },
        });
      case "join":
        return ok({ groups: w.groups, joinedId: "g-invited" });
      case "busy":
        return ok(this.busyWithRules(body));
      case "refresh":
        // What was on its way is in everyone's times from the next read on (#309).
        if (w.comesIn) {
          w.moreBusy = [...(w.moreBusy ?? []), ...w.comesIn];
          w.comesIn = undefined;
          return ok({ complete: true, synced: true });
        }
        return ok({ complete: true, synced: false });
      case "invitations":
        return ok({ invitations: w.invitations });
      case "pulse":
        return ok({ pulse: `v${w.version}` });
      case "whoami":
        return ok(whoami());
      // Everything a page asks for as it opens, in one answer (#158).
      case "start":
        return ok({
          whoami: whoami(),
          groups: w.groups.filter((g) => !g.hidden),
          invitations: w.invitations,
          connections: w.connections,
          pulse: `v${w.version}`,
        });
      case "set-name":
        w.name = String(body.name);
        w.unnamed = false;
        return ok({ name: w.name });
      case "rename":
        if (!group) return fail(404, "Group not found");
        group.name = String(body.name);
        this.changed();
        return ok({ groups: w.groups });
      // Blind date on or off for a group (#311): the caller's own choice.
      case "set-prime-dates":
        if (!group) return fail(404, "Group not found");
        group.primeDates = body.on === true;
        return ok({ groups: w.groups });
      case "describe":
        if (!group) return fail(404, "Group not found");
        group.description =
          String(body.description ?? "")
            .trim()
            .slice(0, 200) || null;
        this.changed();
        return ok({ groups: w.groups });
      // A group's home time zone (#94).
      case "set-time-zone":
        if (!group) return fail(404, "Group not found");
        Object.assign(group, { timeZone: String(body.timeZone) });
        this.changed();
        return ok({ groups: w.groups });
      case "create": {
        const id = `g-new-${w.groups.length}`;
        w.groups.push({
          id,
          name: String(body.name),
          description:
            String(body.description ?? "")
              .trim()
              .slice(0, 200) || null,
          createdAt: NOW,
          createdBy: ME.id,
          blindDates: true,
          members: [{ profileId: ME.id, name: ME.name, isYou: true, joinedAt: NOW }],
          invited: [],
        });
        this.changed();
        return ok({ groups: w.groups, createdId: id });
      }
      case "invite":
        return ok({
          url: "https://casy.app/join/test-invite-token",
          expiresAt: "2026-10-14T08:00:00.000Z",
        });
      case "friend-link":
        return ok({
          url: "https://casy.app/friend/test-friend-token",
          expiresAt: "2026-10-14T08:00:00.000Z",
        });
      case "preview-friend":
        if (body.token === "expired-token") {
          return fail(410, "That friend link has expired. Ask for a new one.");
        }
        // A link from before a yes could share calendars too (#306) makes friends only.
        return ok({
          friend: { name: "Sara", avatarUrl: null },
          shares: body.token !== "older-token",
        });
      case "add-friend": {
        if (body.token === "own-token") return fail(400, "This is your own friend link.");
        // The first to use a link shares at once; anyone after them asks.
        const share =
          body.share !== true
            ? {}
            : {
                share: ["used-token", "older-token"].includes(String(body.token))
                  ? ("asked" as const)
                  : ("on" as const),
              };
        w.friends = [...w.friends, { profileId: "p-sara-new", name: "Sara Ny", ...share }];
        return ok({ friends: w.friends });
      }
      // A friend is in at once, anyone else is asked to be one and come along (#334).
      case "invite-members":
        for (const id of (body.profileIds ?? []) as string[]) this.bringIn(id, group);
        this.changed();
        return ok({ groups: w.groups });
      case "accept-invitation":
        w.invitations = w.invitations.filter((i) => i.groupId !== body.groupId);
        this.changed();
        return ok({ groups: w.groups, invitations: w.invitations });
      case "decline-invitation":
        w.invitations = w.invitations.filter((i) => i.groupId !== body.groupId);
        this.changed();
        return ok({ invitations: w.invitations });
      case "report": {
        if (!["spam", "offensive", "harassment", "other"].includes(String(body.reason)))
          return fail(400, "Vælg en grund.");
        const asking = w.friends.find((f) => f.profileId === body.memberId && f.share === "asks");
        const group = w.groups.find((g) => g.id === body.groupId);
        // Somebody who asks to be friends (#334) needs no group between you.
        if (!group && !(asking && !body.groupId)) return fail(403, "Du er ikke med i den gruppe.");
        const member = (group?.members ?? [asking!]).find((m) => m.profileId === body.memberId);
        const event = w.events.find((e) => e.id === body.eventId);
        w.reports.push({
          id: `r-${w.reports.length + 1}`,
          kind: body.kind as "group" | "event" | "member",
          reason: String(body.reason),
          note: typeof body.note === "string" && body.note.trim() ? body.note.trim() : null,
          content: {
            groupName: group?.name,
            ...(member ? { memberName: member.name } : {}),
            ...(event ? { title: event.title ?? undefined } : {}),
          },
          groupId: group?.id ?? null,
          createdAt: NOW,
        });
        return ok({ reported: true });
      }
      case "block": {
        let id: string;
        let name: string | null;
        if (typeof body.invitationGroupId === "string") {
          const invitation = w.invitations.find((i) => i.groupId === body.invitationGroupId);
          if (!invitation) return fail(404, "Invitationen er ikke længere åben.");
          w.invitations = w.invitations.filter((i) => i !== invitation);
          id = `p-${(invitation.invitedBy ?? "gone").toLowerCase()}`;
          name = invitation.invitedBy;
        } else {
          id = String(body.profileId);
          name =
            [...w.groups.flatMap((g) => g.members), ...w.friends, ...w.people].find(
              (m) => m.profileId === id,
            )?.name ?? null;
        }
        // It ends a friendship, and any question about one.
        w.friends = w.friends.filter((f) => f.profileId !== id);
        if (!w.blocked.some((b) => b.profileId === id))
          w.blocked.unshift({ profileId: id, name, blockedAt: NOW });
        this.changed();
        return ok({ blocked: w.blocked, invitations: w.invitations });
      }
      case "unblock":
        w.blocked = w.blocked.filter((b) => b.profileId !== body.profileId);
        return ok({ blocked: w.blocked });
      case "blocked":
        return ok({ blocked: w.blocked });
      case "friends":
        return ok({ friends: w.friends });
      // Anyone by name (#334). The real rules are the database's (find_people); here a name
      // begins with what is written, from three letters on.
      case "find-people": {
        const query = String(body.query ?? "")
          .trim()
          .toLowerCase();
        const people = w.people
          .filter((p) => query.length >= 3 && p.name.toLowerCase().startsWith(query))
          .filter((p) => !w.blocked.some((b) => b.profileId === p.profileId))
          .map((p) => ({ ...p, share: w.friends.find((f) => f.profileId === p.profileId)?.share }));
        return ok({ people });
      }
      case "be-found":
        w.findable = true;
        w.beforeFriends = false;
        return ok(whoami());
      case "set-searchable":
        w.searchable = body.on === true;
        return ok(whoami());
      // Sharing calendars with a friend (#306): asking back is a yes, a no only ends it.
      case "share-ask":
      case "share-answer":
      case "share-stop": {
        if (action === "share-ask") {
          if (!this.bringIn(String(body.profileId), group))
            return fail(400, "That person can't be asked.");
          this.changed();
          return ok({ friends: w.friends });
        }
        const friend = w.friends.find((f) => f.profileId === body.profileId);
        if (!friend) return fail(400, "You can only share calendars with your friends.");
        if (action === "share-answer") {
          if (friend.share !== "asks") return fail(404, "That question is no longer open.");
          friend.share = body.yes === true ? "on" : undefined;
          const offered = friend.group;
          friend.group = undefined;
          // Full, as the database says it: friends all the same.
          if (body.yes === true && offered && offered.memberCount >= 20) {
            this.changed();
            return ok({ friends: w.friends, missed: "full" });
          }
          if (body.yes === true && offered && offered.id === body.groupId) {
            w.groups.push({
              id: offered.id,
              name: offered.name,
              description: null,
              createdAt: NOW,
              createdBy: friend.profileId,
              members: [
                { profileId: friend.profileId, name: friend.name, isYou: false, joinedAt: NOW },
                { profileId: ME.id, name: ME.name, isYou: true, joinedAt: NOW },
              ],
              invited: [],
            });
            this.changed();
            return ok({ friends: w.friends, joinedId: offered.id });
          }
        } else if (friend.share === "on") {
          friend.share = undefined;
        }
        this.changed();
        return ok({ friends: w.friends });
      }
      case "share-withdraw": {
        const asked = w.friends.find((f) => f.profileId === body.profileId && f.share === "asked");
        if (!asked) return fail(404, "That question is no longer open.");
        w.friends = w.friends.filter((f) => f !== asked);
        this.changed();
        return ok({ friends: w.friends });
      }
      case "remove-friend":
        w.friends = w.friends.filter((f) => f.profileId !== body.profileId);
        return ok({ friends: w.friends });
      case "leave":
        w.groups = w.groups.filter((g) => g.id !== body.groupId);
        this.changed();
        return ok({ groups: w.groups, outcome: "left" });
      case "delete":
        w.groups = w.groups.filter((g) => g.id !== body.groupId);
        this.changed();
        return ok({ groups: w.groups, outcome: "deleted" });
      default:
        return undefined;
    }
  }

  /** Blind date (#311): your own list after every action, whatever you answered. */
  private blindDates(action: string, body: Record<string, unknown>): Answer | undefined {
    const w = this.world;
    const list = () => ok({ blindDates: w.blindDates });
    if (action === "list") return list();
    if (action !== "answer" && action !== "join") return undefined;
    if (typeof body.yes !== "boolean") return fail(400, "yes must be true or false");
    const state = action === "answer" ? "asking" : "on";
    const found = w.blindDates.find((b) => b.id === body.id && b.state === state);
    if (!found) return fail(409, "Det er for sent at svare på den her.");
    if (action === "answer") {
      found.answered = true;
    } else {
      w.blindDates = w.blindDates.filter((b) => b !== found);
      if (body.yes) w.events.push(blindEvent([ME, PEOPLE.jonas, PEOPLE.sara]));
      this.changed();
    }
    return list();
  }

  private events(action: string, body: Record<string, unknown>): Answer | undefined {
    const w = this.world;
    const list = () => ({ events: w.events });
    if (action === "list") return ok(list());
    if (action === "suggest") return this.suggest(body);
    if (action === "rank-dates") {
      // As the real one: a score per date, 100 for any nobody's shared anything about.
      const dates = body.dates as { start: string }[];
      return ok({
        scores: dates.map((d) => w.dateScores[d.start] ?? 100),
        counted: Object.keys(w.dateScores).length > 0 ? 2 : 0,
      });
    }
    // A question in a rule of your own, answered for one date (#296); null takes it back.
    if (action === "rule-answer") {
      const ask = w.events
        .flatMap((e) => e.ruleAsks ?? [])
        .find((a) => a.dateId === body.dateId && a.question === body.question);
      if (!ask) return fail(400, "Det spørgsmål bliver ikke stillet længere.");
      if (typeof body.yes === "boolean") ask.answer = body.yes;
      else delete ask.answer;
      this.changed();
      return ok(list());
    }
    // The events Mia is asked to (#342), and her answer: a yes makes it hers.
    if (action === "asks") return ok({ asks: w.asks });
    if (action === "ask-answer") {
      const ask = w.asks.find((a) => a.id === body.proposalId);
      if (!ask) return fail(409, "Aftalen bliver ikke til noget længere.");
      w.asks = w.asks.filter((a) => a !== ask);
      if (body.yes) w.events.push(askedEvent(ask));
      this.changed();
      return ok({ asks: w.asks });
    }
    const event = w.events.find((e) => e.id === body.proposalId);
    if (!event) return fail(404, "Event not found");
    const me = event.invitees.find((i) => i.isYou);

    switch (action) {
      case "answer": {
        const date = event.candidates.find((c) => c.id === body.dateId);
        if (!date || !me) return fail(400, "Unknown date");
        date.answers[ME.id] = body.response as EventResponse;
        // As the real one: a date answered has no yes ready any more.
        if (event.ruleYes) event.ruleYes = event.ruleYes.filter((id) => id !== date.id);
        this.changed();
        return ok({ ...list(), outcome: this.decideVote(event) });
      }
      case "reason":
        if (!event.candidates.some((c) => c.answers[ME.id] === "declined"))
          return fail(409, "You can only say why once you've said no to a date.");
        this.reason(event, {
          kind: String(body.kind),
          line: typeof body.line === "string" ? body.line : null,
        });
        return ok(list());
      case "reason-remove":
        this.reason(event, null);
        return ok(list());
      case "leave":
        w.events = w.events.filter((e) => e !== event);
        this.changed();
        return ok(list());
      case "edit": {
        // Nobody suggested a blind date (#311): anyone on it writes what they will do.
        if (event.blind) {
          const title = typeof body.title === "string" ? body.title.trim() : "";
          event.title = title || event.group.name;
          event.blind = { ...event.blind, named: title !== "" };
        } else if (!runsEvent(event))
          return fail(403, "Only the person who suggested this event can change it.");
        const detail = (v: unknown) => (typeof v === "string" && v.trim() ? v.trim() : null);
        event.place = detail(body.place);
        event.note = detail(body.note);
        this.changed();
        return ok(list());
      }
      case "search-again": {
        // As the real one (#240, #339): an open vote or one out of dates, new dates (answers kept on any
        // offered again unchanged), the members added invited.
        if (event.status !== "pending" && event.status !== "no_date")
          return fail(409, "Only an open vote can be searched again.");
        event.status = "pending";
        if (event.answerBy && Date.parse(event.answerBy) <= Date.parse(NOW)) event.answerBy = null;
        const group = w.groups.find((g) => g.id === event.group.id);
        const add = (body.add as string[]) ?? [];
        for (const id of add) {
          const member = group?.members.find((m) => m.profileId === id);
          if (!member) return fail(400, "Everyone added must be in the group.");
          if (!event.invitees.some((i) => i.profileId === id))
            event.invitees.push({
              profileId: id,
              name: member.name,
              isYou: member.isYou,
              response: null,
            });
        }
        const dates = body.dates as { start: string; end: string }[];
        event.candidates = dates.map((d, i) => {
          const same = event.candidates.find((c) => c.start === d.start && c.end === d.end);
          return same ?? { id: `d-again-${i}`, start: d.start, end: d.end, answers: {} };
        });
        event.settings = body.settings as SuggestedEvent["settings"];
        this.changed();
        return ok(list());
      }
      case "ask-in": {
        const group = w.groups.find((g) => g.id === event.group.id);
        const members = (body.members as string[]) ?? [];
        if (members.some((id) => !group?.members.some((m) => m.profileId === id)))
          return fail(400, "Everyone added must be in the group.");
        const known = [...(event.asked ?? []), ...event.invitees].map((p) => p.profileId);
        const fresh = members.filter((id) => !known.includes(id));
        event.asked = [
          ...(event.asked ?? []),
          ...fresh.map((profileId) => ({ profileId, no: false })),
        ];
        this.changed();
        return ok(list());
      }
      case "clash-keep":
        delete event.clash;
        this.changed();
        return ok(list());
      case "cancel":
        if (!runsEvent(event))
          return fail(403, "Only the person who suggested this event can cancel it.");
        event.status = "cancelled";
        this.changed();
        return ok(list());
      case "deadline":
      case "settle": {
        // As the real ones (#179): the suggester's open vote only, or anyone's once they are gone.
        if (!runsEvent(event))
          return fail(403, "Only the person who suggested this event can change its deadline.");
        if (event.status !== "pending")
          return fail(409, "That event is no longer waiting for answers.");
        event.answerBy = action === "settle" ? NOW : answerBy(body.answerDays);
        if (action === "settle") this.decideVote(event, true);
        this.changed();
        return ok(list());
      }
      case "remind": {
        // As remind_vote: the suggester's open vote, once a day; those still to
        // answer get a notification, bar those with no phone, who are named (#339).
        if (!runsEvent(event))
          return fail(403, "Only the person who suggested this event can send a reminder.");
        if (event.status !== "pending")
          return fail(409, "That event is no longer waiting for answers.");
        const last = event.remindedAt ? Date.parse(event.remindedAt) : null;
        if (last !== null && Date.parse(NOW) - last < 24 * 3_600_000)
          return fail(429, "You have already sent a reminder today.");
        const owing = event.invitees
          .filter(
            (i) => !i.isYou && event.candidates.some((c) => c.answers[i.profileId] === undefined),
          )
          .map((i) => i.profileId);
        const unreached = owing.filter((id) => w.noPhone.includes(id));
        const reminded = owing.length - unreached.length;
        if (reminded > 0) event.remindedAt = NOW;
        this.changed();
        return ok({ reminded, unreached, ...list() });
      }
      case "choose": {
        const date = event.candidates.find((c) => c.id === body.dateId);
        if (!date) return fail(400, "Unknown date");
        this.schedule(event, date.id);
        this.changed();
        return ok(list());
      }
      case "add-to-calendar":
        // Into the calendar picked for this event alone (#338), else the primary one.
        if (!body.calendarId && !w.primary) return fail(409, "Choose a primary calendar first.");
        event.myCalendar = {
          state: "added",
          calendarId: (body.calendarId as string) ?? w.primary!.calendarId,
        };
        this.changed();
        return ok(list());
      case "ics":
        return ok({
          filename: "casy.ics",
          ics: "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nEND:VCALENDAR\r\n",
        });
      default:
        return undefined;
    }
  }

  /** A new vote, as the scheduler's "Suggest dates" sends it. */
  private suggest(body: Record<string, unknown>): Answer {
    const w = this.world;
    const group = w.groups.find((g) => g.id === body.groupId);
    if (!group) return fail(404, "Group not found");
    const dates = body.dates as { start: string; end: string; answer?: "accepted" | "maybe" }[];
    const id = `ev-new-${w.events.length}`;
    w.events.push({
      id,
      group: { id: group.id, name: group.name },
      title: String(body.title),
      place: typeof body.place === "string" && body.place.trim() ? body.place.trim() : null,
      note: typeof body.note === "string" && body.note.trim() ? body.note.trim() : null,
      impact: (body.impact as SuggestedEvent["impact"]) ?? null,
      settings: body.settings as SuggestedEvent["settings"],
      status: "pending",
      mode: "vote",
      answerBy: answerBy(body.answerDays),
      createdBy: { id: ME.id, name: w.name, isYou: true },
      createdAt: NOW,
      updatedAt: NOW,
      currentDate: null,
      invitees: group.members.map((m) => ({ ...m, response: null })),
      declinedDates: [],
      // The suggester's own answers, given before sending on a phone (#101).
      candidates: dates.map(({ answer, ...d }, i) => ({
        id: `${id}-d${i}`,
        ...d,
        // Scored only when someone has shared something (#119).
        matchScore: w.dateScores[d.start] ?? null,
        answers: answer ? { [ME.id]: answer } : {},
      })),
      myCalendar: null,
    });
    if (dates.some((d) => d.answer)) this.decideVote(w.events[w.events.length - 1]);
    this.changed();
    return ok({ events: w.events, createdId: id });
  }

  /**
   * The database's decide_vote, simplified: once everyone has answered every
   * date, the date nobody declined with the fewest "rather not" wins (the
   * earliest on a tie); if every date has a no, the suggester chooses.
   */
  private decideVote(event: SuggestedEvent, force = false): "answered" | "scheduled" | "undecided" {
    const everyone = event.invitees.map((i) => i.profileId);
    const upcoming = event.candidates.filter((c) => c.start > NOW);
    const done =
      force || upcoming.every((c) => everyone.every((id) => c.answers[id] !== undefined));
    if (!done) return "answered";
    const maybes = (c: (typeof upcoming)[number]) =>
      Object.values(c.answers).filter((a) => a === "maybe").length;
    const best = upcoming
      .filter((c) => !Object.values(c.answers).includes("declined"))
      .sort((a, b) => maybes(a) - maybes(b) || a.start.localeCompare(b.start))[0];
    if (!best) return "undecided";
    this.schedule(event, best.id);
    return "scheduled";
  }

  private schedule(event: SuggestedEvent, dateId: string) {
    const date = event.candidates.find((c) => c.id === dateId);
    if (!date) return;
    event.status = "scheduled";
    event.currentDate = { id: date.id, start: date.start, end: date.end };
    for (const i of event.invitees) i.response = date.answers[i.profileId] ?? null;
  }
}
