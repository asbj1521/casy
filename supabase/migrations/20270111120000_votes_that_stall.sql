-- Votes that got stuck (#339).
--
-- 1. A vote whose suggester is gone (they left the group, deleted their account or are no
--    longer on it) waited for somebody who would never come. `events_without_host` says
--    which those are, and `may_run_event` lets anyone still on one do what the suggester
--    could: choose its date, settle it, change its deadline, remind and call it off. A blind
--    date never had a suggester and keeps its own rules.
-- 2. Being asked to choose a date reached only votes with a deadline, and only the
--    suggester. Now it is every vote where all have answered and no date can win, and those
--    left when the suggester is gone.
-- 3. "Påmind" counts only those a notification could reach, isn't used up when it reached
--    nobody, and `voters_unreached` says who it couldn't reach.
-- 4. A vote whose dates have all passed ('no_date') can be searched again: it opens with the
--    new dates. A deadline already passed goes, or the first new date would win at once with
--    nobody asked.
--
-- Fails rather than guesses: what this builds on must be there. Safe to run twice.

do $$
begin
  if to_regprocedure('public.push_enqueue(uuid, text, text, uuid, uuid, text)') is null
    or to_regprocedure('public.push_recent_answerer(uuid)') is null
    or to_regprocedure('public.decide_vote(uuid, boolean)') is null
    or to_regprocedure('public.remind_vote(uuid, uuid)') is null
    or to_regprocedure('public.choose_vote_date(uuid, uuid, uuid)') is null
    or to_regprocedure('public.search_vote_again(uuid, uuid, uuid[], jsonb, jsonb)') is null then
    raise exception 'votes_that_stall: apply the earlier vote and notification migrations first';
  end if;
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'event_proposals' and column_name = 'blind_id'
  ) then
    raise exception 'votes_that_stall: apply blind_dates first';
  end if;
end;
$$;

-- When those left were asked to choose, apart from when the suggester was (choose_pushed_at):
-- a suggester can be asked first and leave after.
alter table event_proposals add column if not exists left_choose_pushed_at timestamptz;

-- Which of these events have lost whoever suggested them.
create or replace function events_without_host(p_ids uuid[])
returns setof uuid
language sql
stable
security definer
set search_path = public
as $$
  select p.id
  from event_proposals p
  where p.id = any (p_ids)
    and p.blind_id is null
    and (
      p.created_by is null
      or not exists (
        select 1 from group_members m where m.group_id = p.group_id and m.profile_id = p.created_by
      )
      or not exists (
        select 1 from event_invitees i where i.proposal_id = p.id and i.profile_id = p.created_by
      )
    );
$$;

-- Who may do what the suggester can: they themselves, or, once they are gone, anyone still
-- on the event and in its group.
create or replace function may_run_event(p_proposal_id uuid, p_profile_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from event_proposals p
    where p.id = p_proposal_id
      and (
        p.created_by = p_profile_id
        or (
          exists (select 1 from events_without_host(array[p.id]))
          and exists (
            select 1 from event_invitees i where i.proposal_id = p.id and i.profile_id = p_profile_id
          )
          and exists (
            select 1 from group_members m where m.group_id = p.group_id and m.profile_id = p_profile_id
          )
        )
      )
  );
$$;

-- As in swipe_dates, but for whoever may run it.
create or replace function choose_vote_date(
  p_proposal_id uuid,
  p_date_id uuid,
  p_profile_id uuid
)
returns text
language plpgsql
set search_path = public
as $$
declare
  v_status text;
  v_mode text;
  v_starts timestamptz;
begin
  select status, mode into v_status, v_mode
  from event_proposals where id = p_proposal_id for update;
  if not found then
    return 'not_found';
  end if;
  if v_mode <> 'vote' then
    return 'not_vote';
  end if;
  if not may_run_event(p_proposal_id, p_profile_id) then
    return 'not_creator';
  end if;
  if v_status <> 'pending' then
    return 'closed';
  end if;
  select starts_at into v_starts
  from event_proposal_dates where id = p_date_id and proposal_id = p_proposal_id;
  if not found then
    return 'not_found';
  end if;
  if v_starts <= now() then
    return 'past';
  end if;

  update event_proposal_dates set chosen_at = now() where id = p_date_id;
  delete from event_invitees i
  where i.proposal_id = p_proposal_id
    and i.profile_id <> p_profile_id
    and exists (
      select 1 from event_responses r
      where r.date_id = p_date_id and r.profile_id = i.profile_id and r.response = 'declined'
    );
  update event_proposals set status = 'scheduled', updated_at = now() where id = p_proposal_id;
  return 'scheduled';
