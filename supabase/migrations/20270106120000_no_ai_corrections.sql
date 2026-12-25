-- Corrections of the AI are no longer sent to us (#333).
--
-- The iPhone app stopped sending them, and the website does with this: those
-- stored are deleted, and with them the table, its nightly clean-up and the
-- switch beside the yes to the AI.
--
-- Safe to run twice.

do $$
begin
  if exists (select 1 from cron.job where jobname = 'ai-corrections-90-days') then
    perform cron.unschedule('ai-corrections-90-days');
  end if;
end $$;

drop table if exists ai_corrections;
alter table ai_consent drop column if exists share_corrections;
