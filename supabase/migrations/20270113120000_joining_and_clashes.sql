-- Two things around an event whose date is set.
--
-- #342: someone in the group who isn't on it can be asked whether they come. Until they
-- say yes they are no part of it: not invited, not busy, nothing in their calendar, so an
-- ask is a table of its own. With a yes they come as an optional member: if they can't
-- after all, only they are off it, and the date never moves (respond_to_vote).
--
-- #343: something new in somebody's calendar at the same time as an event they are going
-- to. What was there when the date was set is remembered without a word, as people say yes
-- in spite of a clash; what comes later is told once, to them alone.
--
-- Safe to run twice.

do $$
begin
  if to_regclass('public.blind_dates') is null
    or to_regprocedure('event_optional(jsonb)') is null
    or to_regprocedure('push_enqueue(uuid, text, text, uuid, uuid, text)') is null
    or to_regprocedure('group_people(uuid)') is null
    or to_regprocedure('may_run_event(uuid, uuid)') is null then
    raise exception 'A function or table this builds on is missing: apply the earlier migrations first';
  end if;
end $$;

-- #342 ------------------------------------------------------------------------

create table if not exists event_asks (
  -- About one date: should it fall through, the question goes with it, and they can be
  -- asked again about the next.
  date_id uuid not null references event_proposal_dates (id) on delete cascade,
  profile_id uuid not null references auth.users (id) on delete cascade,
  asked_by uuid references auth.users (id) on delete set null,
  asked_at timestamptz not null default now(),
  -- They said no: not asked again about this date.
  declined_at timestamptz,
  primary key (date_id, profile_id)
);
create index if not exists event_asks_profile_id_idx on event_asks (profile_id);
alter table event_asks enable row level security;
revoke all on event_asks from anon, authenticated;
comment on table event_asks is
  'Members of the group asked whether they come to an event whose date is set (#342). A yes makes them an invitee and deletes the row.';

-- Only an app that has the question is told: an older one would open on nothing.
alter table push_devices add column if not exists knows_asks boolean not null default false;

alter table push_queue drop constraint if exists push_queue_topic_check;
alter table push_queue add constraint push_queue_topic_check check (topic in
  ('invited', 'decided', 'no_date', 'choose', 'reopened', 'moved', 'cancelled',
   'group_invitation', 'deadline', 'new_dates', 'reminder', 'week_clash', 'week_cancelled',
   'rule_check', 'rule_ask', 'rule_tell', 'rule_turned', 'rule_weather', 'rule_nudge',
   'share_ask', 'share_yes', 'calendar_open', 'calendar_reconnect', 'blind_ask', 'blind_on',
   'group_added', 'ask_in', 'clash'));

-- The date an event is on, when somebody can still be asked to it: agreed, not begun (a
-- repeating one always comes again), and not a blind date, which asks in its own way.
create or replace function event_open_date(p_proposal_id uuid)
returns uuid
language sql
stable
set search_path = public
as $$
  select d.id
  from event_proposals p
  join event_proposal_dates d on d.id = event_current_date(p.id)
  where p.id = p_proposal_id
    and p.status = 'scheduled'
    and p.blind_id is null
    and (d.starts_at > now() or coalesce(p.settings ? 'repeat', false));
$$;
revoke execute on function event_open_date(uuid) from public, anon, authenticated;
grant execute on function event_open_date(uuid) to service_role;

