#!/usr/bin/env bash
# Deploys the backend (npm run deploy): what is in supabase/ on the branch you
# are on, the database's migrations first and then every Edge Function, as the
# functions may need the new tables. Shows what is about to change and asks
# before touching anything. Every function goes up each time, changed or not:
# the same code again changes nothing, and none can be forgotten.
#
# Only for a person at a terminal: it changes the live site.
set -euo pipefail

die() {
  echo "deploy: $*" >&2
  exit 1
}
say() { echo "deploy: $*"; }
yes_to() {
  local answer
  read -r -p "deploy: $1 [y/N] " answer
  case "$answer" in y | Y | yes | ja) ;; *) die "stopped; $2" ;; esac
}

cd "$(git rev-parse --show-toplevel)"
[ -t 0 ] || die "run this in your own terminal; it asks before it changes the live site"
command -v supabase >/dev/null || die "the Supabase CLI isn't installed"
[ -z "$(git status --porcelain -- supabase)" ] || die "supabase/ has changes that aren't committed"

# A branch that lacks something main has would take it off the live site.
git fetch --quiet origin main
git merge-base --is-ancestor origin/main HEAD ||
  die "main has moved on; pull (or rebase the branch on origin/main) and run this again"

# What the last run of this on this Mac deployed, only to tell what is new.
LAST=refs/casy/deployed
say "from $(git branch --show-current) at $(git rev-parse --short HEAD)"
if git rev-parse -q --verify "$LAST" >/dev/null; then
  new=$(git log --oneline "$LAST..HEAD" -- supabase)
  if [ -n "$new" ]; then
    say "new since the last deploy from here:"
    printf '%s\n' "$new" | sed 's/^/  /'
  else
    say "nothing in supabase/ has changed since the last deploy from here"
  fi
fi

say "the database's changes:"
plan=$(supabase db push --dry-run 2>&1) || die "couldn't read the database's state: $plan"
# Without the tool's own talk: connecting, and that a newer version of it exists.
grep -vE "^(Initialising|Connecting)|new version of Supabase CLI|We recommend updating" <<<"$plan" | sed 's/^/  /' || true

yes_to "Deploy this to the live site?" "nothing was changed"

if grep -q "database is up to date" <<<"$plan"; then
  say "no database changes"
else
  supabase db push --yes || die "the database's changes failed; no function was deployed"
fi
supabase functions deploy --use-api --jobs 6 ||
  die "not every function was deployed. Run this again: it is safe to repeat"
git update-ref "$LAST" HEAD
say "done: the database and every function are at $(git rev-parse --short HEAD)"
