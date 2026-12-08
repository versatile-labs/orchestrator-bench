#!/usr/bin/env bash
# Usage: bench/jest-shard.sh <shard 1..4>
# One CI shard: Jest's own --shard against shinsoku jest run --shard, both from the same tree.
# shellcheck source=bench/jest-setup.sh
. "$(dirname "$0")/jest-setup.sh"
I="$1"
RAW="$OUT/raw-jest-shard-$I.jsonl"
mkdir -p .shinsoku
cp "$WORK/plan-jest/jest-times.json" .shinsoku/jest-times.json
for ((r = 1; r <= REPS; r++)); do
  for tool in $(rotate "$r" jest vtc); do
    case "$tool" in
      jest)
        measure --set scenario=ci-k4 --set "tool=jest --shard" --set "rep=$r" --set phase=run --set "shard=$I" -- \
          npx jest "--shard=$I/4" --json --outputFile="$OUT/jshard-$r-$I.json" || true
        ;;
      vtc)
        measure --set scenario=ci-k4 --set tool=vtc --set "rep=$r" --set phase=run --set "shard=$I" -- \
          shinsoku jest run --shard "$I/4" --out ".shinsoku/jest-r$r" || true
        mkdir -p "$OUT/vtc-jest-r$r"
        cp -r ".shinsoku/jest-r$r/$I" "$OUT/vtc-jest-r$r/$I" || true
        ;;
    esac
  done
done
