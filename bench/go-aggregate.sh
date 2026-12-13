#!/usr/bin/env bash
# Usage: bench/go-aggregate.sh <JSON list of corpora>
# Proves the CI k=4 parity per repetition, then writes results/go.json and the job summary. With
# BENCH_TOOLS=all it also writes baselines-new/; with vtc it compares vtc against baselines/.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=go
fail=0
mapfile -t corpora < <(jq -r '.[]' <<< "$1")
for CORPUS in "${corpora[@]}"; do
  RAW="$OUT/raw-go-parity-$CORPUS.jsonl"
  for ((r = 1; r <= REPS; r++)); do
    parity go --ref "$(ref_or "go/$CORPUS-ci-k4" "$OUT/naive-$CORPUS-$r-*.json")" --got "$OUT/vtc-$CORPUS-r$r/*/test.json" \
      --set scenario=ci-k4 --set tool=vtc --set "rep=$r" || fail=1
  done
done
"$ROOT/bin/summarize" --suite go --first realistic --out "$ROOT/results/go.json" --markdown "${GITHUB_STEP_SUMMARY:-/dev/stdout}" \
  --tools "go test,vtc" "$OUT"/raw-go-*.jsonl || fail=1
baseline_step go "$OUT"/raw-go-*.jsonl || fail=1
if natives; then
  if [ "${RSS_DOCTOR:-off}" = on ] && [ -s "$ROOT/baselines-new/go.json" ]; then
    jq '.rows |= map(if .tool == "vtc" and .scenario == "cold" then .rss_mb *= 3 else . end)' "$ROOT/baselines-new/go.json" > "$ROOT/baselines-new/go.doctored.json"
    mv "$ROOT/baselines-new/go.doctored.json" "$ROOT/baselines-new/go.json"
  fi
  "$ROOT/bench/rss-budget.sh" "$ROOT/baselines-new/go.json" || fail=1
fi
exit "$fail"