-- Asks these members whether they come. Anyone on the event may: a group is trusted.
--   'asked'        (somebody asked already, or who said no, isn't asked again)
--   'not_found'    'not_invited' (the one asking isn't on it)
--   'closed'       no date set any more, or it has begun
--   'outsider'     somebody isn't in the group
create or replace function ask_into_event(p_proposal_id uuid, p_by uuid, p_members uuid[])
returns text
language plpgsql
set search_path = public
as $$
declare
  v_group uuid;
  v_date uuid;
  v_name text;
  v_who uuid;
begin
  select group_id into v_group from event_proposals where id = p_proposal_id for update;
  if v_group is null then return 'not_found'; end if;
  if not exists (
    select 1 from event_invitees i
    join group_members m on m.group_id = v_group and m.profile_id = i.profile_id
    where i.proposal_id = p_proposal_id and i.profile_id = p_by
  ) then
    return 'not_invited';
  end if;
  v_date := event_open_date(p_proposal_id);
  if v_date is null then return 'closed'; end if;
  if exists (
    select 1 from unnest(coalesce(p_members, '{}'::uuid[])) a
    where not exists (select 1 from group_members where group_id = v_group and profile_id = a)
  ) then
    return 'outsider';
  end if;

  select display_name into v_name from profiles where id = p_by;
  for v_who in
    insert into event_asks (date_id, profile_id, asked_by)
    select distinct v_date, a, p_by
    from unnest(coalesce(p_members, '{}'::uuid[])) a
    where not exists (
      select 1 from event_invitees where proposal_id = p_proposal_id and profile_id = a
    )
    on conflict do nothing
    returning profile_id
  loop
    if exists (select 1 from push_devices where profile_id = v_who and knows_asks) then
      perform push_enqueue(v_who, 'vote_invited', 'ask_in', p_proposal_id, null, v_name);
    end if;
  end loop;
  return 'asked';
end;
$$;
revoke execute on function ask_into_event(uuid, uuid, uuid[]) from public, anon, authenticated;
grant execute on function ask_into_event(uuid, uuid, uuid[]) to service_role;

-- "Er du med?" answered: 'joined', 'declined', or 'gone' when there is nothing to answer
-- any more (called off, moved, begun, or they left the group).
create or replace function answer_event_ask(p_proposal_id uuid, p_profile_id uuid, p_yes boolean)
returns text
language plpgsql
set search_path = public
as $$
declare
  v_group uuid;
  v_settings jsonb;
  v_date uuid;
begin
  select group_id, settings into v_group, v_settings
  from event_proposals where id = p_proposal_id for update;
  if v_group is null then return 'gone'; end if;
  v_date := event_open_date(p_proposal_id);
  if v_date is null
    or not exists (
      select 1 from event_asks where date_id = v_date and profile_id = p_profile_id and declined_at is null
    )
    or not exists (
      select 1 from group_members where group_id = v_group and profile_id = p_profile_id
    ) then
    return 'gone';
  end if;

  if not p_yes then
    update event_asks set declined_at = now() where date_id = v_date and profile_id = p_profile_id;
    return 'declined';
  end if;

  delete from event_asks where date_id = v_date and profile_id = p_profile_id;
  insert into event_invitees (proposal_id, profile_id) values (p_proposal_id, p_profile_id)
  on conflict do nothing;
  insert into event_responses (date_id, profile_id, response) values (v_date, p_profile_id, 'accepted')
  on conflict (date_id, profile_id) do update set response = 'accepted', responded_at = now();

  -- Optional, so a later no of theirs never moves the date for the others.
  update event_proposals
  set settings = v_settings || jsonb_build_object('people',
        coalesce(v_settings -> 'people', '{}'::jsonb) || jsonb_build_object(
          'members', (select jsonb_agg(profile_id) from event_invitees where proposal_id = p_proposal_id),
          'optional', to_jsonb(array(
            select distinct x from unnest(event_optional(v_settings) || p_profile_id) x)))),
      updated_at = now()
  where id = p_proposal_id;
  return 'joined';
end;
$$;
revoke execute on function answer_event_ask(uuid, uuid, boolean) from public, anon, authenticated;
grant execute on function answer_event_ask(uuid, uuid, boolean) to service_role;

-- Out of the group, however they went: nothing of its events is asked any more.
create or replace function drop_event_asks()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from event_asks a
  using event_proposal_dates d, event_proposals p
  where a.profile_id = old.profile_id
    and d.id = a.date_id and p.id = d.proposal_id and p.group_id = old.group_id;
  return null;
end;
$$;
revoke execute on function drop_event_asks() from public, anon, authenticated;
drop trigger if exists group_members_drop_event_asks on group_members;
create trigger group_members_drop_event_asks
  after delete on group_members
  for each row execute function drop_event_asks();

-- #343 ------------------------------------------------------------------------

create table if not exists event_clashes (
  date_id uuid not null references event_proposal_dates (id) on delete cascade,
  profile_id uuid not null references auth.users (id) on delete cascade,
  -- When they were busy during the event when the date was set: only times, never what.
  seen jsonb not null default '[]'::jsonb,
  -- Every calendar of theirs has been read since the date was set: from here on, what
  -- comes is new.
  settled boolean not null default false,
  -- Something new is there now.
  clashing boolean not null default false,
  told_at timestamptz,
  -- "Jeg kommer stadig".
  kept_at timestamptz,
  primary key (date_id, profile_id)
);
create index if not exists event_clashes_profile_id_idx on event_clashes (profile_id);
alter table event_clashes enable row level security;
revoke all on event_clashes from anon, authenticated;
comment on table event_clashes is
  'What is in someone''s calendar at the same time as an event they are going to (#343): what was there when the date was set, and whether something new has come. Told to them alone, once. Deleted when the event is over (calendar-sync/clashes.ts).';

alter table event_proposals add column if not exists clash_checked_at timestamptz;
comment on column event_proposals.clash_checked_at is
  'When what is new in people''s calendars was last held up against this event (#343).';

-- Something new came: told once per date. False when they have been told already.
create or replace function tell_clash(p_date_id uuid, p_profile_id uuid)
returns boolean
language plpgsql
set search_path = public
as $$
declare
  v_event uuid;
begin
  update event_clashes set clashing = true, told_at = now()
  where date_id = p_date_id and profile_id = p_profile_id and told_at is null;
  if not found then return false; end if;
  select proposal_id into v_event from event_proposal_dates where id = p_date_id;
  perform push_enqueue(p_profile_id, 'event_changed', 'clash', v_event, null, null);
  return true;
end;
$$;
revoke execute on function tell_clash(uuid, uuid) from public, anon, authenticated;
grant execute on function tell_clash(uuid, uuid) to service_role;

-- Live updates ----------------------------------------------------------------

-- An ask is seen by the one asked and by everyone on the event; a clash only by whoever
-- it is about, and only once they have been told.
create or replace function pulse_event_side()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  r record;
begin
  if tg_op = 'DELETE' then r := old; else r := new; end if;
  if tg_table_name = 'event_asks' then
    perform pulse_people(r.profile_id || coalesce((
      select array_agg(i.profile_id)
      from event_proposal_dates d
      join event_invitees i on i.proposal_id = d.proposal_id
      where d.id = r.date_id
    ), '{}'::uuid[]));
  else
    perform pulse_people(array[r.profile_id]);
  end if;
  return null;
-- Telling people is a courtesy: whatever goes wrong here, the write stands.
exception when others then
  raise warning 'pulse_event_side on % failed: %', tg_table_name, sqlerrm;
  return null;
end;
$$;
revoke execute on function pulse_event_side() from public, anon, authenticated;
drop trigger if exists pulse_event_asks on event_asks;
create trigger pulse_event_asks
  after insert or update or delete on event_asks
  for each row execute function pulse_event_side();
-- Only what they are shown: remembering what was there tells nobody anything.
drop trigger if exists pulse_event_clashes on event_clashes;
create trigger pulse_event_clashes
  after update of told_at, kept_at, clashing on event_clashes
  for each row
  when (new.told_at is not null
    and (old.told_at, old.kept_at, old.clashing) is distinct from (new.told_at, new.kept_at, new.clashing))
  execute function pulse_event_side();

-- live_pulse() as before (friend_requests), with both.
create or replace function live_pulse(p_profile_id uuid)
returns text
language sql
stable
set search_path = public
as $$
  with my_groups as (
    select group_id from group_members where profile_id = p_profile_id
  ),
  open_events as (
    select p.id, p.status, p.updated_at
    from event_proposals p
    where p.group_id in (select group_id from my_groups)
      and p.status in ('pending', 'scheduled')
  )
  select md5(concat_ws('|',
    coalesce((
      select string_agg(row(g.id, g.name)::text, ',' order by g.id)
      from friend_groups g
      where g.id in (select group_id from my_groups)
    ), ''),
    coalesce((
      select string_agg(row(m.group_id, m.profile_id, pr.display_name)::text, ','
                        order by m.group_id, m.profile_id)
      from group_members m
      left join profiles pr on pr.id = m.profile_id
      where m.group_id in (select group_id from my_groups)
    ), ''),
    coalesce((
      select string_agg(row(i.group_id, i.profile_id, i.status)::text, ','
                        order by i.group_id, i.profile_id)
      from group_invitations i
      where i.group_id in (select group_id from my_groups) or i.profile_id = p_profile_id
    ), ''),
    coalesce((
      select string_agg(row(e.id, e.status, e.updated_at)::text, ',' order by e.id)
      from open_events e
    ), ''),
    coalesce((
      select string_agg(row(d.id, d.declined_at)::text, ',' order by d.id)
      from event_proposal_dates d
      where d.proposal_id in (select id from open_events)
    ), ''),
    coalesce((
      select string_agg(row(v.proposal_id, v.profile_id)::text, ','
                        order by v.proposal_id, v.profile_id)
      from event_invitees v
      where v.proposal_id in (select id from open_events)
    ), ''),
    coalesce((
      select string_agg(row(r.date_id, r.profile_id, r.response)::text, ','
                        order by r.date_id, r.profile_id)
      from event_responses r
      join event_proposal_dates d on d.id = r.date_id
      where d.proposal_id in (select id from open_events)
    ), ''),
    coalesce((
      select string_agg(row(w.proposal_id, w.added, w.gone_at)::text, ',' order by w.proposal_id)
      from calendar_event_writes w
      where w.profile_id = p_profile_id
    ), ''),
    -- Why someone can't (#66): only in the pulse of whoever may read it.
    coalesce((
      select string_agg(row(x.proposal_id, x.profile_id, x.kind, x.line)::text, ','
                        order by x.proposal_id, x.profile_id)
      from event_decline_reasons x
      join event_proposals p on p.id = x.proposal_id
      where x.proposal_id in (select id from open_events)
        and (x.profile_id = p_profile_id or p.created_by = p_profile_id)
    ), ''),
    -- Sharing calendars (#306), only as this person is shown it: a no isn't told to whoever asked.
    coalesce((
      select string_agg(row(s.a, s.b, s.asked_by, s.agreed_at)::text, ','
                        order by s.a, s.b)
      from calendar_shares s
      where p_profile_id in (s.a, s.b)
        and not (s.declined_at is not null and s.asked_by <> p_profile_id)
        and s.withdrawn_at is null
    ), ''),
    -- Blind dates (#311): only this person's own, and only that they have answered, never what,
    -- or that anybody else has.
    coalesce((
      select string_agg(row(b.id, b.status, mine.answer is not null)::text, ',' order by b.id)
      from blind_date_people mine
      join blind_dates b on b.id = mine.blind_id
      where mine.profile_id = p_profile_id
    ), ''),
    -- Asked whether they come to an event whose date is set (#342).
    coalesce((
      select string_agg(row(a.date_id, a.profile_id, a.declined_at is not null)::text, ','
                        order by a.date_id, a.profile_id)
      from event_asks a
      join event_proposal_dates d on d.id = a.date_id
      where d.proposal_id in (select id from open_events)
    ), ''),
    -- Something new at the same time as an event (#343): only this person's own.
    coalesce((
      select string_agg(row(c.date_id, c.clashing, c.kept_at is not null)::text, ',' order by c.date_id)
      from event_clashes c
      where c.profile_id = p_profile_id and c.told_at is not null
    ), '')
  ));
$$;
revoke execute on function live_pulse(uuid) from public, anon, authenticated;
grant execute on function live_pulse(uuid) to service_role;
