-- A vote ends with one chosen date (#326).
--
-- An answer sent at the very moment a vote was settled could settle it too:
-- respond_to_vote() locks the event before it reads it, but decide_vote() read
-- it without a lock, so both found that nothing was decided yet and each chose
-- its date. decide_vote() now waits its turn, and the index makes sure of it
-- whatever calls it.
--
-- An event that already has two keeps the first chosen, as its calendar
-- entries were made for one of them only. Safe to run twice.

do $$
begin
  if to_regprocedure('public.decide_vote(uuid, boolean)') is null
    or to_regprocedure('public.event_optional(jsonb)') is null then
    raise exception 'decide_vote is missing: apply 20261010120000_participants first';
  end if;
end $$;

-- As before, and the event is locked while it is decided.
create or replace function decide_vote(p_proposal_id uuid, p_force boolean)
returns text
language plpgsql
set search_path = public
as $$
declare
  v_status text;
  v_mode text;
  v_answer_by timestamptz;
  v_settings jsonb;
  v_optional uuid[];
  v_at_least int;
  v_missing int;
  v_winner uuid;
begin
  select status, mode, answer_by, settings into v_status, v_mode, v_answer_by, v_settings
  from event_proposals where id = p_proposal_id for update;
  if v_status is distinct from 'pending' or v_mode is distinct from 'vote' then
    return 'closed';
  end if;
  v_optional := event_optional(v_settings);
  v_at_least := (v_settings -> 'people' ->> 'atLeast')::int;

  if not exists (
    select 1 from event_proposal_dates
    where proposal_id = p_proposal_id and starts_at > now()
  ) then
    update event_proposals set status = 'no_date', updated_at = now() where id = p_proposal_id;
    return 'no_date';
  end if;

  -- Answers still owed: a required member with no answer on a date to come.
  select count(*) into v_missing
  from event_invitees i
  join event_proposal_dates d on d.proposal_id = i.proposal_id
  where i.proposal_id = p_proposal_id
    and not (i.profile_id = any(v_optional))
    and d.starts_at > now()
    and not exists (
      select 1 from event_responses r where r.date_id = d.id and r.profile_id = i.profile_id
    );
  if v_missing > 0 and not p_force and (v_answer_by is null or v_answer_by > now()) then
    return 'open';
  end if;

  -- Only the answers of people still invited count: someone who left the
  -- event or the group no longer has a say.
  if v_at_least is null then
    select d.id into v_winner
    from event_proposal_dates d
    where d.proposal_id = p_proposal_id
      and d.starts_at > now()
      and not exists (
        select 1
        from event_responses r
        join event_invitees i on i.proposal_id = d.proposal_id and i.profile_id = r.profile_id
        where r.date_id = d.id and r.response = 'declined' and not (r.profile_id = any(v_optional))
      )
    order by
      (
        select count(*)
        from event_responses r
        join event_invitees i on i.proposal_id = d.proposal_id and i.profile_id = r.profile_id
        where r.date_id = d.id and r.response = 'maybe' and not (r.profile_id = any(v_optional))
      ),
      d.starts_at
    limit 1;
  else
    select d.id into v_winner
    from event_proposal_dates d
    where d.proposal_id = p_proposal_id
      and d.starts_at > now()
      and (
        select count(*)
        from event_responses r
        join event_invitees i on i.proposal_id = d.proposal_id and i.profile_id = r.profile_id
        where r.date_id = d.id
          and r.response in ('accepted', 'maybe')
          and not (r.profile_id = any(v_optional))
      ) >= v_at_least
    order by
      (
        select count(*)
        from event_responses r
        join event_invitees i on i.proposal_id = d.proposal_id and i.profile_id = r.profile_id
        where r.date_id = d.id and r.response in ('accepted', 'maybe')
      ) desc,
      (
        select count(*)
        from event_responses r
        join event_invitees i on i.proposal_id = d.proposal_id and i.profile_id = r.profile_id
        where r.date_id = d.id and r.response = 'maybe' and not (r.profile_id = any(v_optional))
      ),
      d.starts_at
    limit 1;
  end if;

  if v_winner is null then
    return 'undecided';
  end if;

  update event_proposal_dates set chosen_at = now() where id = v_winner;
  update event_proposals set status = 'scheduled', updated_at = now() where id = p_proposal_id;

  -- Whoever said no to the date chosen isn't coming: off the event.
  perform drop_invitee(p_proposal_id, r.profile_id)
  from event_responses r
  join event_invitees i on i.proposal_id = p_proposal_id and i.profile_id = r.profile_id
  where r.date_id = v_winner and r.response = 'declined';
  return 'scheduled';
end;
$$;
revoke execute on function decide_vote(uuid, boolean) from public, anon, authenticated;

update event_proposal_dates d
set chosen_at = null
where d.chosen_at is not null and exists (
  select 1 from event_proposal_dates first
  where first.proposal_id = d.proposal_id and first.chosen_at is not null
    and (first.chosen_at, first.id) < (d.chosen_at, d.id)
);

create unique index if not exists event_proposal_dates_one_chosen
  on event_proposal_dates (proposal_id) where chosen_at is not null;
