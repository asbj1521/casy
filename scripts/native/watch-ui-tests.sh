#!/usr/bin/env bash
# Says each of the app's UI tests that fails or hangs the moment it does, one
# line each, while npm run finish or native/ui-tests.sh runs beside it, and
# ends when they do. The run itself only tells at the very end, after it has
# tried the failed ones again: 20 minutes went by like that on 23 Dec 2026.
#
# Started right after the run, from anything that passes its lines on.
set -uo pipefail

RUNS="scripts/finish\.sh|native/ci-here\.sh|native/ui-tests"
said=$(mktemp)
trap 'rm -f "$said"' EXIT

look() {
  # The newest folder only: each run makes its own, and one stopped a moment
  # ago leaves its failures behind.
  local run
  run=$(ls -td "${TMPDIR:-/tmp}"/casy-ui-tests-* 2>/dev/null | head -1)
  [ -n "$run" ] || return 0
  find "$run" -maxdepth 1 -name "*.log" -mmin -1 2>/dev/null |
    while IFS= read -r log; do
      awk -v from="$(basename "$log" .log)" '
        function test() { match($0, /[A-Za-z]+ test[A-Za-z0-9_]+/); return substr($0, RSTART, RLENGTH) }
        /^Test Case .* started/ { now = test(); why = "" }
        /: error: / && why == "" { why = $0; sub(/.*: error: (-\[[^]]*\] : )?/, "", why) }
        /^Test Case .* failed \(/ { print "failed (" from "): " test() ": " substr(why, 1, 200) }
        /animations complete notification not received/ && !(now in hung) {
          hung[now]; print "hangs (" from "): " now ": waits a minute at every step"
        }' "$log"
    done |
    while IFS= read -r line; do
      grep -qxF -- "$line" "$said" && continue
      echo "$line" | tee -a "$said"
    done
}

# Half a minute for the run to begin.
for _ in $(seq 15); do
  pgrep -f "$RUNS" >/dev/null && break
  sleep 2
done
pgrep -f "$RUNS" >/dev/null || { echo "no run to watch"; exit 1; }
# And a moment for it to make its folder.
sleep 3

while pgrep -f "$RUNS" >/dev/null; do
  look
  sleep 3
done
look
echo "the run has ended"
