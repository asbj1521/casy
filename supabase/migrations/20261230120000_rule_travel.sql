-- Rules 7c (#305, docs/rules-plan.md): how long it takes to get there, in a
-- person's own rules ("over 40 minutes away only at weekends").
--
-- personal_rules.travel_by: how they get around, picked once under Dine regler
-- when a rule needs it. Where they set out from is the town they picked for the
-- weather (`town`). Goes with the row, as their rules do.
--
-- travel_reads: one row per plan, town and way looked up: a keyed hash of them
-- and the shortest and longest it may take, null when it couldn't be told.
-- Neither the place, the town nor anybody's id can be read from it. Deleted
-- after 7 days: Apple, whose map says how long it takes, lets it be kept only
-- for a short while.
--
-- Safe to run twice.

do $$
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'personal_rules' and column_name = 'town'
  ) then
    raise exception 'personal_rules.town is missing: apply 20261226120000_rule_weather first';
  end if;
end $$;

alter table personal_rules add column if not exists travel_by text
  check (travel_by is null or travel_by in ('car', 'transit', 'bike'));
comment on column personal_rules.travel_by is
  'How they get around (#305): car, transit or bike, for rules about how long it takes to get there. Null until picked.';

create table if not exists travel_reads (
  id text primary key check (char_length(id) between 20 and 100),
  shortest smallint check (shortest between 0 and 1440),
  longest smallint check (longest between 0 and 1440),
  read_at timestamptz not null default now(),
  check ((shortest is null) = (longest is null) and (shortest is null or shortest <= longest))
);

create index if not exists travel_reads_read_at_idx on travel_reads (read_at);

-- As every table: no policies, so only the functions reach it.
alter table travel_reads enable row level security;

comment on table travel_reads is
  'How long it takes to a plan''s place, for the rules that ask (#305): a keyed hash, and the shortest and longest minutes. No text, nobody''s id. Kept 7 days.';

-- Every night (UTC, beside the other cleanup). Scheduling under a name it
-- already has replaces that job.
select cron.schedule(
  'travel-reads-7-days',
  '5 3 * * *',
  $job$ delete from public.travel_reads where read_at < now() - interval '7 days'; $job$
);