end;
$$;

-- Calling an event off: 'cancelled', 'already', 'not_found' or 'not_creator'. Who did it is
-- told to the notification below for this transaction only, and kept nowhere.
create or replace function cancel_event(p_proposal_id uuid, p_profile_id uuid)
returns text
language plpgsql
set search_path = public
as $$
declare
  v_status text;
begin
  select status into v_status from event_proposals where id = p_proposal_id for update;
  if not found then
    return 'not_found';
  end if;
  if not may_run_event(p_proposal_id, p_profile_id) then
    return 'not_creator';
  end if;
  if v_status = 'cancelled' then
    return 'already';
  end if;
  perform set_config('casy.cancelled_by', p_profile_id::text, true);
  update event_proposals set status = 'cancelled', updated_at = now() where id = p_proposal_id;
  return 'cancelled';
end;
$$;

-- As in push_notifications; only "cancelled" differs: it names whoever called it off, who
-- is no longer always the suggester.
create or replace function push_on_proposal_status()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_who record;
  v_answerer uuid;
  v_by uuid;
begin
  if new.status = old.status or new.mode is distinct from 'vote' then return new; end if;
  v_answerer := push_recent_answerer(new.id);

  if new.status = 'scheduled' then
    -- Reopened and decided again in one go: one notification, "moved".
    if exists (
      select 1 from push_queue where proposal_id = new.id and topic = 'reopened' and txid = txid_current()
    ) then
      update push_queue set topic = 'moved'
      where proposal_id = new.id and topic = 'reopened' and txid = txid_current();
      return new;
    end if;
    for v_who in
      select profile_id from event_invitees
      where proposal_id = new.id and profile_id is distinct from v_answerer
    loop
      perform push_enqueue(v_who.profile_id, 'vote_decided', 'decided', new.id, null, null);
    end loop;
  elsif new.status = 'no_date' then
    for v_who in select profile_id from event_invitees where proposal_id = new.id loop
      perform push_enqueue(v_who.profile_id, 'vote_decided', 'no_date', new.id, null, null);
    end loop;
  elsif new.status = 'pending' and old.status = 'scheduled' then
    for v_who in
      select profile_id from event_invitees
      where proposal_id = new.id and profile_id is distinct from v_answerer
    loop
      perform push_enqueue(v_who.profile_id, 'event_changed', 'reopened', new.id, null, null);
    end loop;
  elsif new.status = 'cancelled' then
    v_by := coalesce(nullif(current_setting('casy.cancelled_by', true), '')::uuid, new.created_by);
    for v_who in
      select profile_id from event_invitees
      where proposal_id = new.id and profile_id is distinct from v_by
    loop
      perform push_enqueue(
        v_who.profile_id, 'event_changed', 'cancelled', new.id, null,
        (select display_name from profiles where id = v_by)
      );
    end loop;
  end if;
  return new;
exception when others then
  raise warning 'push_on_proposal_status failed: %', sqlerrm;
  return new;
end;
$$;

