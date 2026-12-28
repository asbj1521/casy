/**
 * Everything Casy holds about one person, for the profile's "Your data"
 * screen and its download (the account function's `data` and `export`).
 * It follows the privacy policy's "What Casy stores" list, one part each,
 * so the screen can be checked against the promise.
 *
 * Only ever the caller's own rows. Credentials are never read: which kind is
 * stored comes from the provider and whether a calendar_secrets row exists,
 * selecting nothing but its key.
 */
import { CONSENT_STILL_GOOD } from "./aiAccess.ts";
import type { Caller } from "./auth.ts";
import { saysYes } from "./blindDates.ts";
import { storedSpans } from "./clashes.ts";
import { readPages } from "./pages.ts";
import { type Share, shareFor, type ShareRow, shareRowsOf, sharesOf } from "./calendarShares.ts";
import { danishDay } from "./planAi.ts";
import { readPushSettings } from "./push.ts";
import { listBlocked } from "./safety.ts";
import { encryptionKeyFromEnv } from "./secretBox.ts";
import { ENTRY_COLUMNS, type EntryRow, type StoredEntry, storedFrom } from "./entries.ts";
import { type BuiltRule, storedBuilt } from "./builtRules.ts";
import { storedTimes } from "./namedTime.ts";
import { townOf } from "./towns.ts";
import { type TravelBy, travelByOf } from "./travel.ts";
import { winterWeekOf } from "./schoolHolidays.ts";
import { type RuleState, storedStates } from "./ruleStates.ts";
import { type PersonalRule, storedRules } from "./personalRules.ts";
import { type AvailableWindow, storedWindows } from "./availableWindows.ts";
import { PRESET_COLUMNS, type PresetRow, presetFrom, type StoredPreset } from "./presets.ts";
import type { Db } from "./supabaseAdmin.ts";

export type Provider = "google" | "outlook" | "apple" | "ics" | "device";

/** What is kept so an account stays in sync, by kind; never the value. */
export type CredentialKind = "oauth" | "password" | "link";

