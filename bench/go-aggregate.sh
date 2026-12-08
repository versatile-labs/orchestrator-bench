#!/usr/bin/env bash
# Usage: bench/go-aggregate.sh <JSON list of corpora>
# Proves the CI k=4 parity per repetition, then writes results/go.json and the job summary.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=go
fail=0
mapfile -t corpora < <(jq -r '.[]' <<< "$1")
for CORPUS in "${corpora[@]}"; do
  RAW="$OUT/raw-go-parity-$CORPUS.jsonl"
  for ((r = 1; r <= REPS; r++)); do
    parity go --ref "$OUT/naive-$CORPUS-$r-*.json" --got "$OUT/vtc-$CORPUS-r$r/*/test.json" \
      --set scenario=ci-k4 --set tool=vtc --set "rep=$r" || fail=1
  done
done
"$ROOT/bin/summarize" --suite go --first realistic --out "$ROOT/results/go.json" --markdown "${GITHUB_STEP_SUMMARY:-/dev/stdout}" \
  --tools "go test,vtc" "$OUT"/raw-go-*.jsonl || fail=1
"$ROOT/bin/trace-breakdown" --out "$ROOT/results/trace-go.json" --markdown "${GITHUB_STEP_SUMMARY:-/dev/stdout}" "$OUT/trace" || true
exit "$fail"
