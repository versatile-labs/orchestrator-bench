#!/usr/bin/env bash
# Usage: bench/pw-aggregate.sh
# Proves each sharded tool ran the reference's tests with the same outcomes, then writes results/playwright.json.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=playwright CORPUS=generated
RAW="$OUT/raw-playwright-parity.jsonl"
fail=0
for ((r = 1; r <= REPS; r++)); do
  parity playwright --ref "$OUT/full-1.json" --got "$OUT/native-$r-*.json" --set scenario=ci-k4 --set "tool=playwright --shard" --set "rep=$r" || fail=1
  parity playwright --ref "$OUT/full-1.json" --got "$OUT/vtc-$r-*.json" --set scenario=ci-k4 --set tool=vtc --set "rep=$r" || fail=1
  parity playwright --ref "$OUT/full-1.json" --got "$OUT/nsx-$r-*.json" --set scenario=ci-k4 --set tool=nsx --set "rep=$r" || fail=1
done
"$ROOT/bin/summarize" --suite playwright --out "$ROOT/results/playwright.json" --markdown "${GITHUB_STEP_SUMMARY:-/dev/stdout}" \
  --tools "playwright (1 job),playwright --shard,vtc,nsx" "$OUT"/raw-playwright-*.jsonl || fail=1
exit "$fail"
