-- Personal rules (#66): what a person says once about their own time ("never
-- before 10:00 on weekends", "at most two plans a week"), each "never" or
-- "rather not". One row a person, the rules as a list, read and written only
-- by the account function (checked there, _shared/personalRules.ts). Group
-- searches turn them into busy time of that person's own (groups/busy.ts);
-- only the times cross over, never the rule.
--
-- Kept until the person changes or deletes them, and with the account.
--
-- Safe to run twice.

create table if not exists personal_rules (
  profile_id uuid primary key references auth.users (id) on delete cascade,
  rules jsonb not null default '[]'::jsonb
    check (jsonb_typeof(rules) = 'array' and jsonb_array_length(rules) <= 30
      and octet_length(rules::text) < 16384),
  updated_at timestamptz not null default now()
);

comment on table personal_rules is
  'Personal rules (#66): a person''s own rules for their time, as busy time in group searches. Their own only, through the account function. Kept until changed, and with the account.';

-- Like every table: the browser reads and writes nothing; the functions do.
alter table personal_rules enable row level security;
