-- Rules 3b (#301, docs/rules-plan.md): a named thing in your own calendar
-- ("not the day after a night shift").
--
-- personal_rules.named: when the things someone's own rules ask about are,
-- as their phone found them: { "<what is asked>": [[from, to], ...] } in
-- minutes since 1970. Times only, never a title. Read and written only by the
-- functions for its owner's rules; replaced whole on every send, cut to what
-- the rules still ask when they change, and emptied 30 days after the last send.
--
-- Safe to run twice.

do $$
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'personal_rules' and column_name = 'states'
  ) then
    raise exception 'personal_rules.states is missing: apply 20261222120000_rule_states first';
  end if;
end $$;

alter table personal_rules
  add column if not exists named jsonb not null default '{}'::jsonb,
  add column if not exists named_at timestamptz;

alter table personal_rules drop constraint if exists personal_rules_named_check;
alter table personal_rules add constraint personal_rules_named_check
  check (jsonb_typeof(named) = 'object');

comment on column personal_rules.named is
  'When the things the person''s own rules ask about are in their calendar (#301), found on their phone: times only, by what is asked. Theirs only.';
comment on column personal_rules.named_at is
  'When the phone last sent named; emptied 30 days after.';

-- Every night (UTC, beside the other cleanup). Scheduling under a name it
-- already has replaces that job.
select cron.schedule(
  'rule-times-30-days',
  '57 2 * * *',
  $job$ update public.personal_rules set named = '{}'::jsonb, named_at = null
        where named_at < now() - interval '30 days'; $job$
);
