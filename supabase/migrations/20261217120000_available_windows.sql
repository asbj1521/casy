-- Available windows (#66, part 2): times a person says they can do despite
-- their calendar ("Fridays in November from 17:00"). Kept beside their rules,
-- in a column of its own, so an app that only knows the rules never reads or
-- overwrites them. Checked by the account function
-- (_shared/availableWindows.ts); group searches cut them out of that person's
-- calendar time (groups/busy.ts). Kept until changed, and with the account.
--
-- Deploy before the functions: groups' busy reads the column.
-- Safe to run twice.

do $$
begin
  if to_regclass('public.personal_rules') is null then
    raise exception 'personal_rules is missing: apply 20261206120000_personal_rules.sql first';
  end if;
end $$;

alter table public.personal_rules
  add column if not exists available jsonb not null default '[]'::jsonb;

alter table public.personal_rules drop constraint if exists personal_rules_available_check;
alter table public.personal_rules add constraint personal_rules_available_check
  check (jsonb_typeof(available) = 'array' and jsonb_array_length(available) <= 20
    and octet_length(available::text) < 16384);

comment on column public.personal_rules.available is
  'Available windows (#66): times the person can do despite their calendar, cut out of their calendar time in group searches. Their own only, through the account function.';
