#!/usr/bin/env bash
# Usage: bench/jest-prof.sh <corpus> <shard 1..4>
# Profiles one cold CI shard (fresh Jest cache) of Jest's own --shard and of shinsoku jest run --shard with
# node --cpu-prof in every node process, and splits the CPU time into boot, haste map, transform, gc and test code.
# shellcheck source=bench/jest-setup.sh
. "$(dirname "$0")/jest-setup.sh"
I="$2"
RAW="$OUT/raw-jest-prof-$CORPUS-$I.jsonl"
for tool in jest vtc; do
  prof="$WORK/prof-$tool"
  cache="$WORK/cache-$tool"
  rm -rf "$prof" "$cache"
  mkdir -p "$prof" "$cache"
  case "$tool" in
    jest)
      NODE_OPTIONS="--cpu-prof --cpu-prof-dir=$prof" measure --set scenario=prof-cold --set "tool=jest --shard" --set rep=1 \
        --set phase=run --set "shard=$I" -- npx jest "--shard=$I/4" "--cacheDirectory=$cache" --json \
        --outputFile="$OUT/prof-jest-$CORPUS-$I.json" || true
      ;;
    vtc)
      NODE_OPTIONS="--cpu-prof --cpu-prof-dir=$prof" measure --set scenario=prof-cold --set tool=vtc --set rep=1 \
        --set phase=run --set "shard=$I" -- shinsoku jest run --shard "$I/4" --out .shinsoku/jest-prof -- "--cacheDirectory=$cache" || true
      ;;
  esac
  "$ROOT/bin/cpuprof-split" "$prof" --corpus "$C" --label "$CORPUS shard $I $tool" | tee -a "$OUT/prof-split-$CORPUS.jsonl"
  tar -czf "$OUT/prof-$tool-$CORPUS-$I.tgz" -C "$prof" .
done
