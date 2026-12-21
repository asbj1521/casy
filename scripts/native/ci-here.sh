#!/usr/bin/env bash
# What a macOS workflow of CI does, run on this Mac (scripts/finish.sh calls it
# when GitHub has no Mac free): the same builds and tests, on the commit checked
# out here. Keep it in step with .github/workflows/ios.yml and native.yml.
#
#   scripts/native/ci-here.sh "iPhone app"        # or "Native packages"
set -euo pipefail
cd "$(dirname "$0")/../.."

# Outside the repo (iCloud breaks a build inside it), and gone afterwards.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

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

case "${1:-}" in
  "iPhone app")
    bash scripts/native/project-endpoint.sh >/dev/null
    for configuration in Debug Release; do
      step "Build ($configuration)" xcodebuild -project ios/App/App.xcodeproj -scheme App \
        -configuration "$configuration" -derivedDataPath "$work/app" "${simulator[@]}" build
    done
    ;;
  "Native packages")
    export TZ=America/New_York
    step "Test CasyCore" swift test --package-path ios/Packages/CasyCore
    step "Test CasyAPI" swift test --package-path ios/Packages/CasyAPI
    cd ios/Packages/CasyUI
    step "Test CasyUI" xcodebuild test -scheme CasyUI -destination "platform=macOS" \
      -derivedDataPath "$work/ui" -only-testing:CasyUITests CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO
    for package in CasyCore CasyAPI CasyUI; do
      cd "../$package"
      step "Build $package" xcodebuild -scheme "$package" -derivedDataPath "$work/$package" "${simulator[@]}" build
    done
    ;;
  *)
    echo "ci-here: say \"iPhone app\" or \"Native packages\"" >&2
    exit 2
    ;;
esac
