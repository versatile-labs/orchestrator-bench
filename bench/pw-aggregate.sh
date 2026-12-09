#!/usr/bin/env bash
# Usage: bench/pw-aggregate.sh <JSON list of corpora>
# Proves each sharded tool ran the reference's tests with the same outcomes, measures how close its
# slowest shard gets to the ideal split, then writes results/playwright.json. With BENCH_TOOLS=all it also
# writes baselines-new/; with vtc only vtc is checked, against the stored reference, and compared with baselines/.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=playwright
fail=0
mapfile -t corpora < <(jq -r '.[]' <<< "$1")
for CORPUS in "${corpora[@]}"; do
  RAW="$OUT/raw-playwright-parity-$CORPUS.jsonl"
  K="$(shards_of "$CORPUS")"
  ref="$(ref_or "playwright/$CORPUS" "$OUT/full-$CORPUS-1.json")"
  pairs=("vtc:vtc")
  if natives; then
    pairs=("native:playwright --shard" "vtc:vtc" "nsx:nsx")
  fi
  for ((r = 1; r <= REPS; r++)); do
    for pair in "${pairs[@]}"; do
      prefix="${pair%%:*}" tool="${pair#*:}"
      parity playwright --ref "$ref" --got "$OUT/$prefix-$CORPUS-$r-*.json" --set "scenario=ci-k$K" --set "tool=$tool" --set "rep=$r" || fail=1
      "$ROOT/bin/balance" --ref "$ref" --shards "$K" --got "$OUT/$prefix-$CORPUS-$r-*.json" --record "$RAW" \
        --set "suite=$SUITE" --set "corpus=$CORPUS" --set "scenario=ci-k$K" --set "tool=$tool" --set "rep=$r" || true
    done
  done
done
"$ROOT/bin/summarize" --suite playwright --first realistic --out "$ROOT/results/playwright.json" --markdown "${GITHUB_STEP_SUMMARY:-/dev/stdout}" \
  --tools "playwright (1 job),playwright --shard,vtc,nsx" "$OUT"/raw-playwright-*.jsonl || fail=1
baseline_step playwright "$OUT"/raw-playwright-*.jsonl || fail=1
exit "$fail"
