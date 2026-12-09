#!/usr/bin/env bash
# Usage: bench/jest-shard.sh <corpus> <shard 1..4>
# One CI shard: Jest's own --shard, shinsoku jest run --shard and NSXBet's jest-orchestrator run-shard.
# shellcheck source=bench/jest-setup.sh
. "$(dirname "$0")/jest-setup.sh"
I="$2"
RAW="$OUT/raw-jest-shard-$CORPUS-$I.jsonl"
jest_env
mkdir -p .shinsoku
if [ -f "$WORK/plan/plan-jest-$CORPUS/jest-times.json" ]; then
  cp "$WORK/plan/plan-jest-$CORPUS/jest-times.json" .shinsoku/jest-times.json
fi
for ((r = 1; r <= REPS; r++)); do
  for tool in $(rotate_measured "$r" jest vtc nsx); do
    case "$tool" in
      jest)
        measure --set scenario=ci-k4 --set "tool=jest --shard" --set "rep=$r" --set phase=run --set "shard=$I" -- \
          npx jest "--shard=$I/4" --json --outputFile="$OUT/jshard-$CORPUS-$r-$I.json" || true
        ;;
      vtc)
        measure --set scenario=ci-k4 --set tool=vtc --set "rep=$r" --set phase=run --set "shard=$I" -- \
          shinsoku jest run --shard "$I/4" --out ".shinsoku/jest-r$r" || true
        mkdir -p "$OUT/vtc-jshard-$CORPUS-r$r"
        cp -r ".shinsoku/jest-r$r/$I" "$OUT/vtc-jshard-$CORPUS-r$r/$I" || true
        ;;
      nsx)
        measure --set scenario=ci-k4 --set tool=nsx --set "rep=$r" --set phase=run --set "shard=$I" -- \
          "$NSXJ" run-shard --root . --assignment "$WORK/plan/plan-jest-$CORPUS/nsx-assignment.json" --shard "$I" \
          --output "$WORK/nsx-timing-$r.json" --report-output "$OUT/nsxj-$CORPUS-$r-$I.json" || true
        ;;
    esac
  done
done
