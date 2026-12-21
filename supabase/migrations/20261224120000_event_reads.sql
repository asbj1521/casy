-- Rules 4 (#295, docs/rules-plan.md): what a plan is, for the rules that ask
-- ("dinner only at weekends", "only if it's free").
--
-- event_reads: one row per thing asked of one plan: a keyed hash of the
-- question and the plan's words, and the AI's answer (yes, no or can't tell).
-- Neither the plan nor the rule can be read from it, nor whose they are. So
-- the same plan is not read twice. Deleted 30 days after the answer.
--
-- Safe to run twice.

create table if not exists event_reads (
  id text primary key check (char_length(id) between 20 and 100),
  answer text not null check (answer in ('yes', 'no', 'unknown')),
  read_at timestamptz not null default now()
);

create index if not exists event_reads_read_at_idx on event_reads (read_at);

-- As every table: no policies, so only the functions reach it.
alter table event_reads enable row level security;

comment on table event_reads is
  'What the AI answered about a plan for the rules that ask (#295): a keyed hash and yes, no or unknown. No text, nobody''s id. Kept 30 days.';

-- Every night (UTC, beside the other cleanup). Scheduling under a name it
-- already has replaces that job.
select cron.schedule(
  'event-reads-30-days',
  '58 2 * * *',
  $job$ delete from public.event_reads where read_at < now() - interval '30 days'; $job$
);
