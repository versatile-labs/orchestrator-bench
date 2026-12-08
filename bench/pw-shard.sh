#!/usr/bin/env bash
# Usage: bench/pw-shard.sh <corpus> <shard from 0>
# One CI shard of each tool, rotated each repetition: Playwright --shard, vtc and NSXBet/test-orchestrator.
# With BENCH_TOOLS=vtc only vtc runs.
# shellcheck source=bench/pw-setup.sh
. "$(dirname "$0")/pw-setup.sh"
I="$2"
RAW="$OUT/raw-playwright-shard-$CORPUS-$I.jsonl"
P="$WORK/plan/plan-$CORPUS"
mkdir -p .shinsoku
cp "$P/vtc-plan.json" .shinsoku/playwright-plan.json
pw_env
if natives; then
  jq -r --arg k "$((I + 1))" '.testListFiles[$k] // ""' "$P/nsx-assignment.json" > "$WORK/nsx-list.txt"
fi
for ((r = 1; r <= REPS; r++)); do
  for tool in $(rotate_measured "$r" native vtc nsx); do
    case "$tool" in
      native)
        measure --set "scenario=$SCEN" --set "tool=playwright --shard" --set "rep=$r" --set phase=run --set "shard=$I" -- \
          env PLAYWRIGHT_JSON_OUTPUT_FILE="$OUT/native-$CORPUS-$r-$I.json" npx playwright test --reporter=json "--shard=$((I + 1))/$K" > /dev/null || true
        ;;
      vtc)
        measure --set "scenario=$SCEN" --set tool=vtc --set "rep=$r" --set phase=run --set "shard=$I" -- \
          shinsoku playwright test --shard "$I" --out ".shinsoku/playwright/r$r/$I" || true
        cp ".shinsoku/playwright/r$r/$I/report.json" "$OUT/vtc-$CORPUS-$r-$I.json" || true
        ;;
      nsx)
        measure --set "scenario=$SCEN" --set tool=nsx --set "rep=$r" --set phase=run --set "shard=$I" -- \
          env PLAYWRIGHT_JSON_OUTPUT_FILE="$OUT/nsx-$CORPUS-$r-$I.json" npx playwright test --reporter=json --test-list "$WORK/nsx-list.txt" > /dev/null || true
        ;;
    esac
  done
done
