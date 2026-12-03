-- Weekly meetings (#94): an agreed event whose settings say `repeat` comes
-- back every week at the same local time. Each coming week it is checked
-- against everyone's calendar (calendar-sync's scheduled run, _shared/series.ts):
-- who can't make it, whether it is called off, and whether the group was told.
-- Only weeks with something to say are stored; a week with no row is on.

create table if not exists event_series_weeks (
  proposal_id uuid not null references event_proposals (id) on delete cascade,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  -- The required people who can't make this week, as checked last.
  cant uuid[] not null default '{}',
  -- Called off: the series' clash rule is "cancel" and too few could come.
  cancelled boolean not null default false,
  -- The group was told of this week (a clash, or that it is called off).
  told_at timestamptz,
  checked_at timestamptz not null default now(),
  primary key (proposal_id, starts_at),
  check (ends_at > starts_at)
);

alter table event_series_weeks enable row level security;

comment on table event_series_weeks is
  'The weeks of a weekly event (#94) with something to say: who cannot make it, or that it is called off. A week with no row is on for everyone.';

-- When a series was last checked, so a run every 15 minutes looks at each about hourly.
alter table event_proposals add column if not exists series_checked_at timestamptz;

-- A week's notification needs its date: which week can't be met, or is off.
alter table push_queue add column if not exists week_at timestamptz;

-- The queue's topics, with the weekly ones added (the constraint is replaced
-- whole, as remind_voters did for `reminder`).
do $$
declare
  v_name text;
begin
  select conname into v_name
  from pg_constraint
  where conrelid = 'public.push_queue'::regclass
    and contype = 'c'
    and pg_get_constraintdef(oid) like '%topic%';
  if v_name is null then
    raise exception 'event_series_weeks: push_queue has no check on topic to replace';
  end if;
  execute format('alter table push_queue drop constraint %I', v_name);
end;
$$;

alter table push_queue add constraint push_queue_topic_check check (topic in
  ('invited', 'decided', 'no_date', 'choose', 'reopened', 'moved', 'cancelled',
   'group_invitation', 'deadline', 'new_dates', 'reminder', 'week_clash', 'week_cancelled'));