export interface MyData {
  account: {
    email: string | null;
    /** The name group members see; null until the groups function saved one. */
    name: string | null;
    nameIsCustom: boolean;
    /** When you were told that anyone can find you by your name (#334), and could be; null until then. */
    findableSince: string | null;
    /** Your switch for it in Settings: off, only people you know find you. */
    searchable: boolean;
    /** Whether a profile picture is kept (#187). */
    picture: boolean;
    /** How you sign in: "email", "google", "apple". */
    signIn: string[];
    /** Notifications (#139): the phones they go to, and the kinds switched off. */
    push: { devices: number; off: string[] };
    /** A Sign in with Apple token is kept, only to revoke it when the account is deleted (#138). */
    appleToken: boolean;
    /** The language Casy's emails to you are written in, if one is saved ("da", "en"). */
    language: string | null;
    createdAt: string | null;
  };
  calendars: {
    provider: Provider;
    /** The account's own label: an email, or a link's name. */
    label: string | null;
    status: string;
    connectedAt: string;
    lastSyncedAt: string | null;
    credential: CredentialKind | null;
    /** A phone whose key from Apple is kept, to wake the app for its calendars (#309). */
    phoneKey?: true;
    calendars: {
      /** The provider's own name for it. */
      name: string | null;
      /** The name you gave it, if you did. */
      customName: string | null;
      purpose: string | null;
      categoryName: string | null;
      /** The category is Casy's AI's guess (#118), not one you picked. */
      purposeGuessed: boolean;
      priority: string;
      included: boolean;
      busyCount: number;
    }[];
  }[];
  primary: { calendar: string | null; autoAdd: boolean; lang: string } | null;
  busy: {
    count: number;
    first: string | null;
    last: string | null;
    /** The next few, exactly as stored: a start and an end, nothing else. */
    next: { start: string; end: string }[];
  };
  groups: {
    name: string;
    /** What the group is for (#152), if anyone said. */
    description: string | null;
    members: number;
    createdByYou: boolean;
    joinedAt: string;
    /** Whether your home page stars the days it is all free (#171); off only when you said so. */
    primeDates: boolean;
  }[];
  inviteLinks: { made: number; active: number };
  /** Links to become your friend (#226). */
  friendLinks: { made: number; active: number };
  invitations: { pending: number; declined: number; sent: number };
  emailLookups: number;
  events: {
    invitedTo: number;
    suggested: number;
    answers: number;
    declined: number;
    /** Weeks of weekly events (#94) you were found unable to make; gone once the week is. */
    weeksCant?: number;
  };
  calendarEntries: { added: number; deletedByYou: number };
  /** Time you told Casy that is in no calendar (#116): how many entries are kept. */
  toldCasy: { count: number };
  /** Group pictures you chose (#188), still on their groups. */
  groupPictures: { count: number };
  /** Genveje (#175): how many plans you saved to run again, and how many have a picture (#186). */
  shortcuts: { count: number; pictures: number };
  /** Your personal rules for your time (#66): how many you have. */
  personalRules: { count: number };
  /** Times you said you can do despite your calendar (#66): how many. Missing from an older function. */
  availableWindows: { count: number };
  /** Periods of your life your rules can ask about (#293): how many; they are in the download. */
  ruleStates: { count: number };
  /** Times your phone found in your calendar for your rules (#301): how many; they are in the download. */
  ruleTimes: { count: number };
  /** The town you picked for the weather in your rules (#297), by name; null for none. */
  weatherTown: string | null;
  /** The week you picked for the winter holiday in your rules (#298); null for none. */
  winterWeek: number | null;
  /** How you get around, for rules about how long it takes to get there (#305): car, transit or bike; null for none. */
  travelBy: TravelBy | null;
  /** What you answered to your rules' own questions (#296): how many answers. Missing from an older function. */
  ruleAnswers: { count: number };
  /** Groups a rule of yours has told you it has been a while since (#299): how many. Missing from an older function. */
  ruleNudges: { count: number };
  /** Blind dates (#311) you are asked about right now: how many. What you answered is only in the download. */
  blindDates: { count: number };
  /** Events whose date is set that somebody asked you to (#342), and that you haven't said yes to. */
  eventAsks: { count: number };
  /** Events to come that we compare with your calendar for something new (#343). */
  eventClashes: { count: number };
  /** Why you couldn't make a date (#66), told to whoever suggested it. Missing from an older function. */
  declineReasons: { count: number };
  /** Report and block (#142): how many people you blocked, and your reports Casy keeps. */
  safety: { blocked: number; reportsSent: number };
  /** People you have shared a group with (#222), who can invite you again. */
  friends: { count: number };
  /** How many times you searched for someone by name today (#334); what for is never kept. */
  peopleSearches: number;
  /** Groups you left that are still there (#334), so nobody adds you again without asking. */
  groupsLeft: { count: number };
  /** Friends you share calendars with (#306), and the questions about it still open, as you are shown them. */
  calendarShares: { sharing: number; asked: number; asking: number };
  /**
   * Whether the AI features are on for you (#111), your AI calls recorded (30
   * days), and your yes to the AI using content from your calendar (#120):
   * when you gave it, and whether it is under today's wording (else you are asked again).
   */
  ai: {
    calls: number;
    consent: { givenAt: string; current: boolean } | null;
    /** Nothing since #333, but an app from before it can't read the answer without. */
    corrections: { kept: 0; sharing: false };
  };
}

interface ReasonRow {
  kind: string;
  line: string | null;
  updated_at: string;
  event_invitees: { event_proposals: { title: string } | null } | null;
}

interface AnswerRow {
  question: string;
  yes: boolean;
  answered_at: string;
  event_proposal_dates: { starts_at: string } | null;
}

interface NudgeRow {
  told_at: string;
  group_members: { friend_groups: { name: string } };
}

interface BlindRow {
  blind_id: string;
  answer: string | null;
  blind_dates: { starts_at: string; friend_groups: { name: string } };
}

interface AskRow {
  asked_at: string;
  declined_at: string | null;
  event_proposal_dates: { starts_at: string; event_proposals: { title: string } };
}

interface ClashRow {
  seen: unknown;
  told_at: string | null;
  kept_at: string | null;
  event_proposal_dates: { event_proposals: { title: string } };
}

interface QuietRow {
  missed: number;
  group_members: { friend_groups: { name: string } };
}

/** A friend, or a friend request (#334). */
export interface SavedShare {
  name: string | null;
  /** Also "declined", by you, and "withdrawn", by you: nobody is told of the other's. */
  share: Share | "declined" | "withdrawn";
  askedAt: string;
  friendsSince: string | null;
  /** The group it is about. */
  group: string | null;
}

/**
 * A pair as `me` may read it in their own copy. A no to a question of theirs looks
 * unanswered, as everywhere; one the other took back, or that a block kept from them, was
 * never theirs to see, so it is left out.
 */
export function savedShare(
  row: ShareRow,
  me: string,
  blocked: ReadonlySet<string>,
  now: number,
): SavedShare["share"] | null {
  const share = shareFor(row, me, now);
  if (share) return share;
  if (row.asked_by === me) return row.withdrawn_at ? "withdrawn" : null;
  const other = row.a === me ? row.b : row.a;
  return row.declined_at && !row.withdrawn_at && !blocked.has(other) ? "declined" : null;
}

