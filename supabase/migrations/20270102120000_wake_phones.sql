-- Phones woken so their calendars are fresh while somebody plans (#309).
--
-- Only the phone can read its calendars, so a phone calendar is as old as the
-- last time its owner opened the app. When someone plans with them, or looks
-- at everyone's calendars together, the groups function now wakes the phone
-- with a silent notification (nothing is shown), and it sends its busy times.
--
-- 1. The connection keeps the phone's address at Apple (`wake_token`), whether
--    or not notifications are allowed: a silent one asks for no permission.
-- 2. `claim_phone_wakes` picks the phones to wake, in one update, so two people
--    planning at once never wake one twice: only those that haven't sent for a
--    while, and never more often than Apple puts up with.
-- 3. A calendar more than two days old that still isn't in ten minutes after
--    somebody needed it: its owner is asked to open the app, by day, and once.
--    Not again before the calendar has been fresh in between.
--
-- Safe to run twice.

do $$
begin
  if to_regclass('public.calendar_connections') is null then
    raise exception 'calendar_connections is missing';
  end if;
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'push_queue' and column_name = 'friend_id'
  ) then
    raise exception 'push_queue.friend_id is missing: apply 20270101120000_friends_and_links first';
  end if;
end $$;

alter table calendar_connections
  add column if not exists wake_token text,
  add column if not exists wake_environment text,
  add column if not exists woken_at timestamptz,
  add column if not exists wake_answered_at timestamptz,
  add column if not exists needed_at timestamptz,
  add column if not exists open_asked_at timestamptz;

alter table calendar_connections drop constraint if exists calendar_connections_wake_environment_check;
alter table calendar_connections add constraint calendar_connections_wake_environment_check
  check (wake_environment in ('production', 'sandbox'));

comment on column calendar_connections.wake_token is
  'Where Apple delivers a silent notification that wakes this phone to send its calendars (#309). Only for provider device.';
comment on column calendar_connections.woken_at is 'When the phone was last woken (#309).';
comment on column calendar_connections.wake_answered_at is
  'When it last sent its calendars because it was woken (#309).';
comment on column calendar_connections.needed_at is
  'When somebody planned with a calendar more than two days old (#309). Never who.';
comment on column calendar_connections.open_asked_at is
  'When its owner was asked to open the app (#309); not again until it has been synced since.';

create index if not exists calendar_connections_wake_token_idx
  on calendar_connections (wake_token) where wake_token is not null;

-- The phones to wake among these people's, marked as woken.
create or replace function claim_phone_wakes(p_profile_ids uuid[])
returns table (id uuid, token text, environment text)
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Needed, and old: what ask_to_open() goes by. The first time counts, so
  -- somebody who keeps looking never puts the question off.
  update calendar_connections c
  set needed_at = now()
  where c.profile_id = any (p_profile_ids)
    and c.status = 'connected'
    and (c.provider = 'device' or c.needs_reconnect)
    and c.last_synced_at < now() - interval '2 days'
    and (c.needed_at is null or c.needed_at < now() - interval '1 day');

  return query
    update calendar_connections c
    set woken_at = now()
    where c.profile_id = any (p_profile_ids)
      and c.provider = 'device'
      and c.status = 'connected'
      and c.wake_token is not null
      and (c.last_synced_at is null or c.last_synced_at < now() - interval '15 minutes')
      and (c.woken_at is null or c.woken_at < now() - interval '30 minutes')
    returning c.id, c.wake_token, c.wake_environment;
end;
$$;
revoke execute on function claim_phone_wakes(uuid[]) from public, anon, authenticated;
grant execute on function claim_phone_wakes(uuid[]) to service_role;

