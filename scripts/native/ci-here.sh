#!/usr/bin/env bash
# The iPhone app's checks before a merge (npm run finish calls it), on this Mac:
# GitHub often has no Mac free, and one that is takes 10 to 14 minutes. What the
# branch changed against main decides what runs: the Swift packages' tests, the
# app built as people get it, and every one of its UI tests (about 10 minutes
# in all). ios.yml and native.yml do the builds and the packages' tests on a
# Mac of GitHub's when started by hand; keep them in step with this.
#
#   scripts/native/ci-here.sh          # what the branch's changes call for
#   scripts/native/ci-here.sh all      # everything
#
# Run on a copy holding only what is committed, so a file left out of git fails
# here as it would for anyone else. The copy is kept between runs, for Xcode to
# build only what changed.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

COPY="$HOME/Library/Caches/casy-ci/copy"
PASSED="$HOME/Library/Caches/casy-ci/passed"
# The app has no page and no npm packages: a change to the website alone isn't in it.
APP='^(ios/|scripts/native/|e2e/(backend|world)\.ts$)'
PACKAGES='^(ios/Packages/|src/lib/)'

changed=$(git diff --name-only origin/main...HEAD)
# Not through a pipe: grep -q leaves at the first match, and pipefail then calls that a no.
touches() { [ "${1:-}" = all ] || grep -qE "$2" <<<"$changed"; }
app="" packages=""
touches "${1:-}" "$APP" && app=yes
touches "${1:-}" "$PACKAGES" && packages=yes
if [ -z "$app$packages" ]; then
  echo "ci-here: nothing the iPhone app is made of has changed"
  exit 0
fi

# The same code isn't tested twice: a merge stopped by something else is run again.
code="$app-$packages-$(git ls-tree -r HEAD -- ios scripts/native src/lib e2e/backend.ts e2e/world.ts |
  shasum | cut -c1-40)"
if grep -qx -- "$code" "$PASSED" 2>/dev/null; then
  echo "ci-here: this code has passed here already"
  exit 0
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# The Mac stays awake for it, also with nobody there.
caffeinate -i -w $$ &

sha=$(git rev-parse HEAD)
root=$PWD
git worktree prune
[ -e "$COPY/.git" ] || git worktree add --quiet --detach --force "$COPY" "$sha"
cd "$COPY"
git checkout --quiet --force --detach "$sha"
git clean -fdxq -e node_modules -e .build
# For the UI tests' fake backend (esbuild).
ln -sfn "$root/node_modules" node_modules

# Quiet unless it fails: then the errors, or the end of what it said.
step() {
  local name=$1
  shift
  echo "ci-here: $name"
  if ! "$@" >"$work/log" 2>&1; then
    grep -E "error:|failed" "$work/log" | tail -20 >&2 || tail -20 "$work/log" >&2
    echo "ci-here: $name failed" >&2
    exit 1
  fi
}
simulator=(-destination "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=NO)

if [ -n "$packages" ]; then
  # In New York, as Vitest is, so a slip into the device's own zone fails.
  export TZ=America/New_York
  step "Test CasyCore" swift test --package-path ios/Packages/CasyCore
  step "Test CasyAPI" swift test --package-path ios/Packages/CasyAPI
  # Through Xcode, as plain `swift test` doesn't compile the String Catalog.
  cd ios/Packages/CasyUI
  step "Test CasyUI" xcodebuild test -scheme CasyUI -destination "platform=macOS" \
    -only-testing:CasyUITests CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO
  cd "$COPY"
  unset TZ
fi

if [ -n "$app" ]; then
  # Empty in the copy (no .env.local): no test can reach the live project.
  bash scripts/native/project-endpoint.sh
  step "Build the app as people get it" xcodebuild -project ios/App/App.xcodeproj -scheme App \
    -configuration Release "${simulator[@]}" build
  # Builds the Debug app too.
  echo "ci-here: every UI test"
  if ! bash scripts/native/ui-tests.sh >"$work/ui" 2>&1; then
    grep -E "^ui-tests: " "$work/ui" | grep -vE "^ui-tests: simulator [0-9]+: " | tail -40 >&2
    grep -E "error:" "$work/ui" | grep -v "^ui-tests: " | sort -u | head -10 >&2 || true
    echo "ci-here: the UI tests failed" >&2
    exit 1
  fi
  grep -E "^ui-tests: +(flaky|stalled|[0-9]+ passed)" "$work/ui" | sed 's/^ui-tests: */ci-here:   /'
fi

echo "$code" >>"$PASSED"
echo "ci-here: all passed"
