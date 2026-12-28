/**
 * Suggested events: suggest a date to your group, answer one suggested to
 * you, cancel one you suggested or change its place and note (edit, #84),
 * leave one someone else suggested, search an open vote again with the members
 * it left out (search-again, #240), ask members to one whose date is set (ask-in,
 * answered with ask-answer, #342), say you still come though something new clashes
 * (clash-keep, #343), and list everything you're part of.
 *
 * One function with an `action` in the POST body, the same shape as `groups`.
 * Identity always comes from the caller's verified login (_shared/auth.ts);
 * a group or event id in the request gets you no further than your own
 * membership already does.
 *
 * Events are votes (#74): several dates at once, which everyone answers
 * (answer: can, rather not, can't) by swiping through them. The older flow of
 * one date at a time, accepted or declined, was retired in #159: such events
 * are still listed (scheduled or past) but no longer answered.
 * The database decides a vote once everyone has answered or its deadline
 * passes (decide_vote); if every date has a decline, the suggester picks
 * one (choose), or anyone left when the suggester is gone (#339, may_run_event).
 * Votes past their deadline are decided on the next list.
 * A vote has no deadline unless the suggester gives it one (#179), when
 * suggesting or later (deadline), and the suggester can settle it at once
 * with the answers so far (settle).
 *
 * What members see of each other here: names, and who has accepted or
 * declined which date. Never an email, a calendar or an event title from
 * anyone's calendar. Why someone can't (reason, #66) goes to the suggester
 * alone, and back to the person who gave it. Someone's rule that no longer
 * fits who is coming (#293, ruleNotes.ts) is told to them alone.
 *
 * Agreed events also go into people's calendars (calendarWrites.ts): on an
 * "Add to my calendar" click (add-to-calendar), into the calendar picked for
 * that event or their primary one (#338), or on their own for
 * anyone with "Add automatically" on, once an event is scheduled. A cancel
 * takes them out again. The calendar work runs after the answer is sent, so
 * accepting or cancelling never waits on iCloud; the hourly sync retries
 * whatever didn't work. `ics` hands out the same entry as a file, for
 * people with no primary calendar.
 */
import { refuseBlockedWords } from "../_shared/contentFilter.ts";
import { requireCaller } from "../_shared/auth.ts";
import {
  catchUpWrites,
  processWrites,
  requireWritableCalendar,
  unwantEverywhere,
  wantInCalendar,
} from "../_shared/calendarWrites.ts";
import { buildEventIcs, eventResourceName } from "../_shared/eventIcs.ts";
import {
  cleanEventTitle,
  isEventSettings,
  parseCandidateDates,
  parseEventDate,
  parseMemberIds,
  settingsFor,
  voteAnswerBy,
} from "../_shared/events.ts";
import { cleanReason, removeReason, saveReason } from "../_shared/declineReasons.ts";
import { displayNameFor, requireMember } from "../_shared/groups.ts";
import { afterResponse, HttpError, requireString, serve } from "../_shared/http.ts";
import { readPlan } from "../_shared/eventReads.ts";
import { groupMemberIds, MAX_RANKED_DATES, scoreDates } from "../_shared/rankDates.ts";
import { cleanProfile } from "../_shared/profileAi.ts";
import { encryptionKeyFromEnv } from "../_shared/secretBox.ts";
import { langOf } from "../_shared/i18n.ts";
import { readUuid } from "../_shared/presets.ts";
import { supabaseAdmin } from "../_shared/supabaseAdmin.ts";
import { listAsks } from "./asks.ts";
import { listEvents } from "./list.ts";
import { answerRule, tellRuleOwners } from "./ruleNotes.ts";
import { ruleOf, seriesTimes } from "../_shared/series.ts";
import { eventDetails, invitedMembers, storeMatchScores } from "./suggest.ts";