/** The full copy: everything above, and every stored busy time. */
export interface MyDataExport extends MyData {
  exportedAt: string;
  /** `guess`: what the AI thinks an all-day event takes (#310), where it has said. */
  busyTimes: { calendar: string | null; start: string; end: string; guess?: string }[];
  /** Every entry you told Casy (#116), with the label you checked before it was saved. */
  toldCasyEntries: StoredEntry[];
  /** Every genvej you saved (#175): its name, its group's id, and the plan as the app keeps it. */
  shortcutsSaved: StoredPreset[];
  /** Your personal rules (#66), as the app keeps them. */
  personalRulesSaved: PersonalRule[];
  /** Your rules built from tests (#292), as the app keeps them: groups and people by id. */
  builtRulesSaved: BuiltRule[];
  /** The periods of your life your rules can ask about (#293), with their days. */
  statesSaved: RuleState[];
  /** When the named things your rules ask about are, as your phone last sent them (#301). */
  ruleTimesSaved: { asked: string; start: string; end: string }[];
  /** What you answered to your rules' own questions (#296), and for which date. */
  ruleAnswersSaved: { question: string; yes: boolean; date: string; answeredAt: string }[];
  /** When a rule of yours last told you it has been a while since a group met (#299). */
  ruleNudgesSaved: { group: string; toldAt: string }[];
  /** The blind dates (#311) you are asked about, with your own answer; null when you haven't given one. */
  blindDatesSaved: { group: string; date: string; answer: "yes" | "no" | null }[];
  /** How many in a row you have left unanswered, by group: after three they come without a notification. */
  blindDatesUnanswered: { group: string; count: number }[];
  /** The events you were asked to (#342), and whether you said no. */
  eventAsksSaved: { event: string; date: string; askedAt: string; saidNo: boolean }[];
  /** When you were busy during an event as its date was set (#343), and whether you were told of more. */
  eventClashesSaved: {
    event: string;
    busy: { start: string; end: string }[];
    toldAt: string | null;
    stillComing: boolean;
  }[];
  /** Your available windows (#66), as the app keeps them. */
  availableWindowsSaved: AvailableWindow[];
  /** Why you couldn't make a date (#66): for which event, and what you said. */
  declineReasonsSaved: { event: string; kind: string; line: string | null; saidAt: string }[];
  /** Who you blocked (#142), by the name they go by, and when. */
  blockedPeople: { name: string | null; since: string }[];
  /** People you have shared a group with (#222), by the name they go by, and since when. */
  friendsFromGroups: { name: string | null; since: string }[];
  /** Your friends and every friend request kept (#306, #334), as you know of them. */
  calendarSharesSaved: SavedShare[];
  /** Groups a friend put you in (#334), and who. */
  addedToGroups: { group: string; by: string | null; at: string }[];
  /** Groups you left (#334), kept with the group. */
  groupsLeftSaved: string[];
  /** Your reports Casy keeps (#142): what about, why, your note, when. */
  reportsSent: { kind: string; reason: string; note: string | null; sentAt: string }[];
}

export function credentialKind(provider: Provider, hasSecret: boolean): CredentialKind | null {
  if (!hasSecret) return null;
  if (provider === "apple") return "password";
  if (provider === "ics") return "link";
  return "oauth";
}

/** How the person signs in, from their login: every provider named once, email last. */
export function signInMethods(caller: Caller): string[] {
  const listed = caller.app_metadata?.providers;
  const providers = Array.isArray(listed)
    ? listed.filter((p): p is string => typeof p === "string")
    : typeof caller.app_metadata?.provider === "string"
      ? [caller.app_metadata.provider]
      : [];
  const unique = [...new Set(providers)];
  return [...unique.filter((p) => p !== "email"), ...unique.filter((p) => p === "email")];
}

interface SourceRow {
  id: string;
  display_name: string | null;
  custom_name: string | null;
  purpose: string | null;
  category_name: string | null;
  purpose_source: string | null;
  priority: string;
  included: boolean;
  event_priorities?: { start_at: string; end_at: string; priority: string; learned?: boolean }[];
  calendar_busy_cache: { count: number }[];
}

export interface ConnectionRow {
  provider: Provider;
  account_label: string | null;
  status: string;
  created_at: string;
  last_synced_at: string | null;
  wake_token?: string | null;
  calendar_secrets: { connection_id: string } | { connection_id: string }[] | null;
  calendar_sources: SourceRow[];
}

