-- Rules 5 (#296, docs/rules-plan.md): rules that ask you, and rules that tell you.
--
-- event_rule_answers: what someone answered to a question of their own ("have
-- you been paid?") about one date of one event. Theirs only, never shown to
-- anyone. Deleted 30 days after the date, and with the event.
--
-- Two more notifications (rule_ask, rule_tell, and rule_turned for a rule that
-- no longer fits for another reason than who comes), under the switch the rule
-- check already has, and a job that looks once a day at the dates coming closer.
--
-- Safe to run twice.

do $$
begin
  if to_regclass('public.event_rule_alerts') is null then
    raise exception 'event_rule_alerts is missing: apply 20261222120000_rule_states first';
  end if;
end $$;

create table if not exists event_rule_answers (
  profile_id uuid not null references auth.users (id) on delete cascade,
  date_id uuid not null references event_proposal_dates (id) on delete cascade,
  question text not null check (char_length(question) between 1 and 120),
  yes boolean not null,
  answered_at timestamptz not null default now(),
  primary key (profile_id, date_id, question)
);
create index if not exists event_rule_answers_date_idx on event_rule_answers (date_id);

-- As every table: no policies, so only the functions reach it.
alter table event_rule_answers enable row level security;
comment on table event_rule_answers is
  'What a person answered to a question in a rule of their own, for one date (#296). Theirs only. Deleted 30 days after the date.';

-- What someone was told, once each: beside the vote and the agreed date, the
-- question (ask), what they wanted to know (tell) and a rule that turned (turned).
alter table event_rule_alerts drop constraint if exists event_rule_alerts_stage_check;
alter table event_rule_alerts add constraint event_rule_alerts_stage_check
  check (stage in ('vote', 'agreed', 'ask', 'tell', 'turned'));

alter table push_queue drop constraint if exists push_queue_topic_check;
alter table push_queue add constraint push_queue_topic_check check (topic in
  ('invited', 'decided', 'no_date', 'choose', 'reopened', 'moved', 'cancelled',
   'group_invitation', 'deadline', 'new_dates', 'reminder', 'week_clash', 'week_cancelled',
   'rule_check', 'rule_ask', 'rule_tell', 'rule_turned'));

-- The same function with what to say; without it, as before.
drop function if exists tell_rule_owner(uuid, uuid, text, text);
create or replace function tell_rule_owner(
  p_proposal_id uuid,
  p_profile_id uuid,
  p_stage text,
  p_missing text,
  p_topic text default 'rule_check'
) returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into event_rule_alerts (proposal_id, profile_id, stage)
  values (p_proposal_id, p_profile_id, p_stage)
  on conflict do nothing;
  if not found then return false; end if;
  perform push_enqueue(p_profile_id, 'event_changed', p_topic, p_proposal_id, null, p_missing);
  return true;
end;
$$;
revoke execute on function tell_rule_owner(uuid, uuid, text, text, text) from public, anon, authenticated;
grant execute on function tell_rule_owner(uuid, uuid, text, text, text) to service_role;

-- Once a day the rules-check function looks at the agreed dates coming closer.
create or replace function rules_check_kick()
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform net.http_post(
    url := replace(
      (select decrypted_secret from vault.decrypted_secrets where name = 'calendar_sync_url'),
      '/calendar-sync', '/rules-check'
    ),
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-sync-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'calendar_sync_secret')
    ),
    body := '{}'::jsonb
  );
end;
$$;
revoke execute on function rules_check_kick() from public, anon, authenticated;

-- 15:20 UTC: late afternoon in Denmark, in time for the evening and tomorrow.
select cron.schedule('rules-check', '20 15 * * *', $job$ select rules_check_kick(); $job$);

select cron.schedule(
  'event-rule-answers-30-days',
  '59 2 * * *',
  $job$
    delete from public.event_rule_answers a using public.event_proposal_dates d
    where d.id = a.date_id and d.ends_at < now() - interval '30 days';
  $job$
);
