#!/usr/bin/env bash
# Usage: bench/pw-aggregate.sh <JSON list of corpora>
# Proves each sharded tool ran the reference's tests with the same outcomes, measures how close its
# slowest shard gets to the ideal split, then writes results/playwright.json.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=playwright
fail=0
mapfile -t corpora < <(jq -r '.[]' <<< "$1")
for CORPUS in "${corpora[@]}"; do
  RAW="$OUT/raw-playwright-parity-$CORPUS.jsonl"
  K="$(shards_of "$CORPUS")"
  ref="$OUT/full-$CORPUS-1.json"
  for ((r = 1; r <= REPS; r++)); do
    for pair in "native:playwright --shard" "vtc:vtc" "nsx:nsx"; do
      prefix="${pair%%:*}" tool="${pair#*:}"
      parity playwright --ref "$ref" --got "$OUT/$prefix-$CORPUS-$r-*.json" --set "scenario=ci-k$K" --set "tool=$tool" --set "rep=$r" || fail=1
      "$ROOT/bin/balance" --ref "$ref" --shards "$K" --got "$OUT/$prefix-$CORPUS-$r-*.json" --record "$RAW" \
        --set "suite=$SUITE" --set "corpus=$CORPUS" --set "scenario=ci-k$K" --set "tool=$tool" --set "rep=$r" || true
    done
  done
done
"$ROOT/bin/summarize" --suite playwright --first realistic --out "$ROOT/results/playwright.json" --markdown "${GITHUB_STEP_SUMMARY:-/dev/stdout}" \
  --tools "playwright (1 job),playwright --shard,vtc,nsx" "$OUT"/raw-playwright-*.jsonl || fail=1
exit "$fail"
