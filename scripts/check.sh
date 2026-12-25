#!/usr/bin/env bash
# CI's quick checks, on this Mac (npm run check, #208): the type check,
# ESLint, knip, Prettier, the unit tests and the Edge Functions' check and
# tests, side by side (#328), so a mistake fails here in seconds rather than
# in CI after five minutes. npm run finish runs it before pushing. The
# browser tests are left to CI (npm run e2e runs them here).
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

names=()
failures=()
pids=()
# check <name> <what to say when it fails> <command...>: started now, its output kept.
check() {
  local n=${#pids[@]}
  names+=("$1")
  failures+=("$2")
  shift 2
  "$@" >"$OUT/$n" 2>&1 &
  pids+=($!)
}

edge_functions() {
  (
    cd supabase/functions
    deno check --node-modules-dir=none -q */index.ts _shared/*.ts ../review/*.ts &&
      deno test --node-modules-dir=none --allow-all -q _shared/ ../review/
  )
}

check "type check" "the type check failed" npx tsc -b
check "ESLint" "ESLint failed" npx eslint .
check "knip" "knip found unused files, exports or dependencies" npx knip
check "Prettier" "formatting differs; run npm run format" npx prettier --check .
check "unit tests" "a unit test failed" npx vitest run --reporter=dot

lock_clean=false
if command -v deno >/dev/null; then
  # Deno rewrites deno.lock to match package.json; that rewrite is never the
  # point, so it is undone, but only when the file was unchanged before.
  git diff --quiet -- deno.lock && lock_clean=true
  check "Edge Functions" "the Edge Functions' check or tests failed" edge_functions
else
  echo "check: Edge Functions skipped: Deno isn't installed (CI still runs them)"
fi

failed=0
for n in "${!pids[@]}"; do
  if wait "${pids[$n]}"; then
    echo "check: ${names[$n]}"
  else
    failed=1
    cat "$OUT/$n" >&2
    echo "check: ${failures[$n]}" >&2
  fi
done
[ "$lock_clean" = true ] && git checkout -q -- deno.lock

[ "$failed" = 0 ] || exit 1
echo "check: all passed"
