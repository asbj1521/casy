-- Rules 8 (#299, docs/rules-plan.md): "if we haven't met for a month, find a date".
--
-- rule_nudges: when someone was last told that it has been a while since a
-- group of theirs met, so they are told once and then left alone for as long
-- again. Theirs only. Goes when they leave the group, and after a year (the
-- longest such a rule can wait).
--
-- One more notification (rule_nudge). The rule itself is its switch: it is
-- asked for word by word, so no kind in Settings turns it off.
--
-- Safe to run twice.

do $$
begin
  if to_regclass('public.group_members') is null or to_regclass('public.push_devices') is null then
    raise exception 'group_members or push_devices is missing';
  end if;
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'push_queue' and column_name = 'week_at'
  ) then
    raise exception 'push_queue.week_at is missing: apply 20261204120000_event_series_weeks first';
  end if;
  if to_regclass('public.forecasts') is null then
    raise exception 'forecasts is missing: apply 20261226120000_rule_weather first';
  end if;
end $$;

create table if not exists rule_nudges (
  group_id uuid not null,
  profile_id uuid not null,
  told_at timestamptz not null default now(),
  primary key (group_id, profile_id),
  foreign key (group_id, profile_id) references group_members (group_id, profile_id) on delete cascade
);
create index if not exists rule_nudges_profile_idx on rule_nudges (profile_id);

-- As every table: no policies, so only the functions reach it.
alter table rule_nudges enable row level security;
comment on table rule_nudges is
  'When a rule of someone''s own last told them it has been a while since a group met (#299). Theirs only. Deleted after a year, and when they leave the group.';

alter table push_queue drop constraint if exists push_queue_topic_check;
alter table push_queue add constraint push_queue_topic_check check (topic in
  ('invited', 'decided', 'no_date', 'choose', 'reopened', 'moved', 'cancelled',
   'group_invitation', 'deadline', 'new_dates', 'reminder', 'week_clash', 'week_cancelled',
   'rule_check', 'rule_ask', 'rule_tell', 'rule_turned', 'rule_weather', 'rule_nudge'));

-- Told now, unless it was after p_told_before or there is no phone to tell.
-- p_day is the midnight of the day found, kept in week_at; null for none found.
create or replace function nudge_rule_owner(
  p_profile_id uuid,
  p_group_id uuid,
  p_day timestamptz,
  p_told_before timestamptz
) returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from push_devices where profile_id = p_profile_id) then return false; end if;
  insert into rule_nudges as n (group_id, profile_id, told_at)
  values (p_group_id, p_profile_id, now())
  on conflict (group_id, profile_id) do update set told_at = now()
    where n.told_at <= p_told_before;
  if not found then return false; end if;
  insert into push_queue (profile_id, kind, topic, group_id, week_at)
  values (p_profile_id, 'event_changed', 'rule_nudge', p_group_id, p_day);
  return true;
end;
$$;
revoke execute on function nudge_rule_owner(uuid, uuid, timestamptz, timestamptz) from public, anon, authenticated;
grant execute on function nudge_rule_owner(uuid, uuid, timestamptz, timestamptz) to service_role;

select cron.schedule(
  'rule-nudges-1-year',
  '3 3 * * *',
  $job$ delete from public.rule_nudges where told_at < now() - interval '366 days'; $job$
);
