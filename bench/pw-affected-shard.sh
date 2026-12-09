#!/usr/bin/env bash
# Usage: bench/pw-affected-shard.sh <shard from 0>
# One CI shard of each change, every tool's caches restored from its run of the base, as a CI cache would: plain
# `npx playwright test --shard=i/4` (the whole suite), vtc `playwright test --cache` over the plan job's narrowed
# plan, and NSXBet's playwright-orchestrator as `nx affected -t nsx-shard` over the plan job's per project
# assignments (an empty shard of a project runs nothing). Nx's cache cannot hit here: a project the change reaches
# has new inputs, and `nx affected` runs no other.
# shellcheck source=bench/pw-affected-setup.sh
. "$(dirname "$0")/pw-affected-setup.sh"
I="$1"
RAW="$OUT/raw-playwright-affected-shard-$CORPUS-$I.jsonl"
first=1
for id in src fixture fail; do
  use_change "$id"
  SFX="$(suffix "$id")"
  scenario="ci-k4-changed$SFX"
  P="$WORK/plan/plan-affected-$CORPUS/$id"
  if [ "$first" = 1 ]; then
    pw_affected_env
    fill_base ""
    first=0
  fi
  for f in "$P"/nsx/*.json; do
    [ -f "$f" ] || continue
    mkdir -p "tests/$(basename "$f" .json)/.nsx-plan"
    cp "$f" "tests/$(basename "$f" .json)/.nsx-plan/assignment.json"
  done
  for ((r = 1; r <= REPS; r++)); do
    for tool in $(rotate_measured "$r" native vtc nsx); do
      reset warm
      case "$tool" in
        native)
          measure --set "scenario=$scenario" --set "tool=playwright --shard" --set "rep=$r" --set phase=run --set "shard=$I" --set "change=$id" -- \
            env PLAYWRIGHT_JSON_OUTPUT_FILE="$OUT/paffk-pw-$CORPUS-$id-$r-$I.json" npx playwright test --reporter=json "--shard=$((I + 1))/4" > /dev/null || true
          ;;
        vtc)
          cp "$P/vtc-plan.json" .shinsoku/playwright-plan.json
          measure --set "scenario=$scenario" --set tool=vtc --set "rep=$r" --set phase=run --set "shard=$I" --set "change=$id" -- \
            sh -c "shinsoku playwright test --shard $I --cache --out .shinsoku/k$r/$I > '$OUT/paffk-vtc-log-$CORPUS-$id-$r-$I.txt' 2>&1" || true
          cp ".shinsoku/k$r/$I/report.json" "$OUT/paffk-vtc-$CORPUS-$id-$r-$I.json" 2> /dev/null || true
          ;;
        nsx)
          measure --set "scenario=$scenario" --set "tool=nsx (nx affected)" --set "rep=$r" --set phase=run --set "shard=$I" --set "change=$id" -- \
            sh -c "SHARD=$((I + 1)) npx nx affected -t nsx-shard --base='$BASE_REV' --head=HEAD --outputStyle=static > '$OUT/paffk-nsx-log-$CORPUS-$id-$r-$I.txt' 2>&1" || true
          nsx_reports "$OUT/paffk-nsx-$CORPUS-$id-$r-$I"
          ;;
      esac
    done
  done
  cd "$WORK"
done
