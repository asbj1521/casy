-- The calendar sync in small calls (#322).
--
-- One call used to take up to 75 accounts and then do the work that waits for
-- it: votes past their deadline, weekly meetings, events to write into and
-- take out of calendars. A call the platform stopped on the way (it allows two
-- seconds of processor time) skipped all of that, and nothing showed it.
--
-- Now there is one call per 10 accounts due, and the work after them has a
-- call of its own three minutes later, which runs whatever became of the syncs.
-- claim_sync_batch already sees to it that no two calls take the same account.
--
-- Until the new functions are up, the old one answers both by doing all of it,
-- as before. Safe to run twice.

do $$
begin
  if to_regprocedure('public.claim_sync_batch(int, timestamptz)') is null then
    raise exception 'claim_sync_batch is missing: apply 20261108140000_calendar_sync_quarter_hours first';
  end if;
  if not exists (select 1 from cron.job where jobname = 'calendar-sync') then
    raise exception 'the calendar-sync job is missing';
  end if;
end $$;

-- 'accounts': one call per 10 accounts not tried for 55 minutes. The same two
-- numbers as SCHEDULED_BATCH and STALE_AFTER_MS in _shared/scheduledSync.ts.
-- 'after': one call for the work after them.
create or replace function calendar_sync_kick(p_scope text)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_calls integer := 1;
begin
  if p_scope not in ('accounts', 'after') then
    raise exception 'calendar_sync_kick: % is neither accounts nor after', p_scope;
  end if;
  if p_scope = 'accounts' then
    -- 30 at most: after a long stop the rest is taken 15 minutes later.
    select least(ceil(count(*) / 10.0), 30) into v_calls
    from calendar_connections
    where status = 'connected' and provider <> 'device'
      and (last_sync_attempt_at is null or last_sync_attempt_at < now() - interval '55 minutes');
  end if;
  perform net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'calendar_sync_url'),
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-sync-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'calendar_sync_secret')
    ),
    body := jsonb_build_object('scope', p_scope)
  )
  from generate_series(1, v_calls);
  return v_calls;
end;
$$;
revoke execute on function calendar_sync_kick(text) from public, anon, authenticated;

-- Scheduling under a name it already has replaces that job.
select cron.schedule(
  'calendar-sync', '2,17,32,47 * * * *', $job$ select calendar_sync_kick('accounts'); $job$
);
select cron.schedule(
  'calendar-sync-after', '5,20,35,50 * * * *', $job$ select calendar_sync_kick('after'); $job$
);