/** The accounts and their calendars, each calendar with its own count of busy times. */
export function shapeCalendars(rows: ConnectionRow[]): MyData["calendars"] {
  return rows.map((row) => {
    const secrets = row.calendar_secrets;
    const hasSecret = Array.isArray(secrets) ? secrets.length > 0 : secrets !== null;
    return {
      provider: row.provider,
      label: row.account_label,
      status: row.status,
      connectedAt: row.created_at,
      lastSyncedAt: row.last_synced_at,
      credential: credentialKind(row.provider, hasSecret),
      ...(row.wake_token ? { phoneKey: true as const } : {}),
      calendars: row.calendar_sources.map((s) => ({
        name: s.display_name,
        customName: s.custom_name,
        purpose: s.purpose,
        categoryName: s.category_name,
        purposeGuessed: s.purpose_source === "ai" && s.purpose !== null,
        priority: s.priority,
        ...(s.event_priorities?.length ? { eventPriorities: s.event_priorities } : {}),
        included: s.included,
        busyCount: s.calendar_busy_cache[0]?.count ?? 0,
      })),
    };
  });
}

export interface MembershipRow {
  joined_at: string;
  prime_dates?: boolean;
  friend_groups: {
    name: string;
    description?: string | null;
    created_by: string | null;
    group_members: { count: number }[];
  } | null;
}

export function shapeGroups(rows: MembershipRow[], youId: string): MyData["groups"] {
  return rows
    .filter((row) => row.friend_groups !== null)
    .map(({ joined_at, prime_dates, friend_groups: group }) => ({
      name: group!.name,
      description: group!.description ?? null,
      members: group!.group_members[0]?.count ?? 0,
      createdByYou: group!.created_by === youId,
      joinedAt: joined_at,
      primeDates: prime_dates !== false,
    }));
}

/** A count, from a query asked for one with `head: true`. */
async function count(query: PromiseLike<{ count: number | null; error: unknown }>) {
  const { count, error } = await query;
  if (error) throw error;
  return count ?? 0;
}

/** Everything for the screen: one read each, all at once. */
/** The language saved on the account for its emails (auth-email), if it is one Casy writes in. */
export function savedLanguage(caller: Caller): string | null {
  const lang = caller.user_metadata?.lang;
  return lang === "da" || lang === "en" ? lang : null;
}

