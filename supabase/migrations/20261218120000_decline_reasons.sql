-- Why someone can't (#66, part 4): after saying no to dates in a vote, a person
-- may tell whoever suggested them why: a kind ("work") and, if they want, one
-- short line they approved. One per person per event. Only the suggester and
-- the person themself get to read it (events/list.ts); never the group. What
-- they wrote or said to the AI to get that line is stored nowhere.
--
-- Goes with the event, with the person's place in it, with their account, and
-- whenever they take it back.
--
-- Deploy before the functions: events' list reads the table.
-- Safe to run twice.

do $$
begin
  if to_regclass('public.event_invitees') is null then
    raise exception 'event_invitees is missing';
  end if;
  if to_regprocedure('public.pulse_people(uuid[])') is null then
    raise exception 'pulse_people is missing: apply 20261006120000_live_push.sql first';
  end if;
end $$;

create table if not exists event_decline_reasons (
  proposal_id uuid not null,
  profile_id uuid not null references auth.users (id) on delete cascade,
  kind text not null
    check (kind in ('work', 'family', 'travel', 'early', 'late', 'rest', 'other')),
  line text check (char_length(line) between 1 and 80),
  updated_at timestamptz not null default now(),
  primary key (proposal_id, profile_id),
  foreign key (proposal_id, profile_id)
    references event_invitees (proposal_id, profile_id) on delete cascade
);

create index if not exists event_decline_reasons_profile_id_idx
  on event_decline_reasons (profile_id);

comment on table event_decline_reasons is
  'Why someone can''t make a vote''s dates (#66): a kind and a short line they approved, for the suggester alone. Deleted with the event, or when they take it back.';

-- Like every table: the browser reads and writes nothing; the functions do.
alter table event_decline_reasons enable row level security;

-- Live: the suggester's open page learns of it. Only those who may read a
-- reason are told, so nobody else can see that one was given.
create or replace function pulse_decline_reason()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  r record;
begin
  if tg_op = 'DELETE' then r := old; else r := new; end if;
  perform pulse_people(array[
    r.profile_id,
    (select created_by from event_proposals where id = r.proposal_id)
  ]);
  return null;
-- Telling people is a courtesy: whatever goes wrong here, the write stands.
exception when others then
  raise warning 'pulse_decline_reason failed: %', sqlerrm;
  return null;
end;
$$;

revoke execute on function pulse_decline_reason() from public, anon, authenticated;

drop trigger if exists pulse_event_decline_reasons on event_decline_reasons;
create trigger pulse_event_decline_reasons
  after insert or update or delete on event_decline_reasons
  for each row execute function pulse_decline_reason();

-- live_pulse() as before, with the reasons this person may read.
create or replace function live_pulse(p_profile_id uuid)
returns text
language sql
stable
set search_path = public
as $$
  with my_groups as (
    select group_id from group_members where profile_id = p_profile_id
  ),
  open_events as (
    select p.id, p.status, p.updated_at
    from event_proposals p
    where p.group_id in (select group_id from my_groups)
      and p.status in ('pending', 'scheduled')
  )
  select md5(concat_ws('|',
    coalesce((
      select string_agg(row(g.id, g.name)::text, ',' order by g.id)
      from friend_groups g
      where g.id in (select group_id from my_groups)
    ), ''),
    coalesce((
      select string_agg(row(m.group_id, m.profile_id, pr.display_name)::text, ','
                        order by m.group_id, m.profile_id)
      from group_members m
      left join profiles pr on pr.id = m.profile_id
      where m.group_id in (select group_id from my_groups)
    ), ''),
    coalesce((
      select string_agg(row(i.group_id, i.profile_id, i.status)::text, ','
                        order by i.group_id, i.profile_id)
      from group_invitations i
      where i.group_id in (select group_id from my_groups) or i.profile_id = p_profile_id
    ), ''),
    coalesce((
      select string_agg(row(e.id, e.status, e.updated_at)::text, ',' order by e.id)
      from open_events e
    ), ''),
    coalesce((
      select string_agg(row(d.id, d.declined_at)::text, ',' order by d.id)
      from event_proposal_dates d
      where d.proposal_id in (select id from open_events)
    ), ''),
    coalesce((
      select string_agg(row(v.proposal_id, v.profile_id)::text, ','
                        order by v.proposal_id, v.profile_id)
      from event_invitees v
      where v.proposal_id in (select id from open_events)
    ), ''),
    coalesce((
      select string_agg(row(r.date_id, r.profile_id, r.response)::text, ','
                        order by r.date_id, r.profile_id)
      from event_responses r
      join event_proposal_dates d on d.id = r.date_id
      where d.proposal_id in (select id from open_events)
    ), ''),
    coalesce((
      select string_agg(row(w.proposal_id, w.added, w.gone_at)::text, ',' order by w.proposal_id)
      from calendar_event_writes w
      where w.profile_id = p_profile_id
    ), ''),
    -- Why someone can't (#66): only in the pulse of whoever may read it.
    coalesce((
      select string_agg(row(x.proposal_id, x.profile_id, x.kind, x.line)::text, ','
                        order by x.proposal_id, x.profile_id)
      from event_decline_reasons x
      join event_proposals p on p.id = x.proposal_id
      where x.proposal_id in (select id from open_events)
        and (x.profile_id = p_profile_id or p.created_by = p_profile_id)
    ), '')
  ));
$$;

revoke execute on function live_pulse(uuid) from public, anon, authenticated;
grant execute on function live_pulse(uuid) to service_role;
