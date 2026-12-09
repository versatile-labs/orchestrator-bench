#!/usr/bin/env bash
# Usage: bench/jest-aggregate.sh <JSON list of corpora>
# Proves each sharded tool ran the reference's tests with the same outcomes, then writes results/jest.json.
# With BENCH_TOOLS=all it also writes baselines-new/; with vtc only vtc is checked, against the stored
# reference, and compared with baselines/.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=jest
fail=0
mapfile -t corpora < <(jq -r '.[]' <<< "$1")
for CORPUS in "${corpora[@]}"; do
  RAW="$OUT/raw-jest-parity-$CORPUS.jsonl"
  root="$WORK/$CORPUS"
  for ((r = 1; r <= REPS; r++)); do
    ref="$(ref_or "jest/$CORPUS-ci-k4" "$OUT/jest-reference-$CORPUS.json")"
    parity jest --root "$root" --ref "$ref" --got "$OUT/vtc-jshard-$CORPUS-r$r/*/report-*.json" \
      --set scenario=ci-k4 --set tool=vtc --set "rep=$r" || fail=1
    if natives; then
      parity jest --root "$root" --ref "$ref" --got "$OUT/jshard-$CORPUS-$r-*.json" \
        --set scenario=ci-k4 --set "tool=jest --shard" --set "rep=$r" || fail=1
      parity jest --root "$root" --ref "$ref" --got "$OUT/nsxj-$CORPUS-$r-*.json" \
        --set scenario=ci-k4 --set tool=nsx --set "rep=$r" || fail=1
    fi
  done
done
"$ROOT/bin/summarize" --suite jest --first realistic --out "$ROOT/results/jest.json" --markdown "${GITHUB_STEP_SUMMARY:-/dev/stdout}" \
  --tools "jest,jest --shard,vtc,nsx" "$OUT"/raw-jest-*.jsonl || fail=1
baseline_step jest "$OUT"/raw-jest-*.jsonl || fail=1
exit "$fail"
