-- Rules 7 (#298): the winter holiday's week may be any from 5 to 12. Nearly
-- every municipality has it in week 7 or 8, but a school can have another.
--
-- Safe to run twice, and whether or not 20261227120000 was already applied.

do $$
begin
  if not exists (
    select 1 from information_schema.columns
    where table_name = 'personal_rules' and column_name = 'winter_week'
  ) then
    raise exception 'personal_rules.winter_week is missing: apply 20261227120000_rule_winter_week first';
  end if;
end $$;

alter table personal_rules drop constraint if exists personal_rules_winter_week_check;
alter table personal_rules add constraint personal_rules_winter_week_check
  check (winter_week is null or winter_week between 5 and 12);
comment on column personal_rules.winter_week is
  'The week the winter holiday is in where they live (#298), 7 or 8 nearly everywhere, any from 5 to 12. Null until picked.';
