-- Asking to be friends, with or without a group, and adding a friend to a group
-- (#334). The question is the one in calendar_shares; anyone who can be found may
-- be asked now (_shared/calendarShares.ts), and it can carry a group: one yes makes
-- two people friends and puts the one asked in it.
--
-- A friend is added to a group at once, and told. They are asked instead, by an
-- invitation as before, when they have left that group or said no to it, or haven't
-- been told yet that friends can do this (`profiles.findable_since`).
--
-- Safe to run twice.

do $$
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'profiles' and column_name = 'findable_since'
  ) then
    raise exception 'profiles.findable_since is missing: apply 20270109120000_find_people first';
  end if;
  if to_regprocedure('push_on_share_yes()') is null or to_regclass('public.blind_dates') is null then
    raise exception 'push_on_share_yes or blind_dates is missing: apply the earlier migrations first';
  end if;
end $$;

alter table calendar_shares
  add column if not exists group_id uuid references friend_groups (id) on delete set null;
comment on column calendar_shares.group_id is
  'The group whoever asked wants the other in (#334): a yes puts them in it.';

-- Taken back by whoever asked: neither of them sees it. The row stays its 30 days, or
-- taking back and asking again would tell the other each time, and get around a no.
alter table calendar_shares add column if not exists withdrawn_at timestamptz;
comment on column calendar_shares.withdrawn_at is
  'When whoever asked took the question back (#334); null while it stands.';

alter table group_members
  add column if not exists added_by uuid references auth.users (id) on delete set null;
comment on column group_members.added_by is
  'The friend who put them in the group (#334); null for those who joined themselves.';

-- 'left': they were in the group and went. Nobody puts them back without asking.
alter table group_invitations drop constraint if exists group_invitations_status_check;
alter table group_invitations add constraint group_invitations_status_check
  check (status in ('pending', 'declined', 'left'));
comment on table group_invitations is
  'Invitations to join a group, answered by the invited person. Declined rows block re-invites to that group until cleanup_old_data() deletes them, 6 months after they were sent; left rows (#334) say that the person must be asked, for as long as the group is there, and go when they join again.';

-- As before (reports_blocks), and somebody who left the group can be asked again.
create or replace function send_group_invitations(
  p_group_id uuid,
  p_inviter uuid,
  p_profile_ids uuid[],
  p_via_email boolean
)
returns int
language plpgsql
set search_path = public
as $$
declare
  v_to uuid[];
  sent int;
begin
  if not exists (
    select 1 from group_members where group_id = p_group_id and profile_id = p_inviter
  ) then
    raise exception 'You are not in that group.' using errcode = 'insufficient_privilege';
  end if;

  select array_agg(invitee) into v_to
  from (select distinct unnest(p_profile_ids) as invitee) as picked
  where invitee <> p_inviter
    and not exists (
      select 1 from group_members m where m.group_id = p_group_id and m.profile_id = invitee
    )
    and not exists (
      select 1 from blocked_people b where b.blocker_id = invitee and b.blocked_id = p_inviter
    )
    and (
      select count(*) from group_invitations i where i.profile_id = invitee and i.status = 'pending'
    ) < 20;

  -- Made anew, not changed, so they are told of it like of any other.
  delete from group_invitations
  where group_id = p_group_id and status = 'left' and profile_id = any (v_to);
  insert into group_invitations (group_id, profile_id, invited_by, via_email)
  select p_group_id, invitee, p_inviter, p_via_email from unnest(v_to) as t (invitee)
  on conflict (group_id, profile_id) do nothing;

  get diagnostics sent = row_count;
  return sent;
end;
$$;
revoke execute on function send_group_invitations(uuid, uuid, uuid[], boolean) from public, anon, authenticated;
grant execute on function send_group_invitations(uuid, uuid, uuid[], boolean) to service_role;

-- Puts a friend in a group, or asks them. `p_yes`: they have just said yes to it
-- themself, so nothing is asked, and they aren't told what they did. Answers
-- 'member' (was in it), 'added', 'invited' or 'no' (not friends, or whoever adds
-- them has left the group since). A full group is an error, said to whoever adds.
create or replace function add_friend_to_group(p_group_id uuid, p_by uuid, p_friend uuid, p_yes boolean)
returns text
language plpgsql
set search_path = public
as $$
begin
  if exists (select 1 from group_members where group_id = p_group_id and profile_id = p_friend) then
    return 'member';
  end if;
  if not exists (select 1 from group_members where group_id = p_group_id and profile_id = p_by)
    or not exists (select 1 from friend_groups where id = p_group_id and not hidden)
    or not exists (
      select 1 from calendar_shares
      where a = least(p_by, p_friend) and b = greatest(p_by, p_friend) and agreed_at is not null
    ) then
    return 'no';
  end if;
  if (select count(*) from group_members where group_id = p_group_id) >= 20 then
    raise exception 'This group is full (20 members).' using errcode = 'check_violation';
  end if;

  if p_yes or (
    exists (select 1 from profiles where id = p_friend and findable_since is not null)
    -- Left it, said no, or are asked already: only their own answer puts them in, or a
    -- second try would do what the first wasn't allowed to.
    and not exists (
      select 1 from group_invitations where group_id = p_group_id and profile_id = p_friend
    )
  ) then
    begin
      insert into group_members (group_id, profile_id, added_by) values (p_group_id, p_friend, p_by);
      delete from group_invitations where group_id = p_group_id and profile_id = p_friend;
      if not p_yes then
        perform push_enqueue(
          p_friend, 'group_invitation', 'group_added', null, p_group_id,
          (select display_name from profiles where id = p_by)
        );
      end if;
      return 'added';
    exception
      -- Already in as many groups as one can be: they are asked, and can leave one first.
      when check_violation then null;
      -- Put in by somebody else at the same moment.
      when unique_violation then return 'member';
    end;
  end if;

  perform send_group_invitations(p_group_id, p_by, array[p_friend], false);
  return 'invited';
