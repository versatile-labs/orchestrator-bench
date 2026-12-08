#!/usr/bin/env bash
# Usage: bench/pw-plan.sh
# Primes the timings of both orchestrators with one full run each, then measures their planning step.
# shellcheck source=bench/pw-setup.sh
. "$(dirname "$0")/pw-setup.sh"
RAW="$OUT/raw-playwright-plan.jsonl"
P="$OUT/plan-playwright"
mkdir -p "$P"

pw_json "$WORK/calibrate.json" > /dev/null || true
npx playwright-orchestrator extract-timing --report-file "$WORK/calibrate.json" --output-file "$WORK/nsx-shard.json" --project chromium
npx playwright-orchestrator merge-timing --new "$WORK/nsx-shard.json" --output "$P/nsx-timing.json"

shinsoku playwright plan e2e --shards 4
for i in 0 1 2 3; do
  shinsoku playwright test --shard "$i" --out ".shinsoku/calibrate/$i" || true
done
shinsoku playwright times merge .shinsoku/calibrate/* --out .shinsoku/playwright-times.json
cp .shinsoku/playwright-times.json "$P/vtc-times.json"

for ((r = 1; r <= REPS; r++)); do
  for tool in $(rotate "$r" nsx vtc); do
    case "$tool" in
      nsx)
        measure --set scenario=ci-k4 --set tool=nsx --set "rep=$r" --set phase=plan -- sh -c \
          "npx playwright test --list --reporter=json --project chromium > '$WORK/list.json' && npx playwright-orchestrator assign --test-list '$WORK/list.json' --timing-file '$P/nsx-timing.json' --shards 4 --project chromium --output-format json > '$P/nsx-assignment.json'"
        ;;
      vtc)
        measure --set scenario=ci-k4 --set tool=vtc --set "rep=$r" --set phase=plan -- \
          shinsoku playwright plan e2e --shards 4
        ;;
    esac
  done
done
cp .shinsoku/playwright-plan.json "$P/vtc-plan.json"
