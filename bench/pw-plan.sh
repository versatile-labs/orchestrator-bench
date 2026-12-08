#!/usr/bin/env bash
# Usage: bench/pw-plan.sh <corpus>
# Primes the timings of both orchestrators with one full run each, then measures their planning step.
# With BENCH_TOOLS=vtc only vtc is primed and measured.
# shellcheck source=bench/pw-setup.sh
. "$(dirname "$0")/pw-setup.sh"
RAW="$OUT/raw-playwright-plan-$CORPUS.jsonl"
P="$OUT/plan-$CORPUS"
mkdir -p "$P"
pw_env

if natives; then
  pw_json "$WORK/calibrate.json" > /dev/null || true
  "$NSX" extract-timing --report-file "$WORK/calibrate.json" --output-file "$WORK/nsx-shard.json" --project chromium
  "$NSX" merge-timing --new "$WORK/nsx-shard.json" --output "$P/nsx-timing.json"
fi

shinsoku playwright plan e2e --shards "$K"
for ((i = 0; i < K; i++)); do
  shinsoku playwright test --shard "$i" --out ".shinsoku/calibrate/$i" || true
done
shinsoku playwright times merge .shinsoku/calibrate/* --out .shinsoku/playwright-times.json
cp .shinsoku/playwright-times.json "$P/vtc-times.json"

for ((r = 1; r <= REPS; r++)); do
  for tool in $(rotate_measured "$r" nsx vtc); do
    case "$tool" in
      nsx)
        measure --set "scenario=$SCEN" --set tool=nsx --set "rep=$r" --set phase=plan -- sh -c \
          "npx playwright test --list --reporter=json --project chromium > '$WORK/list.json' && '$NSX' assign --test-list '$WORK/list.json' --timing-file '$P/nsx-timing.json' --shards $K --project chromium --output-format json > '$P/nsx-assignment.json'"
        ;;
      vtc)
        measure --set "scenario=$SCEN" --set tool=vtc --set "rep=$r" --set phase=plan -- \
          shinsoku playwright plan e2e --shards "$K"
        ;;
    esac
  done
done
cp .shinsoku/playwright-plan.json "$P/vtc-plan.json"
