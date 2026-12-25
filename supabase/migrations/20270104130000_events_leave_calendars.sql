-- An event we put in calendars is always taken out again (#320).
--
-- calendar_event_writes says what we put in whose calendar. Its rows went with
-- the event, so when a group was deleted, its coming events stayed in
-- everyone's calendar for good, and nobody was told.
--
-- 1. The rows outlive their event: take_out_with_event() marks those of a
--    coming event as to be taken out. Events that are over stay in calendars.
-- 2. delete_friend_group() is how a group is deleted: whoever was invited to
--    one of its coming events gets the usual message that it was cancelled. The
--    event is gone by the time it is sent, so the message carries its name.
-- 3. coming_events() is what "coming" means, for the message and for the
--    question asked before a group is deleted.
--
-- cleanup_old_data() deletes the rows left behind (the next migration).
-- Safe to run twice.

do $$
begin
  if to_regclass('public.push_queue') is null or to_regclass('public.calendar_event_writes') is null then
    raise exception 'push_queue or calendar_event_writes is missing';
  end if;
  if to_regprocedure('public.event_current_date(uuid)') is null
    or to_regprocedure('public.refresh_event_status(uuid)') is null
    or to_regprocedure('public.leave_friend_group(uuid, uuid)') is null then
    raise exception 'a function this builds on is missing';
  end if;
end $$;

alter table calendar_event_writes drop constraint if exists calendar_event_writes_proposal_id_fkey;
comment on column calendar_event_writes.proposal_id is
  'The event. Not a foreign key: the row outlives a deleted event until it is out of the calendar (#320).';

-- The coming events of some groups: agreed and not over yet (a weekly one never
-- is), or with a date still to vote on.
create or replace function coming_events(p_group_ids uuid[])
returns table (group_id uuid, event_id uuid)
language sql
stable
set search_path = public
as $$
  select p.group_id, p.id
  from event_proposals p
  where p.group_id = any (p_group_ids)
    and case p.status
      when 'scheduled' then p.settings ? 'repeat' or exists (
        select 1 from event_proposal_dates d
        where d.id = event_current_date(p.id) and d.ends_at > now()
      )
      when 'pending' then exists (
        select 1 from event_proposal_dates d
        where d.proposal_id = p.id and d.declined_at is null and d.starts_at > now()
      )
      else false
    end;
$$;
revoke execute on function coming_events(uuid[]) from public, anon, authenticated;
grant execute on function coming_events(uuid[]) to service_role;

create or replace function take_out_with_event()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  -- Never in a calendar, or over: nothing to take out. One already on its way
  -- out (cancelled, or moved to another date) still has to go.
  delete from calendar_event_writes w
  where w.proposal_id = old.id
    and not (w.added and (
      not w.wanted
      or old.settings ? 'repeat'
      or exists (
        select 1 from event_proposal_dates d
        where d.id = event_current_date(old.id) and d.ends_at > now()
      )
    ));
  update calendar_event_writes
  set wanted = false, refresh = false, requeue = false, attempts = 0, last_error = null,
      updated_at = now()
  where proposal_id = old.id;
  return old;
end;
$$;
revoke execute on function take_out_with_event() from public, anon, authenticated;

drop trigger if exists take_out_with_event on event_proposals;
create trigger take_out_with_event
  before delete on event_proposals
  for each row execute function take_out_with_event();

alter table push_queue add column if not exists event_title text;
comment on column push_queue.event_title is
  'The event''s name, for a message about one that is deleted (#320). Gone with the row, once sent.';

-- Delete a group and tell those invited to its coming events, except whoever
-- did it (null: an admin, who isn't named). Answers whether there was one.
create or replace function delete_friend_group(p_group_id uuid, p_by uuid default null)
returns boolean
language plpgsql
set search_path = public
as $$
begin
  insert into push_queue (profile_id, kind, topic, actor_name, event_title)
  select i.profile_id, 'event_changed', 'cancelled',
         (select display_name from profiles where id = p_by), p.title
  from coming_events(array[p_group_id]) c
  join event_proposals p on p.id = c.event_id
  join event_invitees i on i.proposal_id = p.id
  where i.profile_id is distinct from p_by
    and exists (select 1 from push_devices d where d.profile_id = i.profile_id)
    and not exists (
      select 1 from push_settings s where s.profile_id = i.profile_id and 'event_changed' = any (s.off)
    );
  delete from friend_groups where id = p_group_id;
  return found;
end;
$$;
revoke execute on function delete_friend_group(uuid, uuid) from public, anon, authenticated;
grant execute on function delete_friend_group(uuid, uuid) to service_role;

-- As before, and the last one out deletes the group as anyone else would.
create or replace function leave_friend_group(p_group_id uuid, p_profile_id uuid)
returns text
language plpgsql
set search_path = public
as $$
declare
  removed int;
  remaining int;
  v_proposal uuid;
begin
  delete from group_members
  where group_id = p_group_id and profile_id = p_profile_id;
  get diagnostics removed = row_count;
  if removed = 0 then
    return 'not_a_member';
  end if;

  select count(*) into remaining from group_members where group_id = p_group_id;
  if remaining = 0 then
    perform delete_friend_group(p_group_id, p_profile_id);
    return 'group_deleted';
  end if;

  for v_proposal in
    delete from event_invitees i
    using event_proposals p
    where i.proposal_id = p.id
      and p.group_id = p_group_id
      and p.status = 'pending'
      and i.profile_id = p_profile_id
    returning i.proposal_id
  loop
    perform refresh_event_status(v_proposal);
  end loop;

  return 'left';
end;
$$;
revoke execute on function leave_friend_group(uuid, uuid) from public, anon, authenticated;
grant execute on function leave_friend_group(uuid, uuid) to service_role;
