-- Blind date (#311): the app asks the group to meet, so nobody has to go first.
--
-- On Sundays at five (Danish time) a group gets one day, the same for everyone in it,
-- and those who can that day are asked in secret whether they are on. When at least two
-- are, it becomes an event for them, and the others are asked once whether they join. If
-- not, nobody ever hears about it. The blind-dates function answers the app and
-- blind-dates-run does the Sundays and the telling; docs/architecture/backend.md says it all.
--
-- What keeps it secret here:
--   * an answer is encrypted by the function, a yes and a no the same length, and is gone
--     as soon as the question is settled;
--   * nothing about it is in a table whose changes are told to the group (pulse_on_change):
--     an answer stirs the phones of whoever gave it and nobody else's;
--   * everyone asked is told the same, at the same time, when it becomes something.
--
-- Safe to run twice.

do $$
begin
  if to_regclass('public.event_proposals') is null or to_regclass('public.push_queue') is null
    or to_regclass('public.group_members') is null then
    raise exception 'event_proposals, push_queue or group_members is missing';
  end if;
  if to_regprocedure('public.pulse_people(uuid[])') is null then
    raise exception 'pulse_people is missing: apply 20261006120000_live_push first';
  end if;
  if to_regprocedure('public.ask_to_open()') is null then
    raise exception 'ask_to_open is missing: apply 20270102120000_wake_phones first';
  end if;
  if to_regclass('public.calendar_shares') is null then
    raise exception 'calendar_shares is missing: apply 20261231120000_calendar_shares first';
  end if;
end $$;

-- One question to one group about one day.
create table if not exists blind_dates (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references friend_groups (id) on delete cascade,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  -- asking: waiting for answers. on: it became an event. over: it didn't, or is off again.
  status text not null default 'asking' check (status in ('asking', 'on', 'over')),
  -- When the answers are looked at: a Wednesday, skipped now and then so that a late
  -- message proves nothing, and once more at the very end.
  first_look timestamptz,
  last_look timestamptz not null,
  created_at timestamptz not null default now(),
  check (ends_at > starts_at)
);
create unique index if not exists blind_dates_one_asking on blind_dates (group_id) where status = 'asking';
create index if not exists blind_dates_group_idx on blind_dates (group_id, starts_at);

-- Who is asked, until they are in or have said no thanks. Their answer is only ever here,
-- encrypted, and there is no time beside it.
create table if not exists blind_date_people (
  blind_id uuid not null references blind_dates (id) on delete cascade,
  group_id uuid not null,
  profile_id uuid not null,
  answer text check (answer like 'v1:%'),
  primary key (blind_id, profile_id),
  foreign key (group_id, profile_id) references group_members (group_id, profile_id) on delete cascade
);
create index if not exists blind_date_people_profile_idx on blind_date_people (profile_id);

-- When a group was last looked at, and how many questions in a row someone has left
-- unanswered (after three, theirs come without a notification). Not columns on
-- friend_groups and group_members: their changes are told to the whole group.
create table if not exists blind_date_groups (
  group_id uuid primary key references friend_groups (id) on delete cascade,
  looked_at timestamptz not null default now()
);
create table if not exists blind_date_quiet (
  group_id uuid not null,
  profile_id uuid not null,
  missed smallint not null default 0,
  primary key (group_id, profile_id),
  foreign key (group_id, profile_id) references group_members (group_id, profile_id) on delete cascade
);

alter table blind_dates enable row level security;
alter table blind_date_people enable row level security;
alter table blind_date_groups enable row level security;
alter table blind_date_quiet enable row level security;

comment on table blind_dates is
  'A day a group is asked about in secret (#311). Deleted the day after it.';
comment on table blind_date_people is
  'Who is asked about a blind date, and their encrypted answer (#311). Deleted when it is settled. RLS denies all client-side access.';
comment on table blind_date_quiet is
  'How many blind dates in a row someone left unanswered (#311), so their phone goes quiet about them.';

-- The event a blind date became: it has no suggester, and its name is the group's until
-- somebody writes what they will do. No foreign key: the question is deleted long before.
alter table event_proposals add column if not exists blind_id uuid;
alter table event_proposals add column if not exists blind_named boolean not null default false;
comment on column event_proposals.blind_id is 'The blind date (#311) this event came from. Nobody suggested it.';

-- Only an app that has the page is told: an older one has nothing to open.
alter table push_devices add column if not exists knows_blind boolean not null default false;

alter table push_queue add column if not exists blind_id uuid references blind_dates (id) on delete cascade;

alter table push_settings drop constraint if exists push_settings_off_check;
alter table push_settings add constraint push_settings_off_check check (off <@ array[
  'vote_invited', 'vote_decided', 'event_changed', 'group_invitation', 'deadline_near',
  'calendar_outdated', 'blind_date']::text[]);

alter table push_queue drop constraint if exists push_queue_kind_check;
alter table push_queue add constraint push_queue_kind_check check (kind in
  ('vote_invited', 'vote_decided', 'event_changed', 'group_invitation', 'deadline_near',
   'calendar_outdated', 'blind_date'));

alter table push_queue drop constraint if exists push_queue_topic_check;
alter table push_queue add constraint push_queue_topic_check check (topic in
  ('invited', 'decided', 'no_date', 'choose', 'reopened', 'moved', 'cancelled',
   'group_invitation', 'deadline', 'new_dates', 'reminder', 'week_clash', 'week_cancelled',
   'rule_check', 'rule_ask', 'rule_tell', 'rule_turned', 'rule_weather', 'rule_nudge',
   'share_ask', 'share_yes', 'calendar_open', 'calendar_reconnect', 'blind_ask', 'blind_on'));

-- A notification about a blind date, for whoever has a phone that can open it.
create or replace function blind_push(p_blind blind_dates, p_profile_id uuid, p_topic text)
returns void
language sql
security definer
set search_path = public
as $$
  insert into push_queue (profile_id, kind, topic, group_id, week_at, blind_id)
  select p_profile_id, 'blind_date', p_topic, p_blind.group_id, p_blind.starts_at, p_blind.id
  where exists (select 1 from push_devices d where d.profile_id = p_profile_id and d.knows_blind)
    and not exists (
      select 1 from push_settings s where s.profile_id = p_profile_id and 'blind_date' = any (s.off)
    );
$$;

-- The next groups to find a day for, none of them twice: those of three or more who
-- want one (p_groups: only these, null for all), not looked at since p_before.
create or replace function blind_claim_groups(p_limit int, p_before timestamptz, p_groups uuid[])
returns setof uuid
language sql
security definer
set search_path = public
as $$
  insert into blind_date_groups as b (group_id, looked_at)
  select g.id, now()
  from friend_groups g
  left join blind_date_groups seen on seen.group_id = g.id
  where not g.hidden
    and (p_groups is null or g.id = any (p_groups))
    and (seen.looked_at is null or seen.looked_at < p_before)
    and (select count(*) from group_members m where m.group_id = g.id and m.prime_dates) >= 3
  order by g.id
  limit p_limit
  on conflict (group_id) do update set looked_at = now() where b.looked_at < p_before
  returning group_id;
$$;

-- Ask these people about this day. Null when the group is being asked already.
create or replace function blind_ask(
  p_group_id uuid,
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_people uuid[],
  p_first_look timestamptz,
  p_last_look timestamptz
) returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_blind blind_dates;
  v_who uuid;
begin
  insert into blind_dates (group_id, starts_at, ends_at, first_look, last_look)
  values (p_group_id, p_starts_at, p_ends_at, p_first_look, p_last_look)
  on conflict (group_id) where status = 'asking' do nothing
  returning * into v_blind;
  if v_blind.id is null then return null; end if;

  insert into blind_date_people (blind_id, group_id, profile_id)
  select v_blind.id, m.group_id, m.profile_id
  from group_members m
  where m.group_id = p_group_id and m.profile_id = any (p_people) and m.prime_dates;

  for v_who in
    select mine.profile_id
    from blind_date_people mine
    where mine.blind_id = v_blind.id
      -- Three in a row unanswered in this group, and it goes quiet.
      and coalesce((
        select q.missed from blind_date_quiet q
        where q.group_id = p_group_id and q.profile_id = mine.profile_id
      ), 0) < 3
      -- At most two a week, however many groups they are in.
      and (
        select count(*) from blind_date_people other
        join blind_dates b on b.id = other.blind_id
        where other.profile_id = mine.profile_id and b.id <> v_blind.id
          and b.created_at > now() - interval '3 days'
      ) < 2
  loop
    perform blind_push(v_blind, v_who, 'blind_ask');
  end loop;
  return v_blind.id;
end;
$$;

-- Someone's answer, already encrypted; it can be changed until it is settled. False
-- when it is, or they weren't asked.
create or replace function blind_answer(p_id uuid, p_profile_id uuid, p_answer text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  perform 1 from blind_dates
  where id = p_id and status = 'asking' and last_look > now() for share;
  if not found then return false; end if;
  update blind_date_people set answer = p_answer where blind_id = p_id and profile_id = p_profile_id;
  return found;
end;
$$;

-- Who left it unanswered, counted before the answers go.
create or replace function blind_count_missed(p_id uuid)
returns void
language sql
security definer
set search_path = public
as $$
  insert into blind_date_quiet as q (group_id, profile_id, missed)
  select group_id, profile_id, case when answer is null then 1 else 0 end
  from blind_date_people where blind_id = p_id
  on conflict (group_id, profile_id) do update
    set missed = case when excluded.missed = 0 then 0 else least(q.missed + 1, 100) end;
$$;

-- It became something: an event for those who are on (p_going: [{id, answer}], the
-- answers as they were read), and everyone asked is told. The rest stay to be asked
-- whether they join; every answer is deleted.
--   the event's id    it is on
--   null              settled already, or somebody changed their answer: look again
create or replace function blind_on(p_id uuid, p_going jsonb, p_settings jsonb)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_blind blind_dates;
  v_event uuid;
  v_date uuid;
  v_going uuid[];
  v_who uuid;
begin
  select * into v_blind from blind_dates where id = p_id for update;
  if v_blind.id is null or v_blind.status <> 'asking' or v_blind.starts_at <= now() then return null; end if;

  select array_agg(p.profile_id) into v_going
  from jsonb_to_recordset(p_going) as g(id uuid, answer text)
  join blind_date_people p on p.blind_id = p_id and p.profile_id = g.id and p.answer = g.answer;
  if coalesce(cardinality(v_going), 0) < 2 or cardinality(v_going) <> jsonb_array_length(p_going) then
    return null;
  end if;

  insert into event_proposals (group_id, created_by, title, settings, status, mode, blind_id)
  select g.id, null, left(btrim(g.name), 60), p_settings, 'scheduled', 'vote', p_id
  from friend_groups g where g.id = v_blind.group_id
  returning id into v_event;
  insert into event_proposal_dates (proposal_id, starts_at, ends_at, chosen_at)
  values (v_event, v_blind.starts_at, v_blind.ends_at, now())
  returning id into v_date;
  insert into event_invitees (proposal_id, profile_id) select v_event, unnest(v_going);
  insert into event_responses (date_id, profile_id, response) select v_date, unnest(v_going), 'accepted';

  -- The same words to everyone, whatever they answered.
  for v_who in select profile_id from blind_date_people where blind_id = p_id loop
    perform blind_push(v_blind, v_who, 'blind_on');
  end loop;

  perform blind_count_missed(p_id);
  update blind_dates set status = 'on' where id = p_id;
  delete from blind_date_people where blind_id = p_id and profile_id = any (v_going);
  update blind_date_people set answer = null where blind_id = p_id;
  return v_event;
end;
$$;

-- It didn't: every trace of who was asked and what they said is deleted, and nobody is told.
create or replace function blind_over(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform 1 from blind_dates where id = p_id and status = 'asking' for update;
  if not found then return; end if;
  perform blind_count_missed(p_id);
  update blind_dates set status = 'over' where id = p_id;
  delete from blind_date_people where blind_id = p_id;
end;
$$;

-- "Er du med?" answered. True when they are in, false when it is too late. A no only
-- takes them off the list, and nobody hears of it.
create or replace function blind_join(p_id uuid, p_profile_id uuid, p_yes boolean)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_event uuid;
  v_date uuid;
begin
  perform 1 from blind_dates where id = p_id and status = 'on' and starts_at > now() for update;
  if not found then return false; end if;
  delete from blind_date_people where blind_id = p_id and profile_id = p_profile_id;
  if not found then return false; end if;
  if not p_yes then return true; end if;

  select p.id, d.id into v_event, v_date
  from event_proposals p
  join event_proposal_dates d on d.proposal_id = p.id and d.chosen_at is not null
  where p.blind_id = p_id and p.status = 'scheduled'
  for update of p;
  if v_event is null then return false; end if;
  insert into event_invitees (proposal_id, profile_id) values (v_event, p_profile_id) on conflict do nothing;
  insert into event_responses (date_id, profile_id, response) values (v_date, p_profile_id, 'accepted')
  on conflict (date_id, profile_id) do update set response = 'accepted', responded_at = now();
  return true;
end;
$$;

-- With fewer than two left it is off: the last one is told as of any event, and the
-- others aren't asked any more.
create or replace function blind_after_leave()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_blind uuid;
begin
  select p.blind_id into v_blind
  from event_proposals p
  join event_proposal_dates d on d.proposal_id = p.id and d.chosen_at is not null
  where p.id = old.proposal_id and p.blind_id is not null and p.status = 'scheduled' and d.ends_at > now()
  for update of p;
  if v_blind is null or (select count(*) from event_invitees where proposal_id = old.proposal_id) >= 2 then
    return null;
  end if;
  update event_proposals set status = 'cancelled', updated_at = now() where id = old.proposal_id;
  update calendar_event_writes
  set wanted = false, refresh = false, attempts = 0, last_error = null, updated_at = now()
  where proposal_id = old.proposal_id;
  update blind_dates set status = 'over' where id = v_blind;
  delete from blind_date_people where blind_id = v_blind;
  return null;
end;
$$;
drop trigger if exists blind_after_leave on event_invitees;
create trigger blind_after_leave
  after delete on event_invitees
  for each row execute function blind_after_leave();

-- What they will do, where, and a note: anyone who is on may write it, as nobody
-- suggested it. An empty name is the group's again.
create or replace function edit_blind_event(
  p_proposal_id uuid,
  p_profile_id uuid,
  p_title text,
  p_place text,
  p_note text
) returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_status text;
  v_group uuid;
begin
  select status, group_id into v_status, v_group
  from event_proposals where id = p_proposal_id and blind_id is not null for update;
  if not found then return 'not_found'; end if;
  if not exists (
    select 1 from event_invitees where proposal_id = p_proposal_id and profile_id = p_profile_id
  ) then
    return 'not_invited';
  end if;
  if v_status = 'cancelled' then return 'closed'; end if;
  update event_proposals
  set title = coalesce(p_title, (select left(btrim(name), 60) from friend_groups where id = v_group)),
      blind_named = p_title is not null, place = p_place, note = p_note, updated_at = now()
  where id = p_proposal_id;
  update calendar_event_writes
  set refresh = true, attempts = 0, last_error = null, updated_at = now()
  where proposal_id = p_proposal_id and wanted and added;
  return 'edited';
end;
$$;

-- Live updates: a question that comes, is settled or goes is told to those asked; an
-- answer only to whoever gave it, for their other phone.
create or replace function pulse_blind_date()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_table_name = 'blind_date_people' then
    perform pulse_people(array[case when tg_op = 'DELETE' then old.profile_id else new.profile_id end]);
  else
    perform pulse_people((select array_agg(profile_id) from blind_date_people where blind_id = new.id));
  end if;
  return null;
exception when others then
  raise warning 'pulse_blind_date failed: %', sqlerrm;
  return null;
end;
$$;
drop trigger if exists pulse_blind_date_people on blind_date_people;
create trigger pulse_blind_date_people
  after insert or update or delete on blind_date_people
  for each row execute function pulse_blind_date();
drop trigger if exists pulse_blind_dates on blind_dates;
create trigger pulse_blind_dates
  after update of status on blind_dates
  for each row execute function pulse_blind_date();

-- live_pulse() as before, with a person's own blind dates.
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
    ), ''),
    -- Blind dates (#311): only this person's own, and only that they have answered, never what,
    -- or that anybody else has.
    coalesce((
      select string_agg(row(b.id, b.status, mine.answer is not null)::text, ',' order by b.id)
      from blind_date_people mine
      join blind_dates b on b.id = mine.blind_id
      where mine.profile_id = p_profile_id
    ), '')
  ));
