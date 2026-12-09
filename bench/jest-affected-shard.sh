#!/usr/bin/env bash
# Usage: bench/jest-affected-shard.sh <shard 1..4>
# One CI shard of each change, every tool's caches restored from its run of the base, as a CI cache would: plain
# `npx jest --shard=i/4` (the whole suite), vtc `jest run --affected --base <base> --shard i/4` with its result store
# and the planner's timings, and NSXBet's jest-orchestrator as `nx affected -t nsx-shard` over the plan job's per
# project assignments (an empty shard of a project runs nothing). Nx's cache cannot hit here: a project the change
# reaches has new inputs, and `nx affected` runs no other.
# shellcheck source=bench/jest-affected-setup.sh
. "$(dirname "$0")/jest-affected-setup.sh"
I="$1"
RAW="$OUT/raw-jest-affected-shard-$CORPUS-$I.jsonl"
first=1
for id in src fixture fail; do
  use_change "$id"
  SFX="$(suffix "$id")"
  scenario="ci-k4-changed$SFX"
  P="$WORK/plan/plan-affected-$CORPUS/$id"
  if [ "$first" = 1 ]; then
    jest_affected_env
    if [ "$AFFECTED" = yes ]; then touch "$OUT/jaffk-vtc-affected"; fi
    fill_base ""
    first=0
  fi
  for f in "$P"/nsx/*.json; do
    [ -f "$f" ] || continue
    mkdir -p "packages/$(basename "$f" .json)/.nsx-plan"
    cp "$f" "packages/$(basename "$f" .json)/.nsx-plan/assignment.json"
  done
  for ((r = 1; r <= REPS; r++)); do
    for tool in $(rotate_measured "$r" jest vtc nsx); do
      reset warm
      case "$tool" in
        jest)
          measure --set "scenario=$scenario" --set "tool=jest --shard" --set "rep=$r" --set phase=run --set "shard=$I" --set "change=$id" -- \
            npx jest "--shard=$I/4" --json --outputFile="$OUT/jaffk-jest-$CORPUS-$id-$r-$I.json" || true
          ;;
        vtc)
          mkdir -p .shinsoku
          cp "$P/jest-times.json" .shinsoku/jest-times.json 2> /dev/null || true
          vtc_args ".shinsoku/k$r" "$I/4"
          measure --set "scenario=$scenario" --set tool=vtc --set "rep=$r" --set phase=run --set "shard=$I" --set "change=$id" -- \
            "${VTC[@]}" > "$OUT/jaffk-vtc-log-$CORPUS-$id-$r-$I.txt" 2>&1 || true
          for f in ".shinsoku/k$r/$I"/report-*.json; do
            if [ -f "$f" ]; then cp "$f" "$OUT/jaffk-vtc-$CORPUS-$id-$r-$I-$(basename "$f")"; fi
          done
          ;;
        nsx)
          measure --set "scenario=$scenario" --set "tool=nsx (nx affected)" --set "rep=$r" --set phase=run --set "shard=$I" --set "change=$id" -- \
            sh -c "SHARD=$I npx nx affected -t nsx-shard --base='$BASE_REV' --head=HEAD --outputStyle=static > '$OUT/jaffk-nsx-log-$CORPUS-$id-$r-$I.txt' 2>&1" || true
          nsx_reports "$OUT/jaffk-nsx-$CORPUS-$id-$r-$I"
          ;;
      esac
    done
  done
  cd "$WORK"
done
