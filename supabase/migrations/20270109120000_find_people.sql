-- Finding people by name (#334): anyone can look for a person, to ask them to be
-- friends. Everybody can be found from the moment they have been told so
-- (`findable_since`): both a new account and one from before see a screen about it,
-- and one from before (`before_friends`) is told what changes too. Until then only the people they know find them, who
-- see their name already.
--
-- What keeps it from being a list of everyone: a least number of letters, few
-- answers, so many searches a day, and a block hides both from each other. The
-- name is one the person chose or signed in with, never the part of an email
-- address that stands in for someone without one (displayNameFor, _shared/groups.ts).

do $$
begin
  if to_regclass('public.calendar_shares') is null or to_regclass('public.friends') is null
    or to_regclass('public.blocked_people') is null then
    raise exception 'find_people: calendar_shares, friends or blocked_people is missing';
  end if;
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'profiles' and column_name = 'name_is_custom'
  ) then
    raise exception 'find_people: profiles.name_is_custom is missing';
  end if;
end $$;

alter table profiles add column if not exists findable_since timestamptz;

-- Everyone with an account today: told what is new, where a new account only gives its name.
alter table profiles add column if not exists before_friends boolean not null default false;
update profiles set before_friends = true where findable_since is null;

-- The switch in Settings, on until somebody turns it off: then only people they know find them.
alter table profiles add column if not exists searchable boolean not null default true;
-- What everything asks of a stranger: told, and not switched off.
alter table profiles add column if not exists can_be_found boolean not null
  generated always as (findable_since is not null and searchable) stored;

comment on column profiles.searchable is
  'Whether people they don''t know may find them by name and ask to be friends (#334): their own switch.';
comment on column profiles.can_be_found is
  'Whether anyone at all can find them by name and ask them (#334): told so, and the switch is on.';

comment on column profiles.before_friends is
  'Had an account before anyone could be found by name (#334) and hasn''t been told yet; false once they have.';

comment on column profiles.findable_since is
  'When they were told that anyone can find them by name (#334); null until then, and only people they know find them.';

-- One row a person, written over the next day: how many, never for whom.
create table if not exists people_searches (
  profile_id uuid primary key references auth.users (id) on delete cascade,
  day date not null,
  searches integer not null
);

comment on table people_searches is
  'How many times someone has looked for a person by name today (#334), for the daily limit. Never what was looked for. Deleted the night after.';

alter table people_searches enable row level security;

-- A name as it is compared: small letters, no accents, æ, ø and å as those without
-- a Danish keyboard write them, "aa" as å, and one space between words.
create or replace function fold_name(p_name text)
returns text
language sql
immutable
set search_path = ''
as $$
  select btrim(regexp_replace(
    replace(translate(
      replace(replace(replace(
        lower(regexp_replace(normalize(p_name, NFKD), '[\u0300-\u036f''’]', '', 'g')),
        'æ', 'ae'), 'Æ', 'ae'), 'ß', 'ss'),
      'øØłŁđĐ', 'oolldd'), 'aa', 'a'),
    '[\s\-‐‑–—.,_()/]+', ' ', 'g'));
$$;

-- The people whose name fits: every word written begins a word of it. Under three
-- letters only a whole word counts, so Bo and Ib are found by all of their name.
-- Those with most friends in common come first. A search too many is refused with
-- PT429, and isn't counted.
create or replace function find_people(p_me uuid, p_query text, p_limit integer, p_per_day integer)
returns table (profile_id uuid, display_name text, avatar_path text, mutual integer)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_today date := (now() at time zone 'Europe/Copenhagen')::date;
  v_query text := public.fold_name(p_query);
  v_letters integer := length(replace(v_query, ' ', ''));
  v_words text[] := string_to_array(v_query, ' ');
  v_searches integer;
begin
  if v_letters is null or v_letters < 2 then
    return;
  end if;

  insert into public.people_searches as s (profile_id, day, searches)
  values (p_me, v_today, 1)
  on conflict on constraint people_searches_pkey do update
    set searches = case when s.day = v_today then s.searches + 1 else 1 end, day = v_today
  returning s.searches into v_searches;
  if v_searches > p_per_day then
    raise exception 'too many searches today' using errcode = 'PT429';
  end if;

  return query
  with mine as (
    select case when c.a = p_me then c.b else c.a end as id
    from public.calendar_shares c
    where p_me in (c.a, c.b) and c.agreed_at is not null
  ),
  found as (
    select p.id, p.display_name, p.avatar_path,
      exists (
        select 1 from public.friends f where f.profile_id = p_me and f.friend_id = p.id
      ) as known
    from public.profiles p
    join auth.users u on u.id = p.id
    where p.id <> p_me
      and u.deleted_at is null
      and strpos(p.display_name, '@') = 0
      and (p.name_is_custom or p.display_name = coalesce(
        nullif(btrim(u.raw_user_meta_data ->> 'full_name'), ''),
        nullif(btrim(u.raw_user_meta_data ->> 'name'), '')))
      and not exists (
        select 1 from public.blocked_people x
        where (x.blocker_id = p_me and x.blocked_id = p.id)
           or (x.blocker_id = p.id and x.blocked_id = p_me)
      )
      and not exists (
        select 1 from unnest(v_words) as w (word)
        where not exists (
          select 1 from unnest(string_to_array(public.fold_name(p.display_name), ' ')) as n (word)
          where case when v_letters < 3 then n.word = w.word else starts_with(n.word, w.word) end
        )
      )
      and (p.can_be_found or exists (
        select 1 from public.friends f where f.profile_id = p_me and f.friend_id = p.id
      ))
  )
  select f.id, f.display_name, f.avatar_path, (
      select count(*)::integer
      from mine m
      join public.calendar_shares c
        on c.a = least(m.id, f.id) and c.b = greatest(m.id, f.id) and c.agreed_at is not null
    ) as in_common
  from found f
  order by f.id in (select m.id from mine m) desc, in_common desc, f.known desc,
    f.display_name, f.id
  limit p_limit;
end;
$$;

-- Service role only, like every other function here.
revoke execute on function fold_name(text) from public, anon, authenticated;
grant execute on function fold_name(text) to service_role;
revoke execute on function find_people(uuid, text, integer, integer) from public, anon, authenticated;
grant execute on function find_people(uuid, text, integer, integer) to service_role;

-- Every night (UTC), beside the other cleanup. Scheduling under a name it already
-- has replaces that job, so this can run twice.
select cron.schedule(
  'people-searches-a-day',
  '52 2 * * *',
  $job$ delete from public.people_searches where day < (now() at time zone 'Europe/Copenhagen')::date; $job$
);