-- A phone has sent its calendars: its address kept, and whether being woken was why.
create or replace function phone_sent(p_connection_id uuid, p_token text, p_woken boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_token is not null then
    -- One phone, one owner: signed in on it as someone else, it is theirs.
    update calendar_connections c
    set wake_token = null, wake_environment = null
    where c.wake_token = p_token and c.id <> p_connection_id;
    update calendar_connections c
    set wake_token = p_token, wake_environment = null
    where c.id = p_connection_id and c.wake_token is distinct from p_token;
  end if;
  if p_woken then
    update calendar_connections c set wake_answered_at = now()
    where c.id = p_connection_id and c.woken_at is not null;
  end if;
end;
$$;
revoke execute on function phone_sent(uuid, text, boolean) from public, anon, authenticated;
grant execute on function phone_sent(uuid, text, boolean) to service_role;

-- One more kind of notification, with its own switch, and its two wordings.
alter table push_settings drop constraint if exists push_settings_off_check;
alter table push_settings add constraint push_settings_off_check check (off <@ array[
  'vote_invited', 'vote_decided', 'event_changed', 'group_invitation', 'deadline_near',
  'calendar_outdated']::text[]);

alter table push_queue drop constraint if exists push_queue_kind_check;
alter table push_queue add constraint push_queue_kind_check check (kind in
  ('vote_invited', 'vote_decided', 'event_changed', 'group_invitation', 'deadline_near',
   'calendar_outdated'));

alter table push_queue drop constraint if exists push_queue_topic_check;
alter table push_queue add constraint push_queue_topic_check check (topic in
  ('invited', 'decided', 'no_date', 'choose', 'reopened', 'moved', 'cancelled',
   'group_invitation', 'deadline', 'new_dates', 'reminder', 'week_clash', 'week_cancelled',
   'rule_check', 'rule_ask', 'rule_tell', 'rule_turned', 'rule_weather', 'rule_nudge',
   'share_ask', 'share_yes', 'calendar_open', 'calendar_reconnect'));

-- Asks the owners of calendars that were needed and never came to open the app.
create or replace function ask_to_open()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_one record;
  v_asked integer := 0;
begin
  -- By day only: somebody may well plan at night.
  if extract(hour from now() at time zone 'Europe/Copenhagen') not between 9 and 20 then
    return 0;
  end if;

  for v_one in
    with old as (
      update calendar_connections c
      set open_asked_at = now()
      where c.status = 'connected'
        and (c.provider = 'device' or c.needs_reconnect)
        and c.needed_at > now() - interval '1 day'
        -- Woken when it was needed, it has had its time to answer.
        and c.needed_at < now() - interval '10 minutes'
        and c.last_synced_at < now() - interval '2 days'
        and (c.open_asked_at is null or c.open_asked_at < c.last_synced_at)
        and exists (select 1 from push_devices d where d.profile_id = c.profile_id)
        -- An iPad left in a drawer is no reason to disturb somebody whose phone is up to date.
        and not (c.provider = 'device' and exists (
          select 1 from calendar_connections o
          where o.profile_id = c.profile_id and o.provider = 'device' and o.id <> c.id
            and o.last_synced_at > now() - interval '2 days'
        ))
      returning c.profile_id, c.provider, c.last_synced_at
    )
    -- One each, however many are old: the phone's first, as opening the app is all it takes.
    select distinct on (o.profile_id) o.profile_id, o.provider, o.last_synced_at
    from old o
    where not exists (
      select 1 from push_settings s
      where s.profile_id = o.profile_id and 'calendar_outdated' = any (s.off)
    )
    order by o.profile_id, (o.provider = 'device') desc, o.last_synced_at
  loop
    insert into push_queue (profile_id, kind, topic, week_at)
    values (
      v_one.profile_id, 'calendar_outdated',
      case when v_one.provider = 'device' then 'calendar_open' else 'calendar_reconnect' end,
      v_one.last_synced_at
    );
    v_asked := v_asked + 1;
  end loop;
  return v_asked;
end;
$$;
revoke execute on function ask_to_open() from public, anon, authenticated;

select cron.schedule('ask-to-open', '7,22,37,52 * * * *', $job$ select ask_to_open(); $job$);
