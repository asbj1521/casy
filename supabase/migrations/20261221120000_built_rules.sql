-- Rules built from tests (#292, docs/rules-plan.md): "never with Fodbold on
-- Fridays in April before 17:00". Beside the fixed kinds (`rules`) and the
-- available windows (`available`), in a column of their own: an older app
-- replaces its list whole when it saves, and would drop what it doesn't know.
-- Read and written only by the account function (checked there,
-- _shared/builtRules.ts); in group searches only the times cross over.
--
-- A rule may hold the id of a group, or of someone in one of the person's
-- groups; never a name. Kept until changed, and gone with the account, as the
-- rest of the row.
--
-- Safe to run twice.

alter table personal_rules
  add column if not exists built jsonb not null default '[]'::jsonb;

alter table personal_rules drop constraint if exists personal_rules_built_check;
alter table personal_rules add constraint personal_rules_built_check
  check (jsonb_typeof(built) = 'array' and jsonb_array_length(built) <= 30
    and octet_length(built::text) < 65536);

comment on column personal_rules.built is
  'Rules built from tests (#292): what happens, when all of this is true, except when. The person''s own only, through the account function.';
