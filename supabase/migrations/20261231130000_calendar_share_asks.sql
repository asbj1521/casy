-- Being asked to share calendars with a friend (#306, step 3): a notification
-- to whoever is asked, and both of them told live when something about it
-- changes. Never a no: only whoever said it hears of it, as whoever asked
-- keeps seeing that they have.
--
-- Safe to run twice.

do $$
begin
  if to_regclass('public.calendar_shares') is null then
    raise exception 'calendar_shares is missing: apply 20261231120000_calendar_shares first';
  end if;
  if to_regclass('public.event_decline_reasons') is null then
    raise exception 'event_decline_reasons is missing: apply 20261218120000_decline_reasons first';
  end if;
  if to_regclass('public.rule_nudges') is null then
    raise exception 'rule_nudges is missing: apply 20261229120000_rule_nudges first';
  end if;
end $$;

-- One more notification, under the switch for invitations.
alter table push_queue drop constraint if exists push_queue_topic_check;
alter table push_queue add constraint push_queue_topic_check check (topic in
  ('invited', 'decided', 'no_date', 'choose', 'reopened', 'moved', 'cancelled',
   'group_invitation', 'deadline', 'new_dates', 'reminder', 'week_clash', 'week_cancelled',
   'rule_check', 'rule_ask', 'rule_tell', 'rule_turned', 'rule_weather', 'rule_nudge',
   'share_ask'));

-- A question is a new row; one nobody may see (whoever asked is blocked) has its no already.
create or replace function push_on_share_ask()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.agreed_at is null and new.declined_at is null then
    perform push_enqueue(
      case when new.asked_by = new.a then new.b else new.a end,
      'group_invitation', 'share_ask', null, null,
      (select display_name from profiles where id = new.asked_by)
    );
  end if;
  return new;
exception when others then
  raise warning 'push_on_share_ask failed: %', sqlerrm;
  return new;
end;
$$;
revoke execute on function push_on_share_ask() from public, anon, authenticated;

drop trigger if exists push_calendar_shares on calendar_shares;
create trigger push_calendar_shares
  after insert on calendar_shares
  for each row execute function push_on_share_ask();

-- Live, for both, but a no only to whoever said it.
create or replace function pulse_calendar_share()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  r record;
  v_other uuid;
begin
  if tg_op = 'DELETE' then r := old; else r := new; end if;
  v_other := case when r.asked_by = r.a then r.b else r.a end;
  if r.declined_at is null then
    perform pulse_people(array[r.a, r.b]);
  elsif tg_op = 'UPDATE' then
    perform pulse_people(array[v_other]);
  else
    perform pulse_people(array[r.asked_by]);
  end if;
  return null;
-- Telling people is a courtesy: whatever goes wrong here, the write stands.
exception when others then
  raise warning 'pulse_calendar_share failed: %', sqlerrm;
  return null;
end;
$$;
revoke execute on function pulse_calendar_share() from public, anon, authenticated;

drop trigger if exists pulse_calendar_shares on calendar_shares;
create trigger pulse_calendar_shares
  after insert or update or delete on calendar_shares
  for each row execute function pulse_calendar_share();

-- live_pulse() as before, with who you share with, have asked or are asked by.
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
    ), ''),
    -- Sharing calendars (#306), only as this person is shown it: a no isn't told to whoever asked.
    coalesce((
      select string_agg(row(s.a, s.b, s.asked_by, s.agreed_at)::text, ','
                        order by s.a, s.b)
      from calendar_shares s
      where p_profile_id in (s.a, s.b)
        and not (s.declined_at is not null and s.asked_by <> p_profile_id)
    ), '')
  ));
$$;

revoke execute on function live_pulse(uuid) from public, anon, authenticated;
grant execute on function live_pulse(uuid) to service_role;
