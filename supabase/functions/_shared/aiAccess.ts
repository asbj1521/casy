/**
 * Who Casy's AI may work for (#111, #147), on its own so that functions which
 * only ask (groups' whoami) don't load Anthropic's SDK. The AI is there for
 * everyone, and does nothing for anyone until they have said yes.
 */
import { isAdminId } from "./admin.ts";
import type { Db } from "./supabaseAdmin.ts";

/**
 * Whether this person is an admin or AI tester (ai_access.tester): more daily
 * calls, and what is only for testing, such as Your data's diagnostics. Every
 * such thing checks this, never admin status alone, so a tester's account (the
 * operator's own test account, for one) gets each of them.
 */
export async function aiTesterAllowed(db: Pick<Db, "from">, profileId: string): Promise<boolean> {
  if (isAdminId(profileId, Deno.env.get("ADMIN_USER_IDS"))) return true;
  const { data, error } = await db
    .from("ai_access")
    .select("tester")
    .eq("profile_id", profileId)
    .maybeSingle();
  if (error) throw error;
  return (data as { tester?: boolean } | null)?.tester === true;
}

/**
 * The wording of the yes people give to Casy's AI (#120): the names of their
 * calendars and the titles of their events, and since 5 what they write or say
 * to it and the events they plan. Raised whenever the AI may do more with it, which asks everyone
 * again: a yes under an older number counts as none. 2 (#119): the phone also
 * shares, for each important event, when it starts and how much it matters
 * (never its title), so a vote's dates can be ranked for the whole group. 3
 * (#122): corrections of the AI are sent to Casy for review (a label
 * correction with its title, a plan with its text), unless the person switches
 * that off in Your data. 4 (#115): for flights, trains and buses the event's
 * place goes too, so the app can find trips. 5 (#147): one yes for all of the
 * AI, now that it is there for everyone. 6 (#66): why someone can't make a
 * date, said in their own words, becomes a line for whoever suggested it, once
 * they have approved it. 7 (#295): the name, place and note of a plan are read
 * for the rules of those it is for, and words from a rule ("only if it's free")
 * go along whenever someone plans; #305 reads the same name and place for how far away it is.
 * 8 (#310): what the AI takes an all-day event for decides whether its evenings, or the day,
 * count as free. Keep it in step with the privacy policy's AI section.
 */
export const CONSENT_VERSION = 8;

/**
 * The oldest yes that still covers everything it was given for. A new part is asked about by
 * raising CONSENT_VERSION alone, with a number of its own below: what somebody said yes to goes on
 * while they are asked, also in an app too old to ask them. Raised too only when what the AI
 * already does changes, which stops it for everybody until they answer.
 */
export const CONSENT_STILL_GOOD = 7;

/** The guesses about all-day events (#310) count only under the wording that names them. */
export const GUESS_CONSENT = 8;

/**
 * Say yes under the wording they were `shown` (an app or page from before it said so showed 7 at
 * most, so nobody has said yes to what they never read), or take the yes back: the row goes, and
 * so do the facts the person's phone shared for ranking dates (#119), the
 * corrections they sent for review (#122) and what it took their all-day events
 * for (#310), which were only shared under the yes. Saying yes again keeps a choice to share no corrections: that switch is
 * the person's own.
 */
export async function setAiConsent(
  db: Pick<Db, "from">,
  profileId: string,
  on: boolean,
  shown: number = CONSENT_STILL_GOOD,
): Promise<void> {
  const { error } = on
    ? await db.from("ai_consent").upsert(
        {
          profile_id: profileId,
          version: Math.min(shown, CONSENT_VERSION),
          given_at: new Date().toISOString(),
        },
        { onConflict: "profile_id" },
      )
    : await db.from("ai_consent").delete().eq("profile_id", profileId);
  if (error) throw error;
  if (!on) {
    for (const table of ["ai_day_facts", "ai_corrections"]) {
      const { error: sharedError } = await db.from(table).delete().eq("profile_id", profileId);
      if (sharedError) throw sharedError;
    }
    // When the things their rules ask about are (#301): found by the AI's labels.
    // Those found by a word alone, the phone sends again.
    const { error: timesError } = await db
      .from("personal_rules")
      .update({ named: {}, named_at: null })
      .eq("profile_id", profileId);
    if (timesError) throw timesError;
    // What it guessed their all-day events take (#310): whole days again.
    const { data: sources, error: sourcesError } = await db
      .from("calendar_sources")
      .select("id, calendar_connections!inner(profile_id)")
      .eq("calendar_connections.profile_id", profileId);
    if (sourcesError) throw sourcesError;
    const ids = (sources as { id: string }[]).map((s) => s.id);
    if (ids.length > 0) {
      const { error: guessError } = await db
        .from("calendar_busy_cache")
        .update({ guess: null })
        .in("source_id", ids)
        .not("guess", "is", null);
      if (guessError) throw guessError;
    }
  }
}

/**
 * Switch the sending of corrections to Casy for review (#122) on or off,
 * without touching the yes itself. Only for someone who has said yes: the
 * switch lives on that row. Returns false when there is none.
 */
export async function setAiSharing(
  db: Pick<Db, "from">,
  profileId: string,
  on: boolean,
): Promise<boolean> {
  const { data, error } = await db
    .from("ai_consent")
    .update({ share_corrections: on })
    .eq("profile_id", profileId)
    .select("profile_id");
  if (error) throw error;
  return (data ?? []).length > 0;
}

/**
 * Whether this person's corrections of the AI may be stored for review
 * (#122): they said yes under a wording that still counts, and haven't switched sharing
 * off. Admins and testers need the yes too: sharing is for real use.
 */
export async function aiSharesCorrections(
  db: Pick<Db, "from">,
  profileId: string,
): Promise<boolean> {
  const { data, error } = await db
    .from("ai_consent")
    .select("version, share_corrections")
    .eq("profile_id", profileId)
    .maybeSingle();
  if (error) throw error;
  const row = data as { version?: number; share_corrections?: boolean } | null;
  return (row?.version ?? 0) >= CONSENT_STILL_GOOD && row?.share_corrections === true;
}

/** The wording this person last said yes to; 0 for no yes. */
export async function aiConsentVersion(db: Pick<Db, "from">, profileId: string): Promise<number> {
  const { data, error } = await db
    .from("ai_consent")
    .select("version")
    .eq("profile_id", profileId)
    .maybeSingle();
  if (error) throw error;
  return (data as { version?: number } | null)?.version ?? 0;
}

/** Whether this person has said yes, under the wording `since` or a later one. */
export async function aiConsented(
  db: Pick<Db, "from">,
  profileId: string,
  since: number = CONSENT_STILL_GOOD,
): Promise<boolean> {
  return (await aiConsentVersion(db, profileId)) >= since;
}

/**
 * Whether Casy's AI may work for this person (#147): they have said yes, or
 * they are an admin or AI tester. runSkill asks this before every call, so
 * nothing reaches Anthropic without it.
 */
export async function aiContentAllowed(
  db: Pick<Db, "from">,
  profileId: string,
  since: number = CONSENT_STILL_GOOD,
): Promise<boolean> {
  return (await aiTesterAllowed(db, profileId)) || (await aiConsented(db, profileId, since));
}

/** Refused before anything is read, claimed or asked. */
export const CONTENT_NOT_ALLOWED = "The AI needs your yes first.";
