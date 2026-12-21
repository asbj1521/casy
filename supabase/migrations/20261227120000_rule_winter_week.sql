-- Rules 7 (#298, docs/rules-plan.md): school holidays in a person's own rules.
--
-- personal_rules.winter_week: the week the winter holiday is in where they
-- live, 7 or 8, picked once under Dine regler when a rule needs it. The other
-- school holidays are worked out (_shared/schoolHolidays.ts). Goes with the
-- row, as their rules do.
--
-- Safe to run twice.

do $$
begin
  if to_regclass('public.forecasts') is null then
    raise exception 'forecasts is missing: apply 20261226120000_rule_weather first';
  end if;
end $$;

alter table personal_rules add column if not exists winter_week smallint
  check (winter_week is null or winter_week in (7, 8));
comment on column personal_rules.winter_week is
  'The week the winter holiday is in where they live (#298), 7 or 8. Null until picked.';