serve("events", async (req, body) => {
  const action = requireString(body, "action");
  const db = supabaseAdmin();
  const caller = await requireCaller(req, db);
  const profileId = caller.id;
  const callerName = displayNameFor(caller);
  const lang = langOf(req);
  const list = async () => ({ events: await listEvents(db, profileId, callerName, lang) });
  const one = async (proposalId: string) => {
    const [event] = await listEvents(db, profileId, callerName, lang, proposalId);
    if (!event) throw new HttpError(404, "That event no longer exists.");
    return event;
  };
  // After a change that may have scheduled or cancelled an event: its
  // calendar entries brought in line once the answer has gone. A failure
  // there is only logged; the hourly sync tries again.
  const syncCalendarsLater = (proposalId: string) =>
    afterResponse("calendar writes after an event change", () =>
      catchUpWrites(db, encryptionKeyFromEnv(), { proposalId }),
    );

  // After an answer or someone leaving: whoever's rule asks who is coming (#293).
  const checkRulesLater = (proposalId: string) =>
    afterResponse("rules after an answer", () => tellRuleOwners(db, proposalId, profileId));

  // The suggester's own buttons, and anyone's still on it once the suggester is gone (#339).
  const mayRun = async (proposalId: string) => {
    const { data, error } = await db.rpc("may_run_event", {
      p_proposal_id: proposalId,
      p_profile_id: profileId,
    });
    if (error) throw error;
    return data === true;
  };

  // Nobody suggested a blind date (#311): whoever is on may write what and where, and a no
  // is leaving it, as there is no other date to vote about.
  const isBlind = async (proposalId: string) => {
    const { data, error } = await db
      .from("event_proposals")
      .select("blind_id")
      .eq("id", proposalId)
      .maybeSingle();
    if (error) throw error;
    return !!data?.blind_id;
  };
  const leave = async (proposalId: string) => {
    const { data: outcome, error } = await db.rpc("leave_event", {
      p_proposal_id: proposalId,
      p_profile_id: profileId,
    });
    if (error) throw error;
    if (outcome === "not_found") throw new HttpError(404, "That event no longer exists.");
    if (outcome === "creator") {
      throw new HttpError(403, "You suggested this event, so cancel it instead.");
    }
    if (outcome === "closed") throw new HttpError(409, "That event is no longer going ahead.");
    // "not_invited" is a second click: already gone, so the list without it
    // is the answer.
    if (outcome !== "not_invited") {
      // Out of the leaver's own calendar; if leaving scheduled the event,
      // in go everyone else's automatic adds.
      await unwantEverywhere(db, proposalId, profileId);
      syncCalendarsLater(proposalId);
      checkRulesLater(proposalId);
    }
  };

  switch (action) {
    case "list": {
      // Votes past their deadline are decided as soon as anyone in them looks.
      const { data: decided, error } = await db.rpc("decide_due_votes", {
        p_profile_id: profileId,
      });
      if (error) throw error;
      for (const proposalId of (decided ?? []) as string[]) syncCalendarsLater(proposalId);
      return await list();
    }

    case "suggest": {
      const groupId = requireString(body, "groupId");
      const title = cleanEventTitle(body.title);
      if (!title) throw new HttpError(400, "Give the event a name.");
      if (!isEventSettings(body.settings)) {
        throw new HttpError(400, "Those event settings aren't valid.");
      }
      const details = eventDetails(body);
      refuseBlockedWords(title, details.place, details.note);

      // The dates of a vote (#74); a single `date`, as the site suggested before
      // #74, is turned away. Everyone, the suggester included,
      // answers them; nothing is scheduled until then. On a phone the
      // suggester's answers come with the dates (#101).
      const dates = parseCandidateDates(body.dates);
      if (!dates) throw new HttpError(400, "Those dates aren't valid any more. Search again.");
      // How long everyone has to answer (#99, #179): none, or 1 to 7 days.
      const answerBy = voteAnswerBy(body.answerDays, Date.now());
      if (answerBy === undefined) throw new HttpError(400, "Choose 1 to 7 days to answer in.");
      await requireMember(db, groupId, profileId);
      const members = await invitedMembers(db, groupId, profileId, body.settings);
      const { data: proposalId, error } = await db.rpc("suggest_vote_event", {
        p_group_id: groupId,
        p_created_by: profileId,
        p_title: title,
        p_settings: body.settings,
        p_dates: dates,
        p_answer_by: answerBy,
        p_place: details.place,
        p_note: details.note,
        p_members: members,
      });
      if (error?.code === "23514") throw new HttpError(400, error.message);
      if (error) throw error;
      // What the event is likely to cause (#113), as the scheduler fetched
      // it: kept with the event for everyone's own warnings. Never worth
      // failing the suggestion over.
      const impact = body.impact === undefined ? null : cleanProfile(body.impact);
      if (impact) {
        const { error: impactError } = await db
          .from("event_proposals")
          .update({ impact })
          .eq("id", proposalId as string);
        if (impactError) console.error("events: couldn't store the event's profile", impactError);
      }
      // How well each date suits the group by their important events (#119),
      // kept with it so everyone sees the same number. Never worth failing
      // the suggestion over either.
      try {
        await storeMatchScores(
          db,
          groupId,
          proposalId as string,
          members ?? (await groupMemberIds(db, groupId)),
          impact,
          body.settings,
          { by: profileId, plan: readPlan({ title, ...details, settings: body.settings }) },
        );
      } catch (scoreError) {
        console.error("events: couldn't score the vote's dates", scoreError);
      }
      // With the suggester's answers (#101) it may be settled already: a
      // vote only they had to answer goes straight into calendars.
      if (dates.some((d) => d.answer)) syncCalendarsLater(proposalId as string);
      return { createdId: proposalId as string, ...(await list()) };
    }

    // How well each of these dates would suit the group by the members'
    // important events (#119): one score per date, in order, never whose
    // facts cost what. The scheduler asks before it picks a vote's dates.
    case "rank-dates": {
      const groupId = requireString(body, "groupId");
      if (!isEventSettings(body.settings)) {
        throw new HttpError(400, "Those event settings aren't valid.");
      }
      if (!Array.isArray(body.dates) || body.dates.length > MAX_RANKED_DATES) {
        throw new HttpError(400, "Those dates aren't valid any more. Search again.");
      }
      const dates = body.dates.map((d) => parseEventDate(d));
      if (dates.some((d) => d === null)) {
        throw new HttpError(400, "Those dates aren't valid any more. Search again.");
      }
      await requireMember(db, groupId, profileId);
      const members =
        (await invitedMembers(db, groupId, profileId, body.settings)) ??
        (await groupMemberIds(db, groupId));
      const profile = body.profile == null ? null : cleanProfile(body.profile);
      return await scoreDates(db, {
        groupId,
        members,
        profile,
        single: (body.settings as { kind?: string }).kind === "single",
        dates: dates as { start: string; end: string }[],
        made: { by: profileId, plan: readPlan(body.plan) },
      });
    }

    case "answer": {
      // One date of a vote: accepted (can), maybe (can, rather not), declined.
      const proposalId = requireString(body, "proposalId");
      const dateId = requireString(body, "dateId");
      const response = body.response;
      if (response !== "accepted" && response !== "maybe" && response !== "declined") {
        throw new HttpError(400, "response must be accepted, maybe or declined");
      }
      if (await isBlind(proposalId)) {
        if (response === "declined") await leave(proposalId);
        return { outcome: "scheduled", ...(await list()) };
      }
      const { data: outcome, error } = await db.rpc("respond_to_vote", {
        p_proposal_id: proposalId,
        p_date_id: dateId,
        p_profile_id: profileId,
        p_response: response,
      });
      if (error) throw error;
      if (outcome === "not_found") throw new HttpError(404, "That event no longer exists.");
      if (outcome === "not_invited") {
        throw new HttpError(403, "You weren't asked about that event.");
      }
      if (outcome === "not_vote" || outcome === "closed") {
        throw new HttpError(409, "That event is no longer waiting for answers.");
      }
      if (outcome === "past") throw new HttpError(409, "That date has already begun.");
      // The answer that decides it puts it into calendars; one that moves a
      // decided date ("moved", or "undecided" after a move) takes the old
      // entries out and, once decided again, puts the new date in.
      if (outcome === "scheduled" || outcome === "moved" || outcome === "undecided") {
        syncCalendarsLater(proposalId);
      }
      checkRulesLater(proposalId);
      // A no in the middle of an all-day event we couldn't tell about (#310) answers for
      // the rest of it. The answer is saved: a failure here only means we ask again.
      const { error: learnErr } = await db.rpc("learn_from_vote", {
        p_profile_id: profileId,
        p_date_id: dateId,
        p_response: response,
      });
      if (learnErr) console.error("events: learning from an answer failed", learnErr);
      return { outcome, ...(await list()) };
    }

    case "reason": {
      // Why you can't (#66): a kind and maybe a line, for the suggester alone.
      const proposalId = requireString(body, "proposalId");
      const reason = cleanReason(body);
      if (!reason) throw new HttpError(400, "Pick a reason, or write a short one.");
      refuseBlockedWords(reason.line);
      await saveReason(db, proposalId, profileId, reason);
      return await list();
    }

    // Yes or no to a question in a rule of your own, for one date (#296); null takes it back.
    case "rule-answer": {
      if (typeof body.yes !== "boolean" && body.yes !== null) {
        throw new HttpError(400, "yes must be true, false or null");
      }
      const dateId = requireString(body, "dateId");
      await answerRule(db, profileId, dateId, requireString(body, "question"), body.yes);
      return await list();
    }

    case "reason-remove": {
      await removeReason(db, requireString(body, "proposalId"), profileId);
      return await list();
    }

    case "choose": {
      // The suggester picks a vote's date: when every date has a decline, or
      // without waiting for the last answers.
      const proposalId = requireString(body, "proposalId");
      const dateId = requireString(body, "dateId");
      const { data: outcome, error } = await db.rpc("choose_vote_date", {
        p_proposal_id: proposalId,
        p_date_id: dateId,
        p_profile_id: profileId,
      });
      if (error) throw error;
      if (outcome === "not_found") throw new HttpError(404, "That event no longer exists.");
      if (outcome === "not_creator") {
        throw new HttpError(403, "Only the person who suggested this event can choose its date.");
      }
      if (outcome === "not_vote" || outcome === "closed") {
        throw new HttpError(409, "That event is no longer waiting for answers.");
      }
      if (outcome === "past") throw new HttpError(409, "That date has already begun.");
      syncCalendarsLater(proposalId);
      return await list();
    }

    case "deadline":
    case "settle": {
      // The suggester gives an open vote a deadline, moves it or takes it
      // away (deadline, #179), or settles it now with the answers so far
      // (settle: its deadline becomes now, and decide_vote does the rest).
      const proposalId = requireString(body, "proposalId");
      const answerBy =
        action === "settle"
          ? new Date().toISOString()
          : body.answerDays === undefined
            ? undefined
            : voteAnswerBy(body.answerDays, Date.now());
      if (answerBy === undefined) throw new HttpError(400, "Choose 1 to 7 days to answer in.");
      const { data: proposal, error } = await db
        .from("event_proposals")
        .select("status, mode")
        .eq("id", proposalId)
        .maybeSingle();
      if (error) throw error;
      if (!proposal) throw new HttpError(404, "That event no longer exists.");
      if (!(await mayRun(proposalId))) {
        throw new HttpError(
          403,
          "Only the person who suggested this event can change its deadline.",
        );
      }
      if (proposal.mode !== "vote" || proposal.status !== "pending") {
        throw new HttpError(409, "That event is no longer waiting for answers.");
      }
      // A new deadline gets its own reminder a day before.
      const { error: updErr } = await db
        .from("event_proposals")
        .update({
          answer_by: answerBy,
          deadline_pushed_at: null,
          updated_at: new Date().toISOString(),
        })
        .eq("id", proposalId)
        .eq("status", "pending");
      if (updErr) throw updErr;
      if (action === "settle") {
        const { data: outcome, error: decideErr } = await db.rpc("decide_vote", {
          p_proposal_id: proposalId,
          p_force: false,
        });
        if (decideErr) throw decideErr;
        if (outcome === "scheduled") syncCalendarsLater(proposalId);
      }
      return await list();
    }

    case "edit": {
      // Whoever runs it changes the place and the note (#84, #340); empty clears one.
      // Entries already in people's calendars are rewritten with them.
      const proposalId = requireString(body, "proposalId");
      const details = eventDetails(body);
      const title = cleanEventTitle(body.title);
      refuseBlockedWords(title, details.place, details.note);
      if (await isBlind(proposalId)) {
        const { data: edited, error: editErr } = await db.rpc("edit_blind_event", {
          p_proposal_id: proposalId,
          p_profile_id: profileId,
          p_title: title,
          p_place: details.place,
          p_note: details.note,
        });
        if (editErr) throw editErr;
        if (edited === "not_found") throw new HttpError(404, "That event no longer exists.");
        if (edited === "not_invited") {
          throw new HttpError(403, "You weren't asked about that event.");
        }
        if (edited === "closed") throw new HttpError(409, "That event has been cancelled.");
        syncCalendarsLater(proposalId);
        return await list();
      }
      const { data: outcome, error } = await db.rpc("edit_event_details", {
        p_proposal_id: proposalId,
        p_profile_id: profileId,
        p_place: details.place,
        p_note: details.note,
      });
      if (error) throw error;
      if (outcome === "not_found") throw new HttpError(404, "That event no longer exists.");
      if (outcome === "not_creator") {
        throw new HttpError(403, "Only the person who suggested this event can change it.");
      }
      if (outcome === "closed") throw new HttpError(409, "That event has been cancelled.");
      syncCalendarsLater(proposalId);
      return await list();
    }

    case "cancel": {
      const proposalId = requireString(body, "proposalId");
      // Only the person who suggested it can call it off, or those left once they are
      // gone (#339); everyone else answers it instead.
      const { data: outcome, error } = await db.rpc("cancel_event", {
        p_proposal_id: proposalId,
        p_profile_id: profileId,
      });
      if (error) throw error;
      if (outcome === "not_found") throw new HttpError(404, "That event no longer exists.");
      if (outcome === "not_creator") {
        throw new HttpError(403, "Only the person who suggested this event can cancel it.");
      }
      if (outcome === "cancelled") {
        // Out of every calendar Casy put it in.
        await unwantEverywhere(db, proposalId);
        syncCalendarsLater(proposalId);
      }
      return await list();
    }

    case "remind": {
      // The suggester reminds those who haven't answered an open vote, by a
      // push notification, at most once a day (remind_vote does it all).
      const proposalId = requireString(body, "proposalId");
      const { data: reminded, error } = await db.rpc("remind_vote", {
        p_proposal_id: proposalId,
        p_by: profileId,
      });
      if (error) {
        if (error.code === "P0002") throw new HttpError(404, "That event no longer exists.");
        if (error.code === "42501") {
          throw new HttpError(403, "Only the person who suggested this event can send a reminder.");
        }
        if (error.code === "55000") {
          throw new HttpError(409, "That event is no longer waiting for answers.");
        }
        if (error.code === "55P03") {
          throw new HttpError(429, "You have already sent a reminder today.");
        }
        throw error;
      }
      // Those it couldn't reach (#339), for the vote's link in the group's chat instead.
      const { data: missed, error: missedErr } = await db.rpc("voters_unreached", {
        p_proposal_id: proposalId,
        p_by: profileId,
      });
      if (missedErr) throw missedErr;
      return {
        reminded: reminded as number,
        unreached: (missed ?? []) as string[],
        events: (await list()).events,
      };
    }

    // New dates for an open vote (#240), or one whose dates have all passed (#339),
    // searched on the phone with everyone's calendars, the members added among them.
    // Anyone in the group may: a group is trusted, and the warning before it says
    // everyone answers again.
    case "search-again": {
      const proposalId = requireString(body, "proposalId");
      if (!isEventSettings(body.settings)) {
        throw new HttpError(400, "Those event settings aren't valid.");
      }
      const dates = parseCandidateDates(body.dates);
      if (!dates || dates.some((d) => d.answer)) {
        throw new HttpError(400, "Those dates aren't valid any more. Search again.");
      }
      const add = parseMemberIds(body.add);
      if (!add) throw new HttpError(400, "Everyone added must be in the group.");

      const { data: proposal, error: readErr } = await db
        .from("event_proposals")
        .select("group_id, impact, created_by, title, place, note")
        .eq("id", proposalId)
        .maybeSingle();
      if (readErr) throw readErr;
      if (!proposal) throw new HttpError(404, "That event no longer exists.");
      const { data: invited, error: invitedErr } = await db
        .from("event_invitees")
        .select("profile_id")
        .eq("proposal_id", proposalId);
      if (invitedErr) throw invitedErr;
      const everyone = [
        ...new Set([...(invited ?? []).map((i) => i.profile_id as string), ...add]),
      ];
      const groupIds = await groupMemberIds(db, proposal.group_id as string);
      const settings = settingsFor(body.settings, everyone, groupIds);

      const { data: outcome, error } = await db.rpc("search_vote_again", {
        p_proposal_id: proposalId,
        p_by: profileId,
        p_add: add,
        p_settings: settings,
        p_dates: dates,
      });
      if (error) throw error;
      if (outcome === "not_found") throw new HttpError(404, "That event no longer exists.");
      if (outcome === "not_member") {
        throw new HttpError(403, "Only people in the group can search this vote again.");
      }
      if (outcome === "closed")
        throw new HttpError(409, "Only an open vote can be searched again.");
      if (outcome === "outsider") throw new HttpError(400, "Everyone added must be in the group.");
      // The new dates' scores (#119), as when it was suggested; never worth failing over.
      try {
        await storeMatchScores(
          db,
          proposal.group_id as string,
          proposalId,
          everyone,
          proposal.impact ? cleanProfile(proposal.impact) : null,
          settings,
          {
            by: (proposal.created_by as string | null) ?? profileId,
            plan: readPlan({ ...proposal, settings }),
          },
        );
      } catch (scoreError) {
        console.error("events: couldn't score the vote's new dates", scoreError);
      }
      return await list();
    }

    // Members of the group who aren't on an event whose date is set (#342): asked whether
    // they come, by anyone who is on it. They are no part of it until they say yes.
    case "ask-in": {
      const members = parseMemberIds(body.members);
      if (!members?.length) throw new HttpError(400, "Everyone added must be in the group.");
      const { data: outcome, error } = await db.rpc("ask_into_event", {
        p_proposal_id: requireString(body, "proposalId"),
        p_by: profileId,
        p_members: members,
      });
      if (error) throw error;
      if (outcome === "not_found") throw new HttpError(404, "That event no longer exists.");
      if (outcome === "not_invited") {
        throw new HttpError(403, "You weren't asked about that event.");
      }
      if (outcome === "closed") throw new HttpError(409, "That event is no longer going ahead.");
      if (outcome === "outsider") throw new HttpError(400, "Everyone added must be in the group.");
      return await list();
    }

    // The events you are asked to (#342), and your answer to one: a yes makes it yours, into
    // your calendar as everyone else's; a no moves nothing.
    case "asks":
      return { asks: await listAsks(db, profileId, lang) };
    case "ask-answer": {
      const proposalId = requireString(body, "proposalId");
      if (typeof body.yes !== "boolean") throw new HttpError(400, "yes must be true or false");
      const { data: outcome, error } = await db.rpc("answer_event_ask", {
        p_proposal_id: proposalId,
        p_profile_id: profileId,
        p_yes: body.yes,
      });
      if (error) throw error;
      if (outcome === "gone") throw new HttpError(409, "That event is no longer going ahead.");
      if (outcome === "joined") {
        syncCalendarsLater(proposalId);
        checkRulesLater(proposalId);
      }
      return { asks: await listAsks(db, profileId, lang) };
    }

    // "Jeg kommer stadig" (#343): what is new in your calendar at the same time is fine.
    case "clash-keep": {
      const event = await one(requireString(body, "proposalId"));
      if (event.currentDate) {
        const { error } = await db
          .from("event_clashes")
          .update({ kept_at: new Date().toISOString() })
          .eq("date_id", event.currentDate.id)
          .eq("profile_id", profileId);
        if (error) throw error;
      }
      return await list();
    }

    case "leave": {
      await leave(requireString(body, "proposalId"));
      return await list();
    }

    case "add-to-calendar": {
      // `calendarId`: a calendar picked for this event alone (#338); without it, the primary one.
      const proposalId = requireString(body, "proposalId");
      const calendarId = body.calendarId == null ? null : readUuid(body.calendarId);
      if (body.calendarId != null && !calendarId) throw new HttpError(404, "Calendar not found");
      const event = await one(proposalId);
      if (
        event.status !== "scheduled" ||
        !event.currentDate ||
        Date.parse(seriesEnd(event)) <= Date.now()
      ) {
        throw new HttpError(409, "Only upcoming events everyone has accepted can be added.");
      }
      if (calendarId) await requireWritableCalendar(db, profileId, calendarId);
      if ((await wantInCalendar(db, proposalId, profileId, calendarId)) === "no_primary") {
        throw new HttpError(409, "Choose a primary calendar first.");
      }
      // Waited for, unlike the automatic adds: the button says how it went.
      // A phone calendar can't be waited for: the app adds it when it runs.
      await processWrites(db, encryptionKeyFromEnv(), { proposalId, profileId });
      const { events } = await list();
      const mine = events.find((e) => e.id === proposalId)?.myCalendar;
      if (mine?.state === "adding" && !mine.onPhone) {
        throw new HttpError(
          502,
          mine.error ?? "Couldn't reach Apple Calendar. We'll try again within the hour.",
          { events },
        );
      }
      return { events };
    }

    case "ics": {
      // The same entry as a file, for adding by hand.
      const event = await one(requireString(body, "proposalId"));
      if (event.status !== "scheduled" || !event.currentDate) {
        throw new HttpError(409, "Only upcoming events everyone has accepted can be added.");
      }
      const ics = buildEventIcs(
        {
          id: event.id,
          title: event.title,
          place: event.place,
          note: event.note,
          groupName: event.group.name,
          others: event.invitees.filter((i) => !i.isYou).map((i) => i.name),
          kind: event.settings?.kind ?? "single",
          start: event.currentDate.start,
          end: event.currentDate.end,
          // Weekly (#94): repeating to its last rolling week, without the weeks off.
          ...(event.settings?.repeat
            ? {
                repeat: {
                  until: seriesUntil(event),
                  zone: event.settings.timeZone,
                  rule: ruleOf(event.settings.repeat),
                  off: (event.seriesWeeks ?? []).filter((w) => w.cancelled).map((w) => w.start),
                },
              }
            : {}),
        },
        langOf(req),
      );
      return { filename: eventResourceName(event.id), ics };
    }

    default:
      throw new HttpError(400, `Unknown action "${action}"`);
  }
});

/** A listed event's date, and whether it repeats weekly (#94). */
interface Dated {
  currentDate: { start: string; end: string } | null;
  settings?: { repeat?: unknown; timeZone?: string } | null;
}

/** A weekly event's rolling weeks (#94), from its first date. */
function weeksOf(e: Dated) {
  return seriesTimes(
    Date.parse(e.currentDate!.start),
    Date.parse(e.currentDate!.end),
    Date.now(),
    e.settings?.timeZone,
    ruleOf(e.settings?.repeat),
  );
}

/** When an event is over: its end, or a weekly one's last rolling week's (#94). */
function seriesEnd(e: Dated): string {
  if (!e.settings?.repeat) return e.currentDate!.end;
  const weeks = weeksOf(e);
  return new Date(weeks[weeks.length - 1].end).toISOString();
}

/** A weekly event's last rolling week's start (#94), where its repeating entry ends. */
function seriesUntil(e: Dated): string {
  const weeks = weeksOf(e);
  return new Date(weeks[weeks.length - 1].start).toISOString();
}
