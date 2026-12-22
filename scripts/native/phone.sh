#!/usr/bin/env bash
# Puts the app on your own iPhone (npm run phone): built as people get it
# (Release), signed with your Apple account, installed over Wi-Fi or a cable.
# The phone keeps its login and data, as with an update.
#
#   npm run phone                  # the paired iPhone
#   npm run phone -- --simulator   # also the iPhone 17 simulator, signed in as you
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
SIMULATOR="iPhone 17"

die() {
  echo "phone: $*" >&2
  exit 1
}
say() { echo "phone: $*"; }

simulator=""
for arg in "$@"; do
  case "$arg" in
    --simulator) simulator=yes ;;
    *) die "unknown option '$arg' (only --simulator)" ;;
  esac
done

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Found by asking, never written down: a phone's id has no place in a public repo.
xcrun devicectl list devices --json-output "$work/devices.json" >/dev/null 2>&1 ||
  die "couldn't look for a phone; is Xcode installed?"
phone=$(python3 -I - "$work/devices.json" <<'PY'
import json, sys
for d in json.load(open(sys.argv[1]))["result"]["devices"]:
    hardware = d["hardwareProperties"]
    if hardware.get("reality") == "physical" and hardware.get("deviceType") == "iPhone":
        if d["connectionProperties"].get("pairingState") == "paired":
            print(hardware["udid"])
            break
PY
)
[ -n "$phone" ] || die "no paired iPhone found; connect it with a cable once and trust this Mac"

bash scripts/native/project-endpoint.sh

# In Xcode's own folder: iCloud breaks the signing of a build inside the repo.
built="$HOME/Library/Developer/Xcode/DerivedData/Casy-phone"
build() { # log, configuration, destination
  xcodebuild build -project ios/App/App.xcodeproj -scheme App -configuration "$2" \
    -destination "$3" -derivedDataPath "$built-$2" -allowProvisioningUpdates >"$work/$1.log" 2>&1 && return
  grep -E "error:" "$work/$1.log" | sort -u | head -10 >&2 || tail -20 "$work/$1.log" >&2
  return 1
}

say "building ($(git rev-parse --short HEAD)$([ -z "$(git status --porcelain -- ios)" ] || echo ", with changes not committed"))"
other=""
if [ -n "$simulator" ]; then
  udid=$(xcrun simctl list devices available | grep -m1 -F "    $SIMULATOR (" | grep -oE '[0-9A-F-]{36}' || true)
  [ -n "$udid" ] || die "no $SIMULATOR simulator"
  build simulator Debug "platform=iOS Simulator,id=$udid" &
  other=$!
fi
build phone Release "generic/platform=iOS" || die "the build for the phone failed"
say "installing"
xcrun devicectl device install app --device "$phone" \
  "$built-Release/Build/Products/Release-iphoneos/App.app" >"$work/install.log" 2>&1 || {
  tail -5 "$work/install.log" >&2
  die "couldn't install it; is the phone on, unlocked and on the same Wi-Fi?"
}
say "on the phone"
if [ -n "$other" ]; then
  wait "$other" || die "the build for the simulator failed"
  xcrun simctl boot "$udid" 2>/dev/null || true
  xcrun simctl install "$udid" "$built-Debug/Build/Products/Debug-iphonesimulator/App.app"
  say "on the $SIMULATOR simulator"
fi
