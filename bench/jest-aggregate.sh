#!/usr/bin/env bash
# Usage: bench/jest-aggregate.sh <JSON list of corpora>
# Proves each sharded tool ran the reference's tests with the same outcomes, then writes results/jest.json.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=jest
fail=0
mapfile -t corpora < <(jq -r '.[]' <<< "$1")
for CORPUS in "${corpora[@]}"; do
  RAW="$OUT/raw-jest-parity-$CORPUS.jsonl"
  root="$WORK/$CORPUS"
  for ((r = 1; r <= REPS; r++)); do
    parity jest --root "$root" --ref "$OUT/jest-reference-$CORPUS.json" --got "$OUT/jshard-$CORPUS-$r-*.json" \
      --set scenario=ci-k4 --set "tool=jest --shard" --set "rep=$r" || fail=1
    parity jest --root "$root" --ref "$OUT/jest-reference-$CORPUS.json" --got "$OUT/vtc-jshard-$CORPUS-r$r/*/report-*.json" \
      --set scenario=ci-k4 --set tool=vtc --set "rep=$r" || fail=1
    parity jest --root "$root" --ref "$OUT/jest-reference-$CORPUS.json" --got "$OUT/nsxj-$CORPUS-$r-*.json" \
      --set scenario=ci-k4 --set tool=nsx --set "rep=$r" || fail=1
  done
done
"$ROOT/bin/summarize" --suite jest --first realistic --out "$ROOT/results/jest.json" --markdown "${GITHUB_STEP_SUMMARY:-/dev/stdout}" \
  --tools "jest,jest --shard,vtc,nsx" "$OUT"/raw-jest-*.jsonl || fail=1
exit "$fail"
