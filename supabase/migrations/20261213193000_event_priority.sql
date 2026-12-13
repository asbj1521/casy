-- Per occurrence, no event titles or provider identifiers. Removing the
-- calendar removes its exceptions. A rescheduled block no longer matches.
alter table public.calendar_sources drop constraint if exists calendar_sources_priority_check;
alter table public.calendar_sources add constraint calendar_sources_priority_check
  check (priority in ('free', 'skip', 'normal', 'never'));

create table if not exists public.event_priorities (
  source_id uuid not null references public.calendar_sources(id) on delete cascade,
  start_at timestamptz not null,
  end_at timestamptz not null check (end_at > start_at),
  priority text not null check (priority in ('free', 'skip', 'normal', 'never')),
  primary key (source_id, start_at, end_at)
);
alter table public.event_priorities enable row level security;
revoke all on public.event_priorities from anon, authenticated;
