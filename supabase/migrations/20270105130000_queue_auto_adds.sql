-- "Add automatically" in one question, in the database (#324).
--
-- The functions read everyone who has it on, every event they are in and what
-- is queued already, and the API hands back at most 1,000 rows of each without
-- saying that some are missing: with about 50 active people, someone never got
-- an event in their calendar. Here nobody is left out.
--
-- Safe to run twice.

do $$
begin
  if to_regprocedure('public.event_current_date(uuid)') is null then
    raise exception 'event_current_date is missing: apply the migrations in order';
  end if;
end $$;

-- Queue every agreed event that isn't over for those going who add
-- automatically: everyone, or one person's or one event's. What is queued,
-- added or taken out again is left as it is. Answers how many were queued.
create or replace function queue_auto_adds(
  p_profile_id uuid default null,
  p_proposal_id uuid default null
)
returns int
language sql
set search_path = public
as $$
  with queued as (
    insert into calendar_event_writes (proposal_id, profile_id, source_id, wanted)
    select i.proposal_id, i.profile_id, c.source_id, true
    from primary_calendars c
    join event_invitees i on i.profile_id = c.profile_id
    join event_proposals p on p.id = i.proposal_id and p.status = 'scheduled'
    join event_proposal_dates d on d.id = event_current_date(p.id)
    where c.auto_add
      and d.ends_at > now()
      and (p_profile_id is null or i.profile_id = p_profile_id)
      and (p_proposal_id is null or i.proposal_id = p_proposal_id)
    on conflict (proposal_id, profile_id) do nothing
    returning 1
  )
  select count(*)::int from queued
$$;
revoke execute on function queue_auto_adds(uuid, uuid) from public, anon, authenticated;
grant execute on function queue_auto_adds(uuid, uuid) to service_role;
