#!/usr/bin/env bash
# Usage: bench/nsx-jest-target.sh <test|plan|shard> <project root>
# The Nx targets of the jest-affected workspace (bench/jest-affected-prep.sh): NSXBet's jest-orchestrator over one
# project's test files, run from the workspace root. test runs the project as one shard; plan discovers it and
# assigns it to four shards (from the timing file $NSX_TIMINGS when it exists); shard runs shard $SHARD of the plan
# in <project root>/.nsx-plan, and nothing when that shard is empty. Reports go to <project root>/.nsx.
set -euo pipefail
mode="$1" dir="$2"
nsxj="${NSXJ:?NSXJ names the jest-orchestrator binary}"
timings=()
if [ -n "${NSX_TIMINGS:-}" ] && [ -f "$NSX_TIMINGS" ]; then
  timings=(--timings "$NSX_TIMINGS")
fi
case "$mode" in
  test)
    mkdir -p "$dir/.nsx"
    "$nsxj" discover --root . --jest-args "$dir/" --output "$dir/.nsx/tests.json"
    "$nsxj" assign --manifest "$dir/.nsx/tests.json" "${timings[@]}" --shards 1 --output "$dir/.nsx/assignment.json"
    "$nsxj" run-shard --root . --assignment "$dir/.nsx/assignment.json" --shard 1 \
      --output "$dir/.nsx/timing-1.json" --report-output "$dir/.nsx/report-1.json"
    ;;
  plan)
    mkdir -p "$dir/.nsx-plan"
    "$nsxj" discover --root . --jest-args "$dir/" --output "$dir/.nsx-plan/tests.json"
    "$nsxj" assign --manifest "$dir/.nsx-plan/tests.json" "${timings[@]}" --shards 4 --output "$dir/.nsx-plan/assignment.json"
    ;;
  shard)
    s="${SHARD:?SHARD names the shard, from 1}"
    mkdir -p "$dir/.nsx"
    n="$(jq --argjson s "$s" '[.shards[] | select(.shard == $s) | .testIds[]] | length' "$dir/.nsx-plan/assignment.json")"
    if [ "$n" = 0 ]; then
      echo "shard $s of $dir is empty"
      exit 0
    fi
    "$nsxj" run-shard --root . --assignment "$dir/.nsx-plan/assignment.json" --shard "$s" \
      --output "$dir/.nsx/timing-$s.json" --report-output "$dir/.nsx/report-$s.json"
    ;;
  *)
    echo "unknown mode $mode" >&2
    exit 2
    ;;
esac
