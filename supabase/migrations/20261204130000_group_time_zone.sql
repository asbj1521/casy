-- A home time zone per group (#94, from #95): the zone its plans are searched
-- and shown in, Copenhagen unless a member changes it. Any member may, as with
-- its name. The groups function checks it is a zone the runtime knows.

alter table friend_groups
  add column if not exists time_zone text not null default 'Europe/Copenhagen';

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'friend_groups_time_zone_length'
  ) then
    alter table friend_groups
      add constraint friend_groups_time_zone_length
      check (char_length(time_zone) between 1 and 64);
  end if;
end $$;