-- As in push_notifications; the first loop now takes every open vote with a date to come,
-- as most have no deadline (#179), and asks those left when the suggester is gone.
create or replace function push_sweep()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_vote record;
  v_who record;
  v_outcome text;
begin
  for v_vote in
    select p.id, p.created_by, p.choose_pushed_at, p.left_choose_pushed_at
    from event_proposals p
    where p.mode = 'vote' and p.status = 'pending'
      and (
        p.answer_by <= now()
        or exists (
          select 1 from event_proposal_dates d where d.proposal_id = p.id and d.starts_at > now()
        )
      )
  loop
    begin
      v_outcome := decide_vote(v_vote.id, false);
      if v_outcome = 'undecided' then
        if exists (select 1 from events_without_host(array[v_vote.id])) then
          if v_vote.left_choose_pushed_at is null then
            update event_proposals set left_choose_pushed_at = now() where id = v_vote.id;
            for v_who in select profile_id from event_invitees where proposal_id = v_vote.id loop
              perform push_enqueue(v_who.profile_id, 'vote_decided', 'choose', v_vote.id, null, null);
            end loop;
          end if;
        elsif v_vote.choose_pushed_at is null then
          update event_proposals set choose_pushed_at = now() where id = v_vote.id;
          perform push_enqueue(v_vote.created_by, 'vote_decided', 'choose', v_vote.id, null, null);
        end if;
      end if;
    exception when others then
      raise warning 'push_sweep could not decide %: %', v_vote.id, sqlerrm;
    end;
  end loop;

  for v_vote in
    update event_proposals set deadline_pushed_at = now()
    where mode = 'vote' and status = 'pending' and deadline_pushed_at is null
      and answer_by > now() and answer_by <= now() + interval '24 hours'
    returning id
  loop
    for v_who in
      select i.profile_id
      from event_invitees i
      where i.proposal_id = v_vote.id
        and exists (
          select 1 from event_proposal_dates d
          where d.proposal_id = v_vote.id and d.starts_at > now()
            and not exists (
              select 1 from event_responses r where r.date_id = d.id and r.profile_id = i.profile_id
            )
        )
    loop
      perform push_enqueue(v_who.profile_id, 'deadline_near', 'deadline', v_vote.id, null, null);
    end loop;
  end loop;

  -- Nothing waits longer than a day: a notification that old is no use.
  delete from push_queue where created_at < now() - interval '1 day';
end;
$$;

-- Everyone a vote still waits for, but not `p_but` and not those whose answer decides
-- nothing (optional, #89), and whether a reminder reaches them: a phone with notifications,
-- and that kind not switched off (push_enqueue's own two rules).
create or replace function voters_owing(p_proposal_id uuid, p_but uuid)
returns table (profile_id uuid, reachable boolean)
language sql
stable
security definer
set search_path = public
as $$
  select
    i.profile_id,
    exists (select 1 from push_devices v where v.profile_id = i.profile_id)
      and not exists (
        select 1 from push_settings s
        where s.profile_id = i.profile_id and 'deadline_near' = any (s.off)
      )
  from event_invitees i
  join event_proposals p on p.id = i.proposal_id
  where i.proposal_id = p_proposal_id
    and i.profile_id <> p_but
    and not (coalesce(p.settings -> 'people' -> 'optional', '[]'::jsonb) ? i.profile_id::text)
    and exists (
      select 1 from event_proposal_dates d
      where d.proposal_id = p_proposal_id and d.starts_at > now()
        and not exists (
          select 1 from event_responses r where r.date_id = d.id and r.profile_id = i.profile_id
        )
    );
$$;

-- Who "Påmind" can't reach, for the events function to name.
create or replace function voters_unreached(p_proposal_id uuid, p_by uuid)
returns setof uuid
language sql
stable
security definer
set search_path = public
as $$
  select o.profile_id from voters_owing(p_proposal_id, p_by) o where not o.reachable;
$$;

-- As in remind_voters, for whoever may run the vote: answers how many a notification went
-- to, and stamps the day only when that is anyone.
create or replace function remind_vote(p_proposal_id uuid, p_by uuid)
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  v_status text;
  v_mode text;
  v_reminded_at timestamptz;
  v_name text;
  v_who record;
  v_count int := 0;
begin
  -- Held until the end, so two presses can't both remind.
  select status, mode, reminded_at into v_status, v_mode, v_reminded_at
  from event_proposals where id = p_proposal_id for update;
  if not found then
    raise exception 'remind: no such event' using errcode = 'P0002';
  end if;
  if not may_run_event(p_proposal_id, p_by) then
    raise exception 'remind: not the suggester' using errcode = '42501';
  end if;
  if v_mode <> 'vote' or v_status <> 'pending' then
    raise exception 'remind: not waiting for answers' using errcode = '55000';
  end if;
  if v_reminded_at > now() - interval '1 day' then
    raise exception 'remind: already today' using errcode = '55P03';
  end if;

  select display_name into v_name from profiles where id = p_by;
  for v_who in select o.profile_id from voters_owing(p_proposal_id, p_by) o where o.reachable loop
    perform push_enqueue(v_who.profile_id, 'deadline_near', 'reminder', p_proposal_id, null, v_name);
    v_count := v_count + 1;
  end loop;
  if v_count > 0 then
    update event_proposals set reminded_at = now() where id = p_proposal_id;
  end if;
  return v_count;
end;
$$;

-- As in search_vote_again, but a vote with no date left ('no_date') opens again too.
create or replace function search_vote_again(
  p_proposal_id uuid,
  p_by uuid,
  p_add uuid[],
  p_settings jsonb,
  p_dates jsonb
)
returns text
language plpgsql
set search_path = public
as $$
declare
  v_group uuid;
  v_status text;
  v_mode text;
  v_name text;
  v_who record;
begin
  if jsonb_typeof(p_dates) is distinct from 'array' or jsonb_array_length(p_dates) = 0 then
    raise exception 'A vote needs at least one date';
  end if;

  -- Held until the end, so two people searching at once don't mix their dates.
  select group_id, status, mode into v_group, v_status, v_mode
  from event_proposals where id = p_proposal_id
  for update;
  if v_group is null then return 'not_found'; end if;
  if not exists (
    select 1 from group_members where group_id = v_group and profile_id = p_by
  ) then
    return 'not_member';
  end if;
  if v_status not in ('pending', 'no_date') or v_mode is distinct from 'vote' then
    return 'closed';
  end if;
  if exists (
    select 1 from unnest(coalesce(p_add, '{}'::uuid[])) a
    where not exists (select 1 from group_members where group_id = v_group and profile_id = a)
  ) then
    return 'outsider';
  end if;

  -- A date offered again unchanged keeps its answers; the others go, answers with them.
  delete from event_proposal_dates d
  where d.proposal_id = p_proposal_id
    and not exists (
      select 1 from jsonb_array_elements(p_dates) e
      where (e ->> 'start')::timestamptz = d.starts_at
        and (e ->> 'end')::timestamptz = d.ends_at
    );
  insert into event_proposal_dates (proposal_id, starts_at, ends_at)
  select p_proposal_id, (e ->> 'start')::timestamptz, (e ->> 'end')::timestamptz
  from jsonb_array_elements(p_dates) e
  where not exists (
    select 1 from event_proposal_dates d
    where d.proposal_id = p_proposal_id
      and d.starts_at = (e ->> 'start')::timestamptz
      and d.ends_at = (e ->> 'end')::timestamptz
  );

  -- Open, with a deadline only if it is still ahead, and choosing asked for afresh.
  update event_proposals
  set settings = p_settings,
      status = 'pending',
      answer_by = case when answer_by > now() then answer_by end,
      choose_pushed_at = null,
      left_choose_pushed_at = null,
      updated_at = now()
  where id = p_proposal_id;

  -- Told before the new people come in, so only those already asked hear of
  -- new dates; the new people get the invitation instead.
  select display_name into v_name from profiles where id = p_by;
  for v_who in
    select profile_id from event_invitees
    where proposal_id = p_proposal_id and profile_id is distinct from p_by
  loop
    perform push_enqueue(v_who.profile_id, 'event_changed', 'new_dates', p_proposal_id, null, v_name);
  end loop;

  insert into event_invitees (proposal_id, profile_id)
  select p_proposal_id, a from unnest(coalesce(p_add, '{}'::uuid[])) a
  on conflict do nothing;

  return 'searched';
end;
$$;

-- Service role only, like every other function here.
revoke execute on function events_without_host(uuid[]) from public, anon, authenticated;
revoke execute on function may_run_event(uuid, uuid) from public, anon, authenticated;
revoke execute on function choose_vote_date(uuid, uuid, uuid) from public, anon, authenticated;
revoke execute on function cancel_event(uuid, uuid) from public, anon, authenticated;
revoke execute on function push_on_proposal_status() from public, anon, authenticated;
revoke execute on function push_sweep() from public, anon, authenticated;
revoke execute on function voters_owing(uuid, uuid) from public, anon, authenticated;
revoke execute on function voters_unreached(uuid, uuid) from public, anon, authenticated;
revoke execute on function remind_vote(uuid, uuid) from public, anon, authenticated;
revoke execute on function search_vote_again(uuid, uuid, uuid[], jsonb, jsonb)
  from public, anon, authenticated;
grant execute on function events_without_host(uuid[]) to service_role;
grant execute on function may_run_event(uuid, uuid) to service_role;
grant execute on function choose_vote_date(uuid, uuid, uuid) to service_role;
grant execute on function cancel_event(uuid, uuid) to service_role;
grant execute on function voters_unreached(uuid, uuid) to service_role;
grant execute on function remind_vote(uuid, uuid) to service_role;
grant execute on function search_vote_again(uuid, uuid, uuid[], jsonb, jsonb) to service_role;