export async function readMyData(db: Db, caller: Caller, now = new Date()): Promise<MyData> {
  const me = caller.id;
  const head = { count: "exact" as const, head: true };
  const nowIso = now.toISOString();

  const [profile, connections, primary, memberships] = await Promise.all([
    db
      .from("profiles")
      .select("display_name, name_is_custom, avatar_path, findable_since, searchable")
      .eq("id", me)
      .maybeSingle(),
    db
      .from("calendar_connections")
      .select(
        "id, provider, account_label, status, created_at, last_synced_at, wake_token, " +
          "calendar_secrets(connection_id), " +
          "calendar_sources(id, display_name, custom_name, purpose, category_name, purpose_source, priority, event_priorities(start_at,end_at,priority,learned), included, calendar_busy_cache(count))",
      )
      .eq("profile_id", me)
      .order("created_at", { ascending: true }),
    db
      .from("primary_calendars")
      .select("auto_add, lang, calendar_sources(display_name, custom_name)")
      .eq("profile_id", me)
      .maybeSingle(),
    db
      .from("group_members")
      .select(
        "joined_at, prime_dates, friend_groups(name, description, created_by, group_members(count))",
      )
      .eq("profile_id", me)
      .order("joined_at", { ascending: true }),
  ]);
  for (const r of [profile, connections, primary, memberships]) if (r.error) throw r.error;

  const connectionRows = connections.data as unknown as (ConnectionRow & { id: string })[];
  const sourceIds = connectionRows.flatMap((c) => c.calendar_sources.map((s) => s.id));
  // No calendars: an empty `in` list would be a malformed filter, so skip the reads.
  const busyRange = (ascending: boolean, column: "start_at" | "end_at") =>
    db
      .from("calendar_busy_cache")
      .select("start_at, end_at")
      .in("source_id", sourceIds)
      .order(column, { ascending })
      .limit(1)
      .maybeSingle();

  const [
    busyCount,
    first,
    last,
    next,
    linksMade,
    friendLinksMade,
    friendLinksActive,
    linksActive,
    pending,
    declined,
    sent,
    lookups,
    invitedTo,
    suggested,
    answers,
    declinedDates,
    added,
    deleted,
    aiCalls,
    consent,
    toldCasy,
    groupPictures,
    shortcuts,
    shortcutPictures,
    rulesRow,
    reasonsCount,
    ruleAnswers,
    ruleNudges,
    blindDates,
    eventAsks,
    eventClashes,
    blockedCount,
    reportsCount,
    friendsCount,
    appleTokens,
    push,
    shares,
    searched,
    groupsLeft,
  ] = await Promise.all([
    sourceIds.length
      ? count(db.from("calendar_busy_cache").select("id", head).in("source_id", sourceIds))
      : 0,
    sourceIds.length ? busyRange(true, "start_at") : null,
    sourceIds.length ? busyRange(false, "end_at") : null,
    sourceIds.length
      ? db
          .from("calendar_busy_cache")
          .select("start_at, end_at")
          .in("source_id", sourceIds)
          .gte("end_at", nowIso)
          .order("start_at", { ascending: true })
          .limit(3)
      : null,
    count(db.from("group_invites").select("id", head).eq("created_by", me)),
    count(db.from("friend_links").select("id", head).eq("created_by", me)),
    count(db.from("friend_links").select("id", head).eq("created_by", me).gt("expires_at", nowIso)),
    count(
      db.from("group_invites").select("id", head).eq("created_by", me).gt("expires_at", nowIso),
    ),
    count(
      db
        .from("group_invitations")
        .select("group_id", head)
        .eq("profile_id", me)
        .eq("status", "pending"),
    ),
    count(
      db
        .from("group_invitations")
        .select("group_id", head)
        .eq("profile_id", me)
        .eq("status", "declined"),
    ),
    count(db.from("group_invitations").select("group_id", head).eq("invited_by", me)),
    count(db.from("group_email_lookups").select("id", head).eq("profile_id", me)),
    count(db.from("event_invitees").select("proposal_id", head).eq("profile_id", me)),
    count(db.from("event_proposals").select("id", head).eq("created_by", me)),
    count(db.from("event_responses").select("date_id", head).eq("profile_id", me)),
    count(db.from("event_proposal_dates").select("id", head).eq("declined_by", me)),
    count(
      db
        .from("calendar_event_writes")
        .select("proposal_id", head)
        .eq("profile_id", me)
        .eq("added", true),
    ),
    count(
      db
        .from("calendar_event_writes")
        .select("proposal_id", head)
        .eq("profile_id", me)
        .not("gone_at", "is", null),
    ),
    count(db.from("ai_calls").select("id", head).eq("profile_id", me)),
    db.from("ai_consent").select("version, given_at").eq("profile_id", me).maybeSingle(),
    count(db.from("casy_entries").select("id", head).eq("profile_id", me)),
    count(db.from("friend_groups").select("id", head).eq("picture_by", me)),
    count(db.from("plan_presets").select("id", head).eq("profile_id", me)),
    count(
      db
        .from("plan_presets")
        .select("id", head)
        .eq("profile_id", me)
        .not("picture_path", "is", null),
    ),
    db
      .from("personal_rules")
      .select("rules, available, built, states, named, town, winter_week, travel_by")
      .eq("profile_id", me)
      .maybeSingle(),
    count(db.from("event_decline_reasons").select("proposal_id", head).eq("profile_id", me)),
    count(db.from("event_rule_answers").select("question", head).eq("profile_id", me)),
    count(db.from("rule_nudges").select("group_id", head).eq("profile_id", me)),
    count(db.from("blind_date_people").select("blind_id", head).eq("profile_id", me)),
    count(db.from("event_asks").select("date_id", head).eq("profile_id", me)),
    count(db.from("event_clashes").select("date_id", head).eq("profile_id", me)),
    count(db.from("blocked_people").select("blocked_id", head).eq("blocker_id", me)),
    count(db.from("content_reports").select("id", head).eq("reporter_id", me)),
    count(db.from("friends").select("friend_id", head).eq("profile_id", me)),
    count(db.from("apple_sign_ins").select("profile_id", head).eq("profile_id", me)),
    readPushSettings(db, me),
    sharesOf(db, me),
    db.from("people_searches").select("day, searches").eq("profile_id", me).maybeSingle(),
    count(
      db
        .from("group_invitations")
        .select("group_id", head)
        .eq("profile_id", me)
        .eq("status", "left"),
    ),
  ]);
  const sharesThat = (are: Share) => [...shares.values()].filter((s) => s === are).length;
  for (const r of [first, last, next, consent, rulesRow, searched]) if (r?.error) throw r.error;
  const consentRow = consent.data as {
    version: number;
    given_at: string;
  } | null;

  const primaryRow = primary.data as unknown as {
    auto_add: boolean;
    lang: string;
    calendar_sources: { display_name: string | null; custom_name: string | null } | null;
  } | null;
  const profileRow = profile.data as {
    display_name: string | null;
    name_is_custom: boolean;
    avatar_path: string | null;
    findable_since: string | null;
    searchable: boolean;
  } | null;
  const blocks = (next?.data ?? []) as { start_at: string; end_at: string }[];

  // Weekly events (#94): the coming weeks you were found unable to make.
  const weeksCant = await count(
    db.from("event_series_weeks").select("proposal_id", head).contains("cant", [me]),
  );
  return {
    account: {
      email: caller.email ?? null,
      name: profileRow?.display_name ?? null,
      nameIsCustom: profileRow?.name_is_custom ?? false,
      findableSince: profileRow?.findable_since ?? null,
      searchable: profileRow?.searchable !== false,
      picture: !!profileRow?.avatar_path,
      signIn: signInMethods(caller),
      appleToken: appleTokens > 0,
      push,
      language: savedLanguage(caller),
      createdAt: caller.created_at ?? null,
    },
    calendars: shapeCalendars(connectionRows),
    primary: primaryRow
      ? {
          calendar:
            primaryRow.calendar_sources?.custom_name ??
            primaryRow.calendar_sources?.display_name ??
            null,
          autoAdd: primaryRow.auto_add,
          lang: primaryRow.lang,
        }
      : null,
    busy: {
      count: busyCount,
      first: (first?.data as { start_at: string } | null)?.start_at ?? null,
      last: (last?.data as { end_at: string } | null)?.end_at ?? null,
      next: blocks.map((b) => ({ start: b.start_at, end: b.end_at })),
    },
    groups: shapeGroups(memberships.data as unknown as MembershipRow[], me),
    inviteLinks: { made: linksMade, active: linksActive },
    friendLinks: { made: friendLinksMade, active: friendLinksActive },
    invitations: { pending, declined, sent },
    emailLookups: lookups,
    events: { invitedTo, suggested, answers, declined: declinedDates, weeksCant },
    calendarEntries: { added, deletedByYou: deleted },
    toldCasy: { count: toldCasy },
    groupPictures: { count: groupPictures },
    shortcuts: { count: shortcuts, pictures: shortcutPictures },
    personalRules: {
      count: storedRules(rulesRow.data?.rules).length + storedBuilt(rulesRow.data?.built).length,
    },
    availableWindows: { count: storedWindows(rulesRow.data?.available).length },
    ruleStates: { count: storedStates(rulesRow.data?.states).length },
    ruleTimes: { count: [...storedTimes(rulesRow.data?.named).values()].flat().length },
    declineReasons: { count: reasonsCount },
    weatherTown: townOf(rulesRow.data?.town)?.name ?? null,
    winterWeek: winterWeekOf(rulesRow.data?.winter_week),
    travelBy: travelByOf(rulesRow.data?.travel_by),
    ruleAnswers: { count: ruleAnswers },
    ruleNudges: { count: ruleNudges },
    blindDates: { count: blindDates },
    eventAsks: { count: eventAsks },
    eventClashes: { count: eventClashes },
    safety: { blocked: blockedCount, reportsSent: reportsCount },
    friends: { count: friendsCount },
    // Yesterday's is deleted during the night: until then it isn't today's.
    peopleSearches:
      searched.data?.day === danishDay(now.getTime()) ? (searched.data.searches as number) : 0,
    groupsLeft: { count: groupsLeft },
    calendarShares: {
      sharing: sharesThat("on"),
      asked: sharesThat("asked"),
      asking: sharesThat("asks"),
    },
    ai: {
      calls: aiCalls,
      consent: consentRow
        ? { givenAt: consentRow.given_at, current: consentRow.version >= CONSENT_STILL_GOOD }
        : null,
      corrections: { kept: 0, sharing: false },
    },
  };
}

