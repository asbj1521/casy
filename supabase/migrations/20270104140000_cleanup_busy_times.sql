-- The nightly clean-up takes three things more (#320, #325):
--
--   busy times that ended over a week ago, as the privacy policy says. A sync
--     only replaces what ends within the week, so the older ones piled up;
--   what is left of a deleted event in calendar_event_writes: once it is out of
--     the calendar, or after 30 days of not getting there;
--   a cancelled or past event no longer waits for its calendar work, which now
--     outlives it (20270104130000_events_leave_calendars).
--
-- And one thing less: a weekly meeting still going was deleted a year after its
-- first week, as if it were over. It stays until it is cancelled.
--
-- Look first, if you like: select cleanup_old_data(dry_run => true);
-- Safe to run twice.

do $$
begin
  if to_regclass('public.calendar_busy_cache') is null then
    raise exception 'calendar_busy_cache is missing';
  end if;
  if not exists (
    select 1 from pg_trigger where tgname = 'take_out_with_event' and not tgisinternal
  ) then
    raise exception 'take_out_with_event is missing: apply 20270104130000_events_leave_calendars first';
  end if;
end $$;

create or replace function cleanup_old_data(dry_run boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_counts jsonb := '{}'::jsonb;
  v_n bigint;
begin
  -- The deletes run inside a block of their own. A dry run then throws, which
  -- undoes exactly that block: the counts are those of the real deletes,
  -- cascades and all, and nothing is gone.
  begin
    delete from event_proposals p
    where (select max(d.ends_at) from event_proposal_dates d where d.proposal_id = p.id)
        < now() - interval '12 months'
      and not (p.status = 'scheduled' and coalesce(p.settings ? 'repeat', false));
    get diagnostics v_n = row_count;
    v_counts := v_counts || jsonb_build_object('past_events', v_n);

    delete from event_proposals p
    where p.status in ('cancelled', 'no_date')
      and p.updated_at < now() - interval '30 days';
    get diagnostics v_n = row_count;
    v_counts := v_counts || jsonb_build_object('closed_events', v_n);

    delete from group_invites where expires_at < now() - interval '30 days';
    get diagnostics v_n = row_count;
    v_counts := v_counts || jsonb_build_object('invite_links', v_n);

    delete from group_email_lookups where created_at < now() - interval '1 day';
    get diagnostics v_n = row_count;
    v_counts := v_counts || jsonb_build_object('email_lookups', v_n);

    delete from calendar_connections
    where status in ('pending', 'error') and created_at < now() - interval '7 days';
    get diagnostics v_n = row_count;
    v_counts := v_counts || jsonb_build_object('connection_attempts', v_n);

    delete from group_invitations
    where status = 'declined' and created_at < now() - interval '6 months';
    get diagnostics v_n = row_count;
    v_counts := v_counts || jsonb_build_object('declined_invitations', v_n);

    delete from calendar_busy_cache where end_at < now() - interval '7 days';
    get diagnostics v_n = row_count;
    v_counts := v_counts || jsonb_build_object('busy_times', v_n);

    delete from calendar_event_writes w
    where not exists (select 1 from event_proposals p where p.id = w.proposal_id)
      and (w.wanted = w.added or w.updated_at < now() - interval '30 days');
    get diagnostics v_n = row_count;
    v_counts := v_counts || jsonb_build_object('calendar_entries', v_n);

    if dry_run then
      raise exception using errcode = 'P0001', message = 'cleanup_old_data dry run';
    end if;
  exception when sqlstate 'P0001' then
    -- Only the dry run's own exception is caught; anything else fails the run.
    if sqlerrm <> 'cleanup_old_data dry run' then
      raise;
    end if;
  end;

  insert into cleanup_runs (dry_run, counts) values (dry_run, v_counts);
  delete from cleanup_runs where ran_at < now() - interval '90 days';
  return v_counts;
end;
$$;

-- Run by pg_cron and by hand in the SQL editor, never through the API.
revoke execute on function cleanup_old_data(boolean) from public, anon, authenticated;
