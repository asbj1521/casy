#!/usr/bin/env bash
# The App Store's pictures (#202): the app's own screens, taken on a simulator
# made for it (an iPhone 17, the size App Store Connect asks for) over the fake
# backend's made-up people, then set on their slides by e2e/appstore.spec.ts.
# Into "Casy App Store screenshots light", beside the code and out of git.
#
#   npm run appstore:shots              # take them and make the slides
#   npm run appstore:shots -- --slides  # only the slides, over the last ones taken
#   npm run appstore:shots -- testVote  # one picture again (AppStoreUITests), and the slides
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
RAW="${TMPDIR:-/tmp}/casy-appstore-raw"

if [ "${1:-}" != "--slides" ]; then
  bash scripts/native/project-endpoint.sh
  ONLY=()
  if [ $# -eq 0 ]; then
    rm -rf "$RAW"
    ONLY=(-only-testing:AppUITests/AppStoreUITests)
  fi
  for name in "$@"; do ONLY+=("-only-testing:AppUITests/AppStoreUITests/$name"); done
  mkdir -p "$RAW"
  rm -f "$RAW/hold"
  DEVICE="Casy App Store"
  xcrun simctl delete "$DEVICE" 2>/dev/null || true
  UDID=$(xcrun simctl create "$DEVICE" "iPhone 17")
  SERVER=""
  HOLDS=""
  tidy() {
    [ -z "$SERVER" ] || kill "$SERVER" 2>/dev/null || true
    [ -z "$HOLDS" ] || kill "$HOLDS" 2>/dev/null || true
    xcrun simctl delete "$UDID" 2>/dev/null || true
  }
  trap tidy EXIT
  xcrun simctl bootstatus "$UDID" -b >/dev/null
  xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState discharging --batteryLevel 100 \
    --wifiBars 3 --cellularMode active --cellularBars 4 --operatorName ""

  # A port of its own, so a test run beside it keeps the usual one.
  npx esbuild scripts/native/fake-backend.ts --bundle --platform=node --format=esm \
    --outfile="$RAW/backend.mjs" --log-level=warning
  PORT=4390 node "$RAW/backend.mjs" >"$RAW/backend.log" 2>&1 &
  SERVER=$!

  # The swipe is taken from here, while the test holds the card (AppStoreUITests.testVote).
  (while sleep 0.3; do
    [ -f "$RAW/hold" ] || continue
    sleep 2.5
    xcrun simctl io "$UDID" screenshot "$(cat "$RAW/hold")" >/dev/null 2>&1
    rm -f "$RAW/hold"
  done) &
  HOLDS=$!

  echo "appstore: building"
  run() { xcodebuild "$@" -project ios/App/App.xcodeproj -scheme App \
    -destination "platform=iOS Simulator,id=$UDID" CODE_SIGNING_ALLOWED=NO >"$RAW/xcode.log" 2>&1 ||
    { grep -E "error:|failed" "$RAW/xcode.log" | head -20; return 1; }; }
  run build-for-testing
  for lang in da en; do
    echo "appstore: taking them, $lang"
    TEST_RUNNER_CASY_STORE_SHOTS="$RAW" TEST_RUNNER_CASY_STORE_LANG="$lang" \
      TEST_RUNNER_CASY_BACKEND="http://localhost:4390" \
      run test-without-building "${ONLY[@]}" -parallel-testing-enabled NO
  done
fi

echo "appstore: making the slides"
APPSTORE_SHOTS=1 APPSTORE_RAW="$RAW" npx playwright test e2e/appstore.spec.ts --project=phone --workers=1
