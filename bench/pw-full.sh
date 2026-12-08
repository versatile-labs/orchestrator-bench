#!/usr/bin/env bash
# Usage: bench/pw-full.sh
# The whole suite in one job with plain npx playwright test: the reference of every parity check.
# shellcheck source=bench/pw-setup.sh
. "$(dirname "$0")/pw-setup.sh"
RAW="$OUT/raw-playwright-full.jsonl"
pw_json "$WORK/prime.json" > /dev/null || true
for ((r = 1; r <= REPS; r++)); do
  measure --set scenario=ci-k4 --set "tool=playwright (1 job)" --set "rep=$r" --set phase=run -- \
    env PLAYWRIGHT_JSON_OUTPUT_FILE="$OUT/full-$r.json" npx playwright test --reporter=json > /dev/null || true
done
