-- What a person adds themself gets a category and a priority, like a
-- calendar (#283): the category as calendars have it (calendar_sources.purpose),
-- the priority whether it may be skipped ("skip"), counts as usual ("normal")
-- or is never planned over ("never"). Both are guessed by the AI from what was
-- said and changeable before saving.
--
-- Null keeps what an entry meant before: no category, and the priority its
-- kind gives it (away is never skipped, busy is ordinary). So every row saved
-- until now, and every save from an app older than this, means what it did.

alter table casy_entries
  add column if not exists purpose text
    check (purpose in ('work', 'school', 'personal', 'other')),
  add column if not exists priority text
    check (priority in ('skip', 'normal', 'never'));

comment on column casy_entries.purpose is
  'What the entry is (#283), as calendar_sources.purpose: work, school, personal or other; null for none. Searches tag work and school, as for a calendar.';
comment on column casy_entries.priority is
  'Whether the entry may be skipped (#283): skip, normal or never; null for its kind''s (away: never, busy: normal).';
