#!/usr/bin/env bash
# Usage: bench/pw-cache-plan.sh
# The plan job of playwright-cache: the same commit run twice. One unmeasured run records the timings,
# then vtc plans whole files (`--level file`), so each shard can replay them. With BENCH_TOOLS=all, plain
# `npx playwright test` in one job is measured and is the parity reference.
# shellcheck source=bench/pw-changed-setup.sh
. "$(dirname "$0")/pw-changed-setup.sh"
SCEN=ci-k4-warm-cache
RAW="$OUT/raw-playwright-cache-plan-$CORPUS.jsonl"
P="$OUT/plan-cache-$CORPUS"
mkdir -p "$P"
pw_env

shinsoku playwright plan e2e --shards "$K"
for ((i = 0; i < K; i++)); do
  shinsoku playwright test --shard "$i" --out ".shinsoku/calibrate/$i" || true
done
shinsoku playwright times merge .shinsoku/calibrate/* --out .shinsoku/playwright-times.json
rm -rf .shinsoku/calibrate .shinsoku/playwright-plan.json test-results

if natives; then
  for ((r = 1; r <= REPS; r++)); do
    measure --set "scenario=$SCEN" --set "tool=playwright (1 job)" --set "rep=$r" --set phase=run -- \
      env PLAYWRIGHT_JSON_OUTPUT_FILE="$OUT/warmfull-$CORPUS-$r.json" npx playwright test --reporter=json > /dev/null || true
  done
fi

for ((r = 1; r <= REPS; r++)); do
  measure --set "scenario=$SCEN" --set tool=vtc --set "rep=$r" --set phase=plan -- \
    shinsoku playwright plan e2e --shards "$K" --level file
done
cp .shinsoku/playwright-plan.json "$P/vtc-plan.json"
