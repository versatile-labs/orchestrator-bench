#!/usr/bin/env bash
# Usage: bench/pw-changed-shard.sh <shard from 0>
# One CI shard of the change for each tool, rotated each repetition: `playwright --only-changed --shard`,
# vtc's narrowed plan and NSXBet/test-orchestrator's assignment of the changed list. With BENCH_TOOLS=vtc
# only vtc runs. An empty shard of the other orchestrator runs nothing.
# shellcheck source=bench/pw-changed-setup.sh
. "$(dirname "$0")/pw-changed-setup.sh"
I="$1"
RAW="$OUT/raw-playwright-changed-shard-$CORPUS-$I.jsonl"
P="$WORK/plan/plan-changed-$CORPUS"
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
        measure --set "scenario=$SCEN" --set "tool=playwright --only-changed --shard" --set "rep=$r" --set phase=run --set "shard=$I" -- \
          env PLAYWRIGHT_JSON_OUTPUT_FILE="$OUT/native-chg-$CORPUS-$r-$I.json" npx playwright test --reporter=json "--only-changed=$BASE_REV" "--shard=$((I + 1))/$K" > /dev/null || true
        ;;
      vtc)
        measure --set "scenario=$SCEN" --set tool=vtc --set "rep=$r" --set phase=run --set "shard=$I" -- \
          shinsoku playwright test --shard "$I" --out ".shinsoku/playwright/r$r/$I" || true
        cp ".shinsoku/playwright/r$r/$I/report.json" "$OUT/vtc-chg-$CORPUS-$r-$I.json" || true
        ;;
      nsx)
        measure --set "scenario=$SCEN" --set tool=nsx --set "rep=$r" --set phase=run --set "shard=$I" -- \
          sh -c "if [ -s '$WORK/nsx-list.txt' ]; then PLAYWRIGHT_JSON_OUTPUT_FILE='$OUT/nsx-chg-$CORPUS-$r-$I.json' npx playwright test --reporter=json --test-list '$WORK/nsx-list.txt' > /dev/null; fi" || true
        ;;
    esac
  done
done
