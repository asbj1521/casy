-- Three small things for agreed events before 2.0:
--
-- 1. A calendar picked for one event alone (#338). Until now the first pick
--    became the primary calendar, and every write still waiting followed the
--    primary one when it changed. `chosen` marks a pick that was for this event
--    only, so it stays where it was put. No primary calendar means "ask me
--    each time".
-- 2. Place and note (#340) are written by whoever runs the event: the suggester,
--    or anyone left on it once they are gone (may_run_event, #339).
-- 3. Room for 12 genveje a person instead of 6 (#341).
--
-- Safe to run twice.

do $$
begin
  if to_regclass('public.calendar_event_writes') is null
    or to_regclass('public.plan_presets') is null
    or to_regprocedure('public.may_run_event(uuid, uuid)') is null
    or to_regprocedure('public.edit_event_details(uuid, uuid, text, text)') is null
  then
    raise exception 'choose_calendar_each_time needs calendar_event_writes, plan_presets and votes_that_stall first';
  end if;
end $$;

alter table calendar_event_writes add column if not exists chosen boolean not null default false;

comment on column calendar_event_writes.chosen is
  'The person picked this calendar for this event alone (#338): it does not follow when they change their primary calendar.';

create or replace function edit_event_details(
  p_proposal_id uuid,
  p_profile_id uuid,
  p_place text,
  p_note text
)
returns text
language plpgsql
set search_path = public
as $$
declare
  v_status text;
begin
  select status into v_status
  from event_proposals where id = p_proposal_id for update;
  if not found then
    return 'not_found';
  end if;
  if not may_run_event(p_proposal_id, p_profile_id) then
    return 'not_creator';
  end if;
  if v_status = 'cancelled' then
    return 'closed';
  end if;

  update event_proposals
  set place = p_place, note = p_note, updated_at = now()
  where id = p_proposal_id;

  update calendar_event_writes
  set refresh = true, attempts = 0, last_error = null, updated_at = now()
  where proposal_id = p_proposal_id and wanted and added;

  return 'edited';
end;
$$;
revoke execute on function edit_event_details(uuid, uuid, text, text) from public, anon, authenticated;
grant execute on function edit_event_details(uuid, uuid, text, text) to service_role;

-- At most 12 a person, whatever calls the database.
create or replace function plan_presets_cap() returns trigger
language plpgsql
as $$
begin
  if (select count(*) from plan_presets where profile_id = new.profile_id) >= 12 then
    raise exception 'plan_presets: at most 12 per person';
  end if;
  return new;
end;
$$;
