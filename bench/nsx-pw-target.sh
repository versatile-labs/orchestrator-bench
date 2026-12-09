#!/usr/bin/env bash
# Usage: bench/nsx-pw-target.sh <test|plan|shard> <project root>
# The Nx targets of the playwright-affected workspace (bench/pw-affected-prep.sh): NSXBet's playwright-orchestrator over
# one project's spec files, run from the workspace root. test runs the project as one shard; plan lists it and assigns
# it to four shards (from the timing file $NSX_TIMINGS when it exists); shard runs shard $SHARD (from 1) of the plan
# in <project root>/.nsx-plan, and nothing when that shard is empty. Reports go to <project root>/.nsx.
set -euo pipefail
mode="$1" dir="$2"
nsx="${NSX:?NSX names the playwright-orchestrator binary}"
timings=()
if [ -n "${NSX_TIMINGS:-}" ] && [ -f "$NSX_TIMINGS" ]; then
  timings=(--timing-file "$NSX_TIMINGS")
fi

# assign <out dir> <shards>: lists the project's tests and writes NSXBet's assignment to <out dir>/assignment.json.
assign() {
  mkdir -p "$1"
  npx playwright test --list --reporter=json --project chromium "$dir/" > "$1/list.json"
  "$nsx" assign --test-list "$1/list.json" "${timings[@]}" --shards "$2" --project chromium --output-format json > "$1/assignment.json"
}

# run <assignment> <shard>: runs one shard of an assignment, nothing when it is empty.
run() {
  jq -r --arg k "$2" '.testListFiles[$k] // ""' "$1" > "$dir/.nsx/list-$2.txt"
  if [ ! -s "$dir/.nsx/list-$2.txt" ]; then
    echo "shard $2 of $dir is empty"
    return 0
  fi
  PLAYWRIGHT_JSON_OUTPUT_FILE="$dir/.nsx/report-$2.json" npx playwright test --reporter=json --test-list "$dir/.nsx/list-$2.txt" > /dev/null
}

case "$mode" in
  test)
    mkdir -p "$dir/.nsx"
    assign "$dir/.nsx" 1
    run "$dir/.nsx/assignment.json" 1
    ;;
  plan)
    assign "$dir/.nsx-plan" 4
    ;;
  shard)
    mkdir -p "$dir/.nsx"
    run "$dir/.nsx-plan/assignment.json" "${SHARD:?SHARD names the shard, from 1}"
    ;;
  *)
    echo "unknown mode $mode" >&2
    exit 2
    ;;
esac
