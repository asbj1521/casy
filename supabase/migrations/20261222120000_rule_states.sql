-- Rules 2 (#293, docs/rules-plan.md): who is coming, and states told once.
--
-- personal_rules.states: what no calendar holds ("exams", "the children are
-- here"), by a name the person gives it, with its days as the tests of a rule.
-- In a column of its own, as `built` is, so an older app that saves its list
-- never drops it. It can say something about health or family: read and
-- written only by the account function for its owner, used by group searches
-- only for the times a rule gives, and its days are deleted once they have
-- passed (calendar-sync/states.ts, which finds its work by states_end).
--
-- event_rule_alerts: that someone was told their own rule no longer fits who
-- is coming to an event, so they are told once and not at every answer.
--
-- Safe to run twice.

do $$
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'personal_rules' and column_name = 'built'
  ) then
    raise exception 'personal_rules.built is missing: apply 20261221120000_built_rules first';
  end if;
  if to_regprocedure('push_enqueue(uuid, text, text, uuid, uuid, text)') is null then
    raise exception 'push_enqueue is missing: apply 20261030130000_push_notifications first';
  end if;
end $$;

alter table personal_rules
  add column if not exists states jsonb not null default '[]'::jsonb,
  add column if not exists states_end date;

alter table personal_rules drop constraint if exists personal_rules_states_check;
alter table personal_rules add constraint personal_rules_states_check
  check (jsonb_typeof(states) = 'array' and jsonb_array_length(states) <= 20
    and octet_length(states::text) < 32768);

create index if not exists personal_rules_states_end_idx
  on personal_rules (states_end) where states_end is not null;

comment on column personal_rules.states is
  'States told once (#293): a name and its days, for the person''s own rules. May concern health or family. Theirs only, through the account function; days that have passed are deleted.';
comment on column personal_rules.states_end is
  'The first day something in states is over, for the scheduled clean-up.';

create table if not exists event_rule_alerts (
  proposal_id uuid not null references event_proposals (id) on delete cascade,
  profile_id uuid not null references auth.users (id) on delete cascade,
  -- While the vote is open, and again once its date is found.
  stage text not null check (stage in ('vote', 'agreed')),
  told_at timestamptz not null default now(),
  primary key (proposal_id, profile_id, stage)
);
alter table event_rule_alerts enable row level security;
comment on table event_rule_alerts is
  'Who was told that their own rule no longer fits who is coming (#293), once per event and stage. RLS denies all client-side access.';

-- The queue's topics, with the new one added (the constraint is replaced
-- whole, as event_series_weeks did).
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
    raise exception 'rule_states: push_queue has no check on topic to replace';
  end if;
  execute format('alter table push_queue drop constraint %I', v_name);
end;
$$;

alter table push_queue add constraint push_queue_topic_check check (topic in
  ('invited', 'decided', 'no_date', 'choose', 'reopened', 'moved', 'cancelled',
   'group_invitation', 'deadline', 'new_dates', 'reminder', 'week_clash', 'week_cancelled',
   'rule_check'));

-- Tells one person, once for each stage, with the names of who isn't coming.
create or replace function tell_rule_owner(
  p_proposal_id uuid,
  p_profile_id uuid,
  p_stage text,
  p_missing text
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
  perform push_enqueue(p_profile_id, 'event_changed', 'rule_check', p_proposal_id, null, p_missing);
  return true;
end;
$$;

revoke execute on function tell_rule_owner(uuid, uuid, text, text) from public, anon, authenticated;
grant execute on function tell_rule_owner(uuid, uuid, text, text) to service_role;
