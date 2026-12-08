#!/usr/bin/env bash
# Usage: bench/pw-shard.sh <shard 0..3>
# One CI shard of each tool, rotated each repetition: Playwright --shard, vtc and NSXBet/test-orchestrator.
# shellcheck source=bench/pw-setup.sh
. "$(dirname "$0")/pw-setup.sh"
I="$1"
RAW="$OUT/raw-playwright-shard-$I.jsonl"
P="$WORK/plan-playwright"
mkdir -p .shinsoku
cp "$P/vtc-plan.json" .shinsoku/playwright-plan.json
jq -r --arg k "$((I + 1))" '.testListFiles[$k] // ""' "$P/nsx-assignment.json" > "$WORK/nsx-list.txt"
for ((r = 1; r <= REPS; r++)); do
  for tool in $(rotate "$r" native vtc nsx); do
    case "$tool" in
      native)
        measure --set scenario=ci-k4 --set "tool=playwright --shard" --set "rep=$r" --set phase=run --set "shard=$I" -- \
          env PLAYWRIGHT_JSON_OUTPUT_FILE="$OUT/native-$r-$I.json" npx playwright test --reporter=json "--shard=$((I + 1))/4" > /dev/null || true
        ;;
      vtc)
        measure --set scenario=ci-k4 --set tool=vtc --set "rep=$r" --set phase=run --set "shard=$I" -- \
          shinsoku playwright test --shard "$I" --out ".shinsoku/playwright/r$r/$I" || true
        cp ".shinsoku/playwright/r$r/$I/report.json" "$OUT/vtc-$r-$I.json" || true
        ;;
      nsx)
        measure --set scenario=ci-k4 --set tool=nsx --set "rep=$r" --set phase=run --set "shard=$I" -- \
          env PLAYWRIGHT_JSON_OUTPUT_FILE="$OUT/nsx-$r-$I.json" npx playwright test --reporter=json --test-list "$WORK/nsx-list.txt" > /dev/null || true
        ;;
    esac
  done
done