$$;

revoke execute on function live_pulse(uuid) from public, anon, authenticated;
grant execute on function live_pulse(uuid) to service_role;

-- Every five minutes from five to six, Danish time: the answers that are due looked at,
-- and on Sundays a day found for each group. A quarter to, on Sundays, the phones are
-- woken, so their calendars are fresh.
create or replace function blind_kick()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_local timestamp := now() at time zone 'Europe/Copenhagen';
  v_sunday boolean := extract(dow from v_local) = 0;
  v_hour int := extract(hour from v_local);
  v_do text;
begin
  if v_hour = 17 and (v_sunday or exists (
    select 1 from blind_dates
    where status = 'asking' and (first_look <= now() or last_look <= now())
  )) then
    v_do := 'run';
  elsif v_sunday and v_hour = 16 and extract(minute from v_local) between 40 and 44 then
    v_do := 'wake';
  else
    return;
  end if;
  perform net.http_post(
    url := replace(
      (select decrypted_secret from vault.decrypted_secrets where name = 'calendar_sync_url'),
      '/calendar-sync', '/blind-dates-run'
    ),
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-sync-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'calendar_sync_secret')
    ),
    body := jsonb_build_object('do', v_do)
  );
end;
$$;

do $$
declare
  f text;
begin
  foreach f in array array[
    'blind_push(blind_dates, uuid, text)', 'blind_claim_groups(int, timestamptz, uuid[])',
    'blind_ask(uuid, timestamptz, timestamptz, uuid[], timestamptz, timestamptz)',
    'blind_answer(uuid, uuid, text)', 'blind_count_missed(uuid)', 'blind_on(uuid, jsonb, jsonb)',
    'blind_over(uuid)', 'blind_join(uuid, uuid, boolean)', 'blind_after_leave()',
    'edit_blind_event(uuid, uuid, text, text, text)', 'pulse_blind_date()', 'blind_kick()'
  ] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
  foreach f in array array[
    'blind_claim_groups(int, timestamptz, uuid[])',
    'blind_ask(uuid, timestamptz, timestamptz, uuid[], timestamptz, timestamptz)',
    'blind_answer(uuid, uuid, text)', 'blind_on(uuid, jsonb, jsonb)', 'blind_over(uuid)',
    'blind_join(uuid, uuid, boolean)', 'edit_blind_event(uuid, uuid, text, text, text)'
  ] loop
    execute format('grant execute on function %s to service_role', f);
  end loop;
end $$;

-- Five o'clock in Denmark is 15 or 16 UTC; the function knows which.
select cron.schedule('blind-dates', '*/5 14-16 * * *', $job$ select blind_kick(); $job$);

select cron.schedule(
  'blind-dates-day-after',
  '5 3 * * *',
  $job$ delete from public.blind_dates where ends_at < now() - interval '3 hours'; $job$
);
