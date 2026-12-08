#!/usr/bin/env bash
# Usage: bench/jest-aggregate.sh <corpus root used by the jobs>
# Proves each sharded tool ran the reference's tests with the same outcomes, then writes results/jest.json.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=jest CORPUS=mobx
RAW="$OUT/raw-jest-parity.jsonl"
root="$1"
fail=0
for ((r = 1; r <= REPS; r++)); do
  parity jest --root "$root" --ref "$OUT/jest-reference.json" --got "$OUT/jshard-$r-*.json" \
    --set scenario=ci-k4 --set "tool=jest --shard" --set "rep=$r" || fail=1
  parity jest --root "$root" --ref "$OUT/jest-reference.json" --got "$OUT/vtc-jest-r$r/*/report-*.json" \
    --set scenario=ci-k4 --set tool=vtc --set "rep=$r" || fail=1
done
"$ROOT/bin/summarize" --suite jest --out "$ROOT/results/jest.json" --markdown "${GITHUB_STEP_SUMMARY:-/dev/stdout}" \
  --tools "jest,jest --shard,vtc" "$OUT"/raw-jest-*.jsonl || fail=1
exit "$fail"
