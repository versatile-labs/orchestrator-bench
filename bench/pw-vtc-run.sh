#!/usr/bin/env bash
# Usage: pw-vtc-run.sh <base> <on|off> <log>: plans what changed since <base>, with the likeliest failures first (on) or in one pass (off), and runs the shard.
set -uo pipefail
base="$1" order="$2" log="$3"
times=()
if [ -f "${WORK:-/nonexistent}/playwright-times.json" ]; then times=(--times "$WORK/playwright-times.json"); fi
shinsoku playwright plan e2e --shards 1 --since "$base" "${times[@]}" || exit 1
if [ "$order" = off ] && [ -f .shinsoku/playwright-plan.json ]; then
  jq 'del(.plan.first)' .shinsoku/playwright-plan.json > .shinsoku/plan.tmp && mv .shinsoku/plan.tmp .shinsoku/playwright-plan.json
fi
shinsoku playwright test --shard 0 --cache --out .shinsoku/rw 2>&1 | tee "$log"
exit "${PIPESTATUS[0]}"
