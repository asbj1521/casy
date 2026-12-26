-- Friends by a yes (#334): a pair in calendar_shares with a yes is what friends
-- are from here on. Only they see when each other are busy, in every group too;
-- the `friends` table is the people you know, who may be asked.
--
-- Everyone in a group together today sees each other already, so they become
-- friends, once, here. Being in a group makes nobody friends after this. Not
-- those where one has blocked the other, nor plans with friends (hidden groups),
-- which nobody was asked about.
--
-- Nobody is notified: they said nothing new. Never run it again by hand: it would
-- make friends of everyone who has met in a group since.

do $$
begin
  if to_regclass('public.calendar_shares') is null then
    raise exception 'calendar_shares is missing: apply 20261231120000_calendar_shares first';
  end if;
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'friend_groups' and column_name = 'hidden'
  ) then
    raise exception 'friend_groups.hidden is missing: apply the earlier migrations first';
  end if;
end $$;

-- "Alma said yes" and the live pulse are for a yes somebody has just given.
alter table calendar_shares disable trigger user;

insert into calendar_shares (a, b, asked_by, asked_at, agreed_at)
select distinct one.profile_id, other.profile_id, one.profile_id, now(), now()
from group_members one
join group_members other on other.group_id = one.group_id and one.profile_id < other.profile_id
join friend_groups g on g.id = one.group_id and not g.hidden
where not exists (
  select 1 from blocked_people x
  where (x.blocker_id = one.profile_id and x.blocked_id = other.profile_id)
     or (x.blocker_id = other.profile_id and x.blocked_id = one.profile_id)
)
on conflict (a, b) do update set agreed_at = now(), declined_at = null
  where calendar_shares.agreed_at is null;

alter table calendar_shares enable trigger user;

-- Someone who had removed the other knows them again, as sharing a group always did.
insert into friends (profile_id, friend_id)
select a, b from calendar_shares where agreed_at is not null
union
select b, a from calendar_shares where agreed_at is not null
on conflict do nothing;

comment on table calendar_shares is
  'Friends (#334): both said yes, and see when each other are busy; and the questions still open. A group alone shows nobody''s time.';
comment on table friends is
  'People you know: you have shared a group (#222) or used a friend link. Whom you may ask or invite, never whose time you see (calendar_shares). Blocking (blocked_people) always wins.';
