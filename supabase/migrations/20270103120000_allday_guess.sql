-- What an all-day event takes of the day (#310).
--
-- An all-day event used to close the whole day for the group, whatever it is.
-- The phone's AI labels now say what it takes, and the phone sends that with
-- the busy time as one of the levels below; never the title or what it is.
--
-- 1. `calendar_busy_cache.guess`: 'free' (a note), 'day' (working hours only),
--    'maybe' (the AI can't tell), 'normal' (all of it); null where nobody has
--    guessed, which is every calendar but a phone's. The owner's own choice for
--    the event wins, and a calendar they have set to anything but normal does too
--    (_shared/eventPriority.ts, levelOf).
-- 2. `event_priorities` can say 'day' and 'maybe' too, and `learned` marks a
--    level that came from a vote rather than the owner's own hand.
-- 3. `learn_from_vote`: a no to a date in the middle of a 'maybe' says the rest
--    of it is taken as well; a yes to it later takes that back.
--
-- Safe to run twice.

do $$
begin
  if to_regclass('public.event_priorities') is null then
    raise exception 'event_priorities is missing: apply 20261213193000_event_priority first';
  end if;
  if to_regprocedure('public.replace_busy_blocks(uuid, timestamptz, jsonb)') is null
    or to_regprocedure('public.sync_phone_calendars(uuid, uuid, text, boolean, timestamptz, jsonb)') is null
  then
    raise exception 'the calendar functions are missing';
  end if;
end $$;

alter table calendar_busy_cache add column if not exists guess text;
alter table calendar_busy_cache drop constraint if exists calendar_busy_cache_guess_check;
alter table calendar_busy_cache add constraint calendar_busy_cache_guess_check
  check (guess in ('free', 'day', 'maybe', 'normal'));

alter table event_priorities drop constraint if exists event_priorities_priority_check;
alter table event_priorities add constraint event_priorities_priority_check
  check (priority in ('free', 'day', 'maybe', 'skip', 'normal', 'never'));
alter table event_priorities add column if not exists learned boolean not null default false;

-- As before, and the guess comes along where there is one.
create or replace function replace_busy_blocks(
  p_connection_id uuid,
  p_from timestamptz,
  p_blocks jsonb
) returns integer
language plpgsql
set search_path = public
as $$
declare
  inserted integer;
begin
  delete from calendar_busy_cache b
  using calendar_sources s
  where b.source_id = s.id
    and s.connection_id = p_connection_id
    and b.end_at > p_from;

  insert into calendar_busy_cache (source_id, start_at, end_at, guess)
  select (x->>'source_id')::uuid, (x->>'start_at')::timestamptz, (x->>'end_at')::timestamptz,
         x->>'guess'
  from jsonb_array_elements(p_blocks) as x
  where (x->>'source_id')::uuid in (
    select id from calendar_sources where connection_id = p_connection_id
  );
  get diagnostics inserted = row_count;
  return inserted;
end;
$$;

revoke execute on function replace_busy_blocks(uuid, timestamptz, jsonb) from public, anon, authenticated;
grant execute on function replace_busy_blocks(uuid, timestamptz, jsonb) to service_role;

-- As before, and each block's guess is handed on.
create or replace function sync_phone_calendars(
  p_profile_id uuid,
  p_device_id uuid,
  p_label text,
  p_create boolean,
  p_from timestamptz,
  p_calendars jsonb
) returns jsonb
language plpgsql
set search_path = public
as $$
declare
  v_conn uuid;
  v_blocks jsonb;
  v_stored integer;
  v_old uuid[];
begin
  select id into v_conn
  from calendar_connections
  where profile_id = p_profile_id and provider = 'device' and device_id = p_device_id
  for update;

  if v_conn is null then
    if not p_create then
      return jsonb_build_object('gone', true);
    end if;
    insert into calendar_connections (profile_id, provider, device_id, account_label, status)
    values (p_profile_id, 'device', p_device_id, p_label, 'connected')
    returning id into v_conn;

    select array_agg(id) into v_old
    from calendar_connections
    where profile_id = p_profile_id and provider = 'device' and id <> v_conn
      and account_label is not distinct from p_label;
  end if;

  delete from calendar_sources s
  where s.connection_id = v_conn
    and s.external_calendar_id not in (
      select x->>'id' from jsonb_array_elements(p_calendars) as x
    );

  insert into calendar_sources (connection_id, external_calendar_id, display_name, included, writable)
  select v_conn, x->>'id', x->>'name', not coalesce((x->>'hidden')::boolean, false),
         coalesce((x->>'writable')::boolean, false)
  from jsonb_array_elements(p_calendars) as x
  on conflict (connection_id, external_calendar_id)
    do update set display_name = excluded.display_name, writable = excluded.writable;

  if v_old is not null then
    update calendar_sources n
    set purpose = o.purpose, purpose_source = o.purpose_source, priority = o.priority,
        included = o.included, custom_name = o.custom_name
    from calendar_sources o
    where n.connection_id = v_conn
      and o.connection_id = any (v_old)
      and o.external_calendar_id = n.external_calendar_id;
    delete from calendar_connections where id = any (v_old);
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'source_id', s.id, 'start_at', b->>'start', 'end_at', b->>'end', 'guess', b->>'guess'
  )), '[]'::jsonb)
  into v_blocks
  from jsonb_array_elements(p_calendars) as x
  join calendar_sources s on s.connection_id = v_conn and s.external_calendar_id = x->>'id'
  cross join lateral jsonb_array_elements(coalesce(x->'blocks', '[]'::jsonb)) as b;

  v_stored := replace_busy_blocks(v_conn, p_from, v_blocks);

  update calendar_connections
  set status = 'connected',
      account_label = p_label,
      last_synced_at = now(),
      last_sync_attempt_at = now(),
      sync_error = null,
      needs_reconnect = false
  where id = v_conn;

  return jsonb_build_object('connection_id', v_conn, 'busy_blocks', v_stored);
