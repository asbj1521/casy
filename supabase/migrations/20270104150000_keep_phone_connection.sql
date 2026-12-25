-- Installing the app again keeps your choices (#321).
--
-- A reinstalled app has a new device id, so it got a connection of its own and
-- a few columns were copied to it from the old one before that was deleted. What
-- nobody had remembered to copy was lost: a category of your own, what you set
-- for single events, the calendar we add to, and where we had put an event.
-- Now the old connection goes on with the new id, and nothing is copied.
--
-- Two phones with the same name still share one connection, as before: the one
-- opened last has it.
--
-- Safe to run twice.

do $$
begin
  if to_regprocedure('public.sync_phone_calendars(uuid, uuid, text, boolean, timestamptz, jsonb)') is null then
    raise exception 'sync_phone_calendars is missing: apply 20270103120000_allday_guess first';
  end if;
end $$;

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
begin
  select id into v_conn
  from calendar_connections
  where profile_id = p_profile_id and provider = 'device' and device_id = p_device_id
  for update;

  if v_conn is null then
    if not p_create then
      return jsonb_build_object('gone', true);
    end if;
    -- The app installed again on the same phone: its connection goes on, with the
    -- new id, and everything chosen for its calendars with it.
    update calendar_connections
    set device_id = p_device_id
    where id = (
      select id from calendar_connections
      where profile_id = p_profile_id and provider = 'device'
        and account_label is not distinct from p_label
      order by created_at desc
      limit 1
    )
    returning id into v_conn;
    if v_conn is null then
      insert into calendar_connections (profile_id, provider, device_id, account_label, status)
      values (p_profile_id, 'device', p_device_id, p_label, 'connected')
      returning id into v_conn;
    end if;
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
