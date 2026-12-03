-- Planning with friends, not only groups (#285): picking friends one by one
-- in Planlæg makes (or reuses) a hidden group of exactly those people, so
-- votes, the live pulse, push and calendar writes work as they do for any
-- group. A hidden group is never listed in Grupper, never invited to and
-- never renamed; its members joined without an invitation, being friends of
-- whoever planned (the `friends` table, blocks always winning), and the
-- groups function only lists it to an app that asks for it.

alter table friend_groups
  add column if not exists hidden boolean not null default false;

comment on column friend_groups.hidden is
  'A group of friends picked in Planlæg (#285): never listed in Grupper or to clients that don''t ask, never invited to; reused for the same people.';

-- The limits per person count the two kinds apart: the 20 groups someone
-- chose to be in, and up to 50 hidden ones, so planning with friends never
-- uses up the groups a person keeps. A group's own limit (20 members) holds
-- for both.
create or replace function enforce_group_limits() returns trigger
language plpgsql
set search_path = public
as $$
declare
  members int;
  is_hidden boolean;
  groups_joined int;
begin
  select count(*) into members from group_members where group_id = new.group_id;
  if members >= 20 then
    raise exception 'This group is full (20 members).' using errcode = 'check_violation';
  end if;

  select hidden into is_hidden from friend_groups where id = new.group_id;
  if is_hidden is null then
    raise exception 'enforce_group_limits: group % is missing', new.group_id;
  end if;

  select count(*) into groups_joined
  from group_members m
  join friend_groups g on g.id = m.group_id
  where m.profile_id = new.profile_id and g.hidden = is_hidden;
  if not is_hidden and groups_joined >= 20 then
    raise exception 'You are already in 20 groups, which is the limit.' using errcode = 'check_violation';
  end if;
  if is_hidden and groups_joined >= 50 then
    raise exception 'You are already planning with too many sets of friends.' using errcode = 'check_violation';
  end if;

  return new;
end;
$$;
