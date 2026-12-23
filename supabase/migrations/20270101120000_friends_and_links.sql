-- Sharing calendars with a friend, the rest of it (#306, steps 4 to 6):
--
-- 1. Whoever asked is told of a yes, and the notification says whose, so it
--    can open the shared calendar with just the two of them. A no and a stop
--    are still never told.
-- 2. A friend link can carry the yes to sharing too. Only links made with the
--    text that says so (`shares`), and only for the first to use one that way
--    (`share_used`): a link works for a week for anyone who has it, so one
--    passed on must never show a stranger when you are busy. Who used it isn't
--    kept.
--
-- Safe to run twice.

do $$
begin
  if to_regclass('public.calendar_shares') is null then
    raise exception 'calendar_shares is missing: apply 20261231120000_calendar_shares first';
  end if;
  if to_regprocedure('push_on_share_ask()') is null then
    raise exception 'push_on_share_ask is missing: apply 20261231130000_calendar_share_asks first';
  end if;
  if to_regclass('public.friend_links') is null then
    raise exception 'friend_links is missing: apply 20261105140000_friend_links first';
  end if;
end $$;

alter table friend_links add column if not exists shares boolean not null default false;
alter table friend_links add column if not exists share_used boolean not null default false;
comment on column friend_links.shares is
  'Made with the text that says a yes also shares calendars (#306). Older links make friends only.';
comment on column friend_links.share_used is
  'Somebody has shared calendars by this link: anyone after them is a friend who asks.';

-- The friend a notification is about.
alter table push_queue
  add column if not exists friend_id uuid references auth.users (id) on delete cascade;

alter table push_queue drop constraint if exists push_queue_topic_check;
alter table push_queue add constraint push_queue_topic_check check (topic in
  ('invited', 'decided', 'no_date', 'choose', 'reopened', 'moved', 'cancelled',
   'group_invitation', 'deadline', 'new_dates', 'reminder', 'week_clash', 'week_cancelled',
   'rule_check', 'rule_ask', 'rule_tell', 'rule_turned', 'rule_weather', 'rule_nudge',
   'share_ask', 'share_yes'));

-- The yes to whoever asked: said in Venner, or by their friend link (a row that
-- is agreed from the start). Under the same switch as being asked.
create or replace function push_on_share_yes()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_friend uuid := case when new.asked_by = new.a then new.b else new.a end;
begin
  if new.agreed_at is null then return new; end if;
  if tg_op = 'UPDATE' and old.agreed_at is not null then return new; end if;
  -- As push_enqueue() does: only with a phone that said yes and the kind on.
  if not exists (select 1 from push_devices where profile_id = new.asked_by) then return new; end if;
  if exists (
    select 1 from push_settings
    where profile_id = new.asked_by and 'group_invitation' = any (off)
  ) then
    return new;
  end if;
  insert into push_queue (profile_id, kind, topic, friend_id, actor_name)
  values (
    new.asked_by, 'group_invitation', 'share_yes', v_friend,
    (select display_name from profiles where id = v_friend)
  );
  return new;
-- Telling people is a courtesy: whatever goes wrong here, the yes stands.
exception when others then
  raise warning 'push_on_share_yes failed: %', sqlerrm;
  return new;
end;
$$;
revoke execute on function push_on_share_yes() from public, anon, authenticated;

drop trigger if exists push_calendar_shares_yes on calendar_shares;
create trigger push_calendar_shares_yes
  after insert or update on calendar_shares
  for each row execute function push_on_share_yes();
