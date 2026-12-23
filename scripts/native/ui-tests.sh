#!/usr/bin/env bash
# The app's UI tests (#198) on a simulator, against the fake backend. Run from
# anywhere. UI_TEST_DEVICE picks the simulator's name, UI_TESTS one class or test
# (AppUITests/HomeUITests) or several with commas between, CASY_SHOTS_DIR a folder for the tests' shot() images.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

# The app builds only with its project address written (#202).
bash scripts/native/project-endpoint.sh

# On several simulators at once (ui-tests-parallel.py): the whole suite, or
# the classes UI_TESTS names, dealt out by test. One test alone, a device
# asked for (UI_TEST_DEVICE) or UI_TEST_WORKERS=1 runs one after another on one.
ONE_TEST=$(printf '%s' "${UI_TESTS:-}" | grep -cE '^AppUITests/[A-Za-z]+/test[^,]*$' || true)
if [ "$ONE_TEST" = 0 ] && [ -z "${UI_TEST_DEVICE:-}" ] && [ "${UI_TEST_WORKERS:-6}" != 1 ]; then
  exec python3 -u -I scripts/native/ui-tests-parallel.py
fi

# The first of the tests' own simulators by default, made when missing (an
# iPhone 17e, the parity shots' size): never the one a person
# uses with the real app (iPhone 17 here), where the page is signed in for real
# and draws its own home page under the native sheets (a trip test found two
# "lørdag 17. oktober", 18 Nov 2026), and where the run replaces their app.
DEVICE="${UI_TEST_DEVICE:-Casy Test 1}"
# The phone's calendars allowed for the app, as after a yes (the labels test, #282):
# only a started simulator takes it, so it is started first (-b boots and waits).
UDID="$(xcrun simctl list devices available | grep -m1 -F "    $DEVICE (" | grep -oE '[0-9A-F-]{36}' || true)"
[ -n "$UDID" ] || [ -n "${UI_TEST_DEVICE:-}" ] || UDID="$(xcrun simctl create "$DEVICE" "iPhone 17e")"
if [ -n "$UDID" ]; then
  xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1 || true
  xcrun simctl privacy "$UDID" grant calendar app.casy 2>/dev/null || true
fi
BUNDLE="$(mktemp -d)/fake-backend.mjs"

npx esbuild scripts/native/fake-backend.ts --bundle --platform=node --format=esm \
  --outfile="$BUNDLE" --log-level=warning
SLOW_ACTIONS=push-set node "$BUNDLE" &
SERVER=$!
trap 'kill "$SERVER" 2>/dev/null || true' EXIT
LOG="$(dirname "$BUNDLE")/run.log"

# The app reads what is built into it: never the live project in these tests.
TEST_RUNNER_CASY_SHOTS="${CASY_SHOTS_DIR:-}" xcodebuild test -project ios/App/App.xcodeproj -scheme App -configuration Debug \
  -destination "platform=iOS Simulator,name=$DEVICE" \
  -only-testing:"${UI_TESTS:-AppUITests}" -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO |
  tee "$LOG"

# Xcode calls a run of a name that isn't there a success.
if ! grep -qE "Executed [1-9][0-9]* test" "$LOG"; then
  echo "ui-tests: no test ran: is ${UI_TESTS:-AppUITests} the right name?" >&2
  exit 1
fi