end;
$$;

revoke execute on function sync_phone_calendars(uuid, uuid, text, boolean, timestamptz, jsonb)
  from public, anon, authenticated;
grant execute on function sync_phone_calendars(uuid, uuid, text, boolean, timestamptz, jsonb)
  to service_role;

-- What a vote says of a stretch the AI couldn't tell about. Only a meeting's:
-- "I can't go away that week" says nothing of the evenings at home. The owner's
-- own choice for the event is never touched.
create or replace function learn_from_vote(
  p_profile_id uuid,
  p_date_id uuid,
  p_response text
) returns integer
language plpgsql
set search_path = public
as $$
declare
  v_start timestamptz;
  v_end timestamptz;
  v_changed integer := 0;
begin
  select d.starts_at, d.ends_at into v_start, v_end
  from event_proposal_dates d
  join event_proposals p on p.id = d.proposal_id
  where d.id = p_date_id and coalesce(p.settings->>'kind', 'single') = 'single';
  if v_start is null then
    return 0;
  end if;

  if p_response = 'declined' then
    insert into event_priorities (source_id, start_at, end_at, priority, learned)
    select distinct b.source_id, b.start_at, b.end_at, 'normal', true
    from calendar_busy_cache b
    join calendar_sources s on s.id = b.source_id
    join calendar_connections c on c.id = s.connection_id
    where c.profile_id = p_profile_id
      and b.guess = 'maybe' and s.priority = 'normal'
      and b.start_at < v_end and b.end_at > v_start
    on conflict (source_id, start_at, end_at) do nothing;
  else
    delete from event_priorities e
    using calendar_sources s, calendar_connections c
    where s.id = e.source_id and c.id = s.connection_id
      and c.profile_id = p_profile_id
      and e.learned
      and e.start_at < v_end and e.end_at > v_start;
  end if;
  get diagnostics v_changed = row_count;
  return v_changed;
end;
$$;

revoke execute on function learn_from_vote(uuid, uuid, text) from public, anon, authenticated;
grant execute on function learn_from_vote(uuid, uuid, text) to service_role;
