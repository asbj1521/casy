-- Rules 6 (#297, docs/rules-plan.md): the weather in a person's own rules.
--
-- personal_rules.town: the town they picked, by its id in _shared/towns.ts.
-- Never an address. Goes with the row, as their rules do.
--
-- forecasts: MET Norway's forecast for a town, shared by everyone who picked
-- it, so nothing here is about anybody. One row a town, written over; a town
-- nobody asks about any more is cleared after 30 days.
--
-- One more notification (rule_weather), under the same switch as the others.
--
-- Safe to run twice.

do $$
begin
  if to_regclass('public.event_rule_answers') is null then
    raise exception 'event_rule_answers is missing: apply 20261225120000_rule_questions first';
  end if;
end $$;

alter table personal_rules add column if not exists town text
  check (town is null or char_length(town) between 1 and 40);
comment on column personal_rules.town is
  'The town picked for the weather in their rules (#297), by its id in _shared/towns.ts. Never an address.';

create table if not exists forecasts (
  town text primary key check (char_length(town) between 1 and 40),
  hours jsonb not null default '[]'::jsonb,
  -- When it was got; null while asking has only failed.
  fetched_at timestamptz,
  -- Not asked for again before this.
  again_at timestamptz not null,
  -- Last-Modified as MET sent it, sent back so an unchanged one isn't sent twice.
  made text
);

-- As every table: no policies, so only the functions reach it.
alter table forecasts enable row level security;
comment on table forecasts is
  'Weather forecasts by town (#297), from MET Norway (CC BY 4.0). About nobody. Cleared 30 days after a town was last asked for.';

alter table event_rule_alerts drop constraint if exists event_rule_alerts_stage_check;
alter table event_rule_alerts add constraint event_rule_alerts_stage_check
  check (stage in ('vote', 'agreed', 'ask', 'tell', 'turned', 'weather'));

alter table push_queue drop constraint if exists push_queue_topic_check;
alter table push_queue add constraint push_queue_topic_check check (topic in
  ('invited', 'decided', 'no_date', 'choose', 'reopened', 'moved', 'cancelled',
   'group_invitation', 'deadline', 'new_dates', 'reminder', 'week_clash', 'week_cancelled',
   'rule_check', 'rule_ask', 'rule_tell', 'rule_turned', 'rule_weather'));

select cron.schedule(
  'forecasts-30-days',
  '1 3 * * *',
  $job$ delete from public.forecasts where again_at < now() - interval '30 days'; $job$
);
