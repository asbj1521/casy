-- Sharing calendars with a friend (#306): one yes, both ways. One row per
-- pair, the smaller id first, so neither can have a yes the other lacks.
-- Asked until agreed_at is set; a no is declined_at, which only stops the
-- same question for 30 days and is never told (see _shared/calendarShares.ts).
-- It ends with the friendship, a block or either account.
do $$
begin
  if to_regclass('public.friends') is null or to_regclass('public.blocked_people') is null then
    raise exception 'friends or blocked_people is missing: apply the earlier migrations first';
  end if;
  if to_regnamespace('cron') is null then
    raise exception 'pg_cron is missing: apply 20261008130000_cleanup_schedule first';
  end if;
end $$;

create table if not exists calendar_shares (
  a uuid not null references auth.users (id) on delete cascade,
  b uuid not null references auth.users (id) on delete cascade,
  asked_by uuid not null references auth.users (id) on delete cascade,
  asked_at timestamptz not null default now(),
  agreed_at timestamptz,
  declined_at timestamptz,
  primary key (a, b),
  check (a < b),
  check (asked_by in (a, b)),
  check (agreed_at is null or declined_at is null)
);

create index if not exists calendar_shares_b_idx on calendar_shares (b);
create index if not exists calendar_shares_asked_idx on calendar_shares (asked_by, asked_at);

comment on table calendar_shares is
  'Friends who said yes to seeing when each other are busy (#306), and the questions still open. Members of a group see each other without it.';

alter table calendar_shares enable row level security;

-- However a friendship ends (removed, or by a block), the sharing ends with it.
create or replace function end_calendar_share() returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_table_name = 'friends' then
    delete from calendar_shares
    where a = least(old.profile_id, old.friend_id) and b = greatest(old.profile_id, old.friend_id);
    return old;
  end if;
  delete from calendar_shares
  where a = least(new.blocker_id, new.blocked_id) and b = greatest(new.blocker_id, new.blocked_id);
  return new;
end;
$$;

revoke execute on function end_calendar_share() from public, anon, authenticated;

drop trigger if exists friends_end_calendar_share on friends;
create trigger friends_end_calendar_share
  after delete on friends
  for each row execute function end_calendar_share();

drop trigger if exists blocked_people_end_calendar_share on blocked_people;
create trigger blocked_people_end_calendar_share
  after insert on blocked_people
  for each row execute function end_calendar_share();

-- A question nobody said yes to is kept 30 days.
select cron.schedule(
  'calendar-shares-cleanup',
  '25 3 * * *',
  $$delete from public.calendar_shares where agreed_at is null and asked_at < now() - interval '30 days'$$
);