end;
$$;
revoke execute on function add_friend_to_group(uuid, uuid, uuid, boolean) from public, anon, authenticated;
grant execute on function add_friend_to_group(uuid, uuid, uuid, boolean) to service_role;

-- A yes makes them people who know each other too, whoever they were before it.
create or replace function know_new_friends() returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.agreed_at is not null then
    insert into friends (profile_id, friend_id)
    values (new.a, new.b), (new.b, new.a)
    on conflict do nothing;
  end if;
  return null;
end;
$$;
revoke execute on function know_new_friends() from public, anon, authenticated;
drop trigger if exists calendar_shares_know_friends on calendar_shares;
create trigger calendar_shares_know_friends
  after insert or update of agreed_at on calendar_shares
  for each row execute function know_new_friends();

-- Removing somebody ends the friendship, but not a question between you: deleting
-- that would let it be asked again at once, however often it was said no to.
create or replace function end_calendar_share() returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_table_name = 'friends' then
    delete from calendar_shares
    where a = least(old.profile_id, old.friend_id) and b = greatest(old.profile_id, old.friend_id)
      and agreed_at is not null;
    return old;
  end if;
  delete from calendar_shares
  where a = least(new.blocker_id, new.blocked_id) and b = greatest(new.blocker_id, new.blocked_id);
  return new;
end;
$$;
revoke execute on function end_calendar_share() from public, anon, authenticated;

alter table push_queue drop constraint if exists push_queue_topic_check;
alter table push_queue add constraint push_queue_topic_check check (topic in
  ('invited', 'decided', 'no_date', 'choose', 'reopened', 'moved', 'cancelled',
   'group_invitation', 'deadline', 'new_dates', 'reminder', 'week_clash', 'week_cancelled',
   'rule_check', 'rule_ask', 'rule_tell', 'rule_turned', 'rule_weather', 'rule_nudge',
   'share_ask', 'share_yes', 'calendar_open', 'calendar_reconnect', 'blind_ask', 'blind_on',
   'group_added'));

-- Being asked to be friends says which group it is about, and by whom, so it opens
-- on that question. Somebody with twenty waiting isn't told of more.
create or replace function push_on_share_ask()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_to uuid := case when new.asked_by = new.a then new.b else new.a end;
begin
  if new.agreed_at is not null or new.declined_at is not null then return new; end if;
  -- As push_enqueue() does: only with a phone that said yes and the kind on.
  if not exists (select 1 from push_devices where profile_id = v_to) then return new; end if;
  if exists (
    select 1 from push_settings where profile_id = v_to and 'group_invitation' = any (off)
  ) then
    return new;
  end if;
  if (
    select count(*) from calendar_shares
    where v_to in (a, b) and asked_by <> v_to and agreed_at is null and declined_at is null
      and withdrawn_at is null
  ) > 20 then
    return new;
  end if;
  insert into push_queue (profile_id, kind, topic, group_id, friend_id, actor_name)
  values (
    v_to, 'group_invitation', 'share_ask', new.group_id, new.asked_by,
    (select display_name from profiles where id = new.asked_by)
  );
  return new;
exception when others then
  raise warning 'push_on_share_ask failed: %', sqlerrm;
  return new;
end;
$$;
revoke execute on function push_on_share_ask() from public, anon, authenticated;

-- live_pulse() as before (blind_dates), without a question that was taken back: it leaves
-- both their screens at once.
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
        and s.withdrawn_at is null
    ), ''),
    -- Blind dates (#311): only this person's own, and only that they have answered, never what,
    -- or that anybody else has.
    coalesce((
      select string_agg(row(b.id, b.status, mine.answer is not null)::text, ',' order by b.id)
      from blind_date_people mine
      join blind_dates b on b.id = mine.blind_id
      where mine.profile_id = p_profile_id
    ), '')
  ));
$$;
revoke execute on function live_pulse(uuid) from public, anon, authenticated;
grant execute on function live_pulse(uuid) to service_role;
