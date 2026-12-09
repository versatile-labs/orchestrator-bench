#!/usr/bin/env bash
# Usage: bench/jest-affected-plan.sh
# The plan job of ci-k4-changed. One unmeasured run of the base (the previous CI run) records vtc's timings and,
# with BENCH_TOOLS=all, NSXBet's; then, for each change, NSXBet's planning step as `nx affected -t nsx-plan` (discover
# and assign per affected project, Nx cache restored from the base) is measured. vtc and `jest --shard` plan inside
# their shard jobs. Writes, per change, the timings and the plans every shard job reads.
# shellcheck source=bench/jest-affected-setup.sh
. "$(dirname "$0")/jest-affected-setup.sh"
RAW="$OUT/raw-jest-affected-plan-$CORPUS.jsonl"
fail=0
first=1
for id in src fixture fail; do
  use_change "$id"
  SFX="$(suffix "$id")"
  scenario="ci-k4-changed$SFX"
  P="$OUT/plan-affected-$CORPUS/$id"
  mkdir -p "$P/nsx"
  if [ "$first" = 1 ]; then
    jest_affected_env
    if natives; then
      git -c advice.detachedHead=false checkout -q "$BASE_REV"
      "$NSXJ" discover --root . --output "$WORK/nsx-tests.json" || true
      "$NSXJ" assign --manifest "$WORK/nsx-tests.json" --shards 1 --output "$WORK/nsx-calibrate.json" || true
      "$NSXJ" run-shard --root . --assignment "$WORK/nsx-calibrate.json" --shard 1 --output "$WORK/nsx-calibrate-timing.json" || true
      "$NSXJ" merge-timing --new "$WORK/nsx-calibrate-timing.json" --output "$WORK/nsx-timing.json" || true
      rm -rf .jest-cache
      git -c advice.detachedHead=false checkout -q "$COMMIT"
    fi
    if [ -f "$WORK/nsx-timing.json" ]; then
      export NSX_TIMINGS="$WORK/nsx-timing.json"
    fi
    fill_base nsx-plan
    first=0
  fi
  cp "$WORK/jest-times.json" "$P/jest-times.json" 2> /dev/null || echo "no vtc timings: the shards plan without them" >&2
  if ! natives; then
    continue
  fi
  nx_reach "$id" || fail=1
  for ((r = 1; r <= REPS; r++)); do
    reset warm
    rm -rf packages/*/.nsx-plan
    measure --set "scenario=$scenario" --set "tool=nsx (nx affected)" --set "rep=$r" --set phase=plan --set "change=$id" -- \
      sh -c "npx nx affected -t nsx-plan --base='$BASE_REV' --head=HEAD --outputStyle=static > '$OUT/jaffk-plan-log-$CORPUS-$id-$r.txt' 2>&1" || true
  done
  for f in packages/*/.nsx-plan/assignment.json; do
    [ -f "$f" ] || continue
    cp "$f" "$P/nsx/$(basename "$(dirname "$(dirname "$f")")").json"
  done
  cd "$WORK"
done
exit "$fail"