/** Their personal rules and available windows (#66) as kept, for the download. */
async function savedRules(
  db: Db,
  me: string,
): Promise<{
  rules: PersonalRule[];
  windows: AvailableWindow[];
  built: BuiltRule[];
  states: RuleState[];
  times: MyDataExport["ruleTimesSaved"];
}> {
  const { data, error } = await db
    .from("personal_rules")
    .select("rules, available, built, states, named, town, winter_week")
    .eq("profile_id", me)
    .maybeSingle();
  if (error) throw error;
  return {
    rules: storedRules(data?.rules),
    windows: storedWindows(data?.available),
    built: storedBuilt(data?.built),
    states: storedStates(data?.states),
    times: [...storedTimes(data?.named)].flatMap(([asked, spans]) =>
      spans.map((s) => ({
        asked,
        start: new Date(s.start).toISOString(),
        end: new Date(s.end).toISOString(),
      })),
    ),
  };
}

/** Your own answer to a blind date (#311), read back for you alone. */
async function ownAnswer(row: BlindRow, me: string): Promise<"yes" | "no" | null> {
  if (!row.answer) return null;
  return (await saysYes(row.answer, row.blind_id, me, encryptionKeyFromEnv())) ? "yes" : "no";
}

/** The download: the screen's data and every stored busy time, page by page. */
export async function exportMyData(
  db: Db,
  caller: Caller,
  now = new Date(),
): Promise<MyDataExport> {
  const data = await readMyData(db, caller, now);
  const saved =
    data.personalRules.count + data.availableWindows.count + data.ruleStates.count > 0
      ? await savedRules(db, caller.id)
      : { rules: [], windows: [], built: [], states: [], times: [] };
  const { data: sources, error } = await db
    .from("calendar_sources")
    .select("id, display_name, custom_name, calendar_connections!inner(profile_id)")
    .eq("calendar_connections.profile_id", caller.id);
  if (error) throw error;
  const names = new Map(
    (sources as { id: string; display_name: string | null; custom_name: string | null }[]).map(
      (s) => [s.id, s.custom_name ?? s.display_name],
    ),
  );

  const busyTimes: MyDataExport["busyTimes"] = [];
  if (names.size > 0) {
    const { rows } = await readPages<{
      source_id: string;
      start_at: string;
      end_at: string;
      guess: string | null;
    }>((count) =>
      db
        .from("calendar_busy_cache")
        .select("source_id, start_at, end_at, guess", count)
        .in("source_id", [...names.keys()])
        .order("start_at", { ascending: true })
        .order("id", { ascending: true }),
    );
    for (const r of rows) {
      busyTimes.push({
        calendar: names.get(r.source_id) ?? null,
        start: r.start_at,
        end: r.end_at,
        // What the phone's AI takes an all-day event for (#310).
        ...(r.guess ? { guess: r.guess } : {}),
      });
    }
  }

  // What they told Casy (#116): at most 100, so one read.
  const { data: told, error: toldError } = await db
    .from("casy_entries")
    .select(ENTRY_COLUMNS)
    .eq("profile_id", caller.id)
    .order("start_at", { ascending: true });
  if (toldError) throw toldError;

  // Genveje (#175): at most 12, so one read.
  const { data: presets, error: presetsError } = await db
    .from("plan_presets")
    .select(PRESET_COLUMNS)
    .eq("profile_id", caller.id)
    .order("created_at");
  if (presetsError) throw presetsError;

  // Report and block (#142): small lists, one read each.
  const blocked = await listBlocked(db, caller.id);
  // Friends from groups (#222): names one read apart, as for those you blocked.
  const { data: friendRows, error: friendsError } = await db
    .from("friends")
    .select("friend_id, created_at")
    .eq("profile_id", caller.id);
  if (friendsError) throw friendsError;
  const blockedIds = new Set(blocked.map((b) => b.profileId));
  const shares = (await shareRowsOf(db, caller.id)).flatMap((row) => {
    const share = savedShare(row, caller.id, blockedIds, now.getTime());
    return share ? [{ row, share, id: row.a === caller.id ? row.b : row.a }] : [];
  });
  // Who put you in a group, and those you left (#334).
  const [put, left] = await Promise.all([
    db
      .from("group_members")
      .select("added_by, joined_at, friend_groups!inner(name)")
      .eq("profile_id", caller.id)
      .not("added_by", "is", null),
    db
      .from("group_invitations")
      .select("friend_groups!inner(name)")
      .eq("profile_id", caller.id)
      .eq("status", "left"),
  ]);
  if (put.error) throw put.error;
  if (left.error) throw left.error;
  const putRows = put.data as unknown as {
    added_by: string;
    joined_at: string;
    friend_groups: { name: string };
  }[];
  const { data: friendNames, error: friendNamesError } = await db
    .from("profiles")
    .select("id, display_name")
    .in("id", [
      ...new Set([
        ...friendRows.map((f) => f.friend_id as string),
        ...shares.map((s) => s.id),
        ...putRows.map((p) => p.added_by),
      ]),
    ]);
  if (friendNamesError) throw friendNamesError;
  const { data: groupNames, error: groupNamesError } = await db
    .from("friend_groups")
    .select("id, name")
    .in("id", [...new Set(shares.flatMap((s) => s.row.group_id ?? []))]);
  if (groupNamesError) throw groupNamesError;
  const groupNameOf = new Map(groupNames.map((g) => [g.id as string, g.name as string]));
  const friendNameOf = new Map(friendNames.map((p) => [p.id as string, p.display_name as string]));
  const { data: reports, error: reportsError } = await db
    .from("content_reports")
    .select("kind, reason, note, created_at")
    .eq("reporter_id", caller.id)
    .order("created_at", { ascending: false });
  if (reportsError) throw reportsError;
  const { data: reasons, error: reasonsError } = await db
    .from("event_decline_reasons")
    .select("kind, line, updated_at, event_invitees(event_proposals(title))")
    .eq("profile_id", caller.id);
  if (reasonsError) throw reasonsError;
  const { data: ruleAnswers, error: answersError } = await db
    .from("event_rule_answers")
    .select("question, yes, answered_at, event_proposal_dates(starts_at)")
    .eq("profile_id", caller.id);
  if (answersError) throw answersError;
  const { data: nudges, error: nudgesError } = await db
    .from("rule_nudges")
    .select("told_at, group_members!inner(friend_groups!inner(name))")
    .eq("profile_id", caller.id);
  if (nudgesError) throw nudgesError;
  const [blind, quiet, asks, clashes] = await Promise.all([
    db
      .from("blind_date_people")
      .select("blind_id, answer, blind_dates!inner(starts_at, friend_groups!inner(name))")
      .eq("profile_id", caller.id),
    db
      .from("blind_date_quiet")
      .select("missed, group_members!inner(friend_groups!inner(name))")
      .eq("profile_id", caller.id)
      .gt("missed", 0),
    db
      .from("event_asks")
      .select(
        "asked_at, declined_at, event_proposal_dates!inner(starts_at, event_proposals!inner(title))",
      )
      .eq("profile_id", caller.id),
    db
      .from("event_clashes")
      .select("seen, told_at, kept_at, event_proposal_dates!inner(event_proposals!inner(title))")
      .eq("profile_id", caller.id),
  ]);
  if (blind.error) throw blind.error;
  if (quiet.error) throw quiet.error;
  if (asks.error) throw asks.error;
  if (clashes.error) throw clashes.error;
  return {
    ...data,
    exportedAt: now.toISOString(),
    busyTimes,
    toldCasyEntries: (told as EntryRow[]).map(storedFrom),
    shortcutsSaved: (presets as PresetRow[]).map(presetFrom),
    personalRulesSaved: saved.rules,
    builtRulesSaved: saved.built,
    statesSaved: saved.states,
    ruleTimesSaved: saved.times,
    ruleAnswersSaved: (ruleAnswers as unknown as AnswerRow[]).map((a) => ({
      question: a.question,
      yes: a.yes,
      date: a.event_proposal_dates?.starts_at ?? "",
      answeredAt: a.answered_at,
    })),
    ruleNudgesSaved: (nudges as unknown as NudgeRow[]).map((n) => ({
      group: n.group_members.friend_groups.name,
      toldAt: n.told_at,
    })),
    blindDatesSaved: await Promise.all(
      (blind.data as unknown as BlindRow[]).map(async (b) => ({
        group: b.blind_dates.friend_groups.name,
        date: b.blind_dates.starts_at,
        answer: await ownAnswer(b, caller.id),
      })),
    ),
    blindDatesUnanswered: (quiet.data as unknown as QuietRow[]).map((q) => ({
      group: q.group_members.friend_groups.name,
      count: q.missed,
    })),
    eventAsksSaved: (asks.data as unknown as AskRow[]).map((a) => ({
      event: a.event_proposal_dates.event_proposals.title,
      date: a.event_proposal_dates.starts_at,
      askedAt: a.asked_at,
      saidNo: a.declined_at !== null,
    })),
    eventClashesSaved: (clashes.data as unknown as ClashRow[]).map((c) => ({
      event: c.event_proposal_dates.event_proposals.title,
      busy: storedSpans(c.seen).map(([start, end]) => ({
        start: new Date(start).toISOString(),
        end: new Date(end).toISOString(),
      })),
      toldAt: c.told_at,
      stillComing: c.kept_at !== null,
    })),
    availableWindowsSaved: saved.windows,
    declineReasonsSaved: (reasons as unknown as ReasonRow[]).map((r) => ({
      event: r.event_invitees?.event_proposals?.title ?? "",
      kind: r.kind,
      line: r.line,
      saidAt: r.updated_at,
    })),
    blockedPeople: blocked.map((b) => ({ name: b.name, since: b.blockedAt })),
    friendsFromGroups: friendRows.map((f) => ({
      name: friendNameOf.get(f.friend_id as string) ?? null,
      since: f.created_at as string,
    })),
    calendarSharesSaved: shares.map(({ row, share, id }) => ({
      name: friendNameOf.get(id) ?? null,
      share,
      askedAt: row.asked_at,
      friendsSince: row.agreed_at,
      group: groupNameOf.get(row.group_id ?? "") ?? null,
    })),
    addedToGroups: putRows.map((p) => ({
      group: p.friend_groups.name,
      by: friendNameOf.get(p.added_by) ?? null,
      at: p.joined_at,
    })),
    groupsLeftSaved: (left.data as unknown as { friend_groups: { name: string } }[]).map(
      (l) => l.friend_groups.name,
    ),
    reportsSent: (
      reports as { kind: string; reason: string; note: string | null; created_at: string }[]
    ).map((r) => ({ kind: r.kind, reason: r.reason, note: r.note, sentAt: r.created_at })),
  };
}
