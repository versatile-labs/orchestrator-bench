#!/usr/bin/env bash
# Usage: bench/pw-affected-plan.sh
# The plan job of ci-k4-changed. One unmeasured run of the base (the previous CI run) records vtc's timings and fills
# its result store, and, with BENCH_TOOLS=all, records NSXBet's timings. Then, for each change, the planning steps
# are measured with each tool's caches restored from the base: vtc `playwright plan --shards 4 --since <base>` and
# NSXBet's list and assign per affected project as `nx affected -t nsx-plan`. Writes, per change, the plans every
# shard job reads.
# shellcheck source=bench/pw-affected-setup.sh
. "$(dirname "$0")/pw-affected-setup.sh"
RAW="$OUT/raw-playwright-affected-plan-$CORPUS.jsonl"
fail=0
first=1
for id in src fixture fail; do
  use_change "$id"
  SFX="$(suffix "$id")"
  scenario="ci-k4-changed$SFX"
  P="$OUT/plan-affected-$CORPUS/$id"
  mkdir -p "$P/nsx"
  if [ "$first" = 1 ]; then
    pw_affected_env
    if natives; then
      git -c advice.detachedHead=false checkout -q "$BASE_REV"
      PLAYWRIGHT_JSON_OUTPUT_FILE="$WORK/calibrate.json" npx playwright test --reporter=json > /dev/null || true
      "$NSX" extract-timing --report-file "$WORK/calibrate.json" --output-file "$WORK/nsx-shard.json" --project chromium || true
      "$NSX" merge-timing --new "$WORK/nsx-shard.json" --output "$WORK/nsx-timing.json" || true
      rm -rf test-results
      git -c advice.detachedHead=false checkout -q "$COMMIT"
    fi
    if [ -f "$WORK/nsx-timing.json" ]; then
      export NSX_TIMINGS="$WORK/nsx-timing.json"
    fi
    fill_base nsx-plan
    first=0
  fi
  if natives; then
    nx_reach "$id" || fail=1
  fi
  for ((r = 1; r <= REPS; r++)); do
    for tool in $(rotate_measured "$r" nsx vtc); do
      reset warm
      rm -rf tests/*/.nsx-plan
      case "$tool" in
        nsx)
          measure --set "scenario=$scenario" --set "tool=nsx (nx affected)" --set "rep=$r" --set phase=plan --set "change=$id" -- \
            sh -c "npx nx affected -t nsx-plan --base='$BASE_REV' --head=HEAD --outputStyle=static > '$OUT/paffk-plan-log-$CORPUS-$id-$r.txt' 2>&1" || true
          for f in tests/*/.nsx-plan/assignment.json; do
            [ -f "$f" ] || continue
            cp "$f" "$P/nsx/$(basename "$(dirname "$(dirname "$f")")").json"
          done
          ;;
        vtc)
          measure --set "scenario=$scenario" --set tool=vtc --set "rep=$r" --set phase=plan --set "change=$id" -- \
            shinsoku playwright plan e2e --shards 4 --since "$BASE_REV"
          cp .shinsoku/playwright-plan.json "$P/vtc-plan.json"
          ;;
      esac
    done
  done
  cd "$WORK"
done
exit "$fail"
