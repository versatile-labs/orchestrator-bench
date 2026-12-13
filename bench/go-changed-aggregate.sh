#!/usr/bin/env bash
# Usage: bench/go-changed-aggregate.sh <JSON list of corpora>
# Proves, for every change of ci-k4-changed, that each failure go test reports also fails under vtc,
# then writes results/go-changed.json and the job summary. With BENCH_TOOLS=all it also writes
# baselines-new/; with vtc the failures come from the stored references and vtc is compared with baselines/.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=go
fail=0
mapfile -t corpora < <(jq -r '.[]' <<< "$1")
summary="${GITHUB_STEP_SUMMARY:-/dev/stdout}"
for CORPUS in "${corpora[@]}"; do
  RAW="$OUT/raw-go-changed-parity-$CORPUS.jsonl"
  for rep in 1 2 3 4 5 fail; do
    scenario=ci-k4-changed
    if [ "$rep" = fail ]; then scenario=ci-k4-changed-injected-failure; fi
    got=("$OUT"/chgk-vtc-"$CORPUS"-"$rep"-*.json)
    if [ ! -e "${got[0]}" ]; then got=(/dev/null); fi
    parity go --failing-only --ref "$(ref_or "go-changed/$CORPUS-ci-k4-changed-$rep" "$OUT/chgk-go-$CORPUS-$rep-*.json")" --got "${got[@]}" \
      --set "scenario=$scenario" --set tool=vtc --set "rep=$rep" || fail=1
    if natives; then
      restored=("$OUT"/chgk-vtcr-"$CORPUS"-"$rep"-*.json)
      if [ ! -e "${restored[0]}" ]; then restored=(/dev/null); fi
      parity go --failing-only --ref "$OUT/chgk-go-$CORPUS-$rep-*.json" --got "${restored[@]}" \
        --set "scenario=$scenario" --set "tool=vtc (restored cache)" --set "rep=$rep" || fail=1
      gotest=("$OUT"/chgk-gocache-"$CORPUS"-"$rep"-*.json)
      if [ ! -e "${gotest[0]}" ]; then gotest=(/dev/null); fi
      parity go --failing-only --ref "$OUT/chgk-go-$CORPUS-$rep-*.json" --got "${gotest[@]}" \
        --set "scenario=$scenario" --set "tool=go test (setup-go cache)" --set "rep=$rep" || fail=1
    fi
  done
done
"$ROOT/bin/summarize" --suite go-changed --first realistic --out "$ROOT/results/go-changed.json" --markdown "$summary" \
  --tools "go test,go test (setup-go cache),vtc,vtc (restored cache)" "$OUT"/raw-go-changed-*.jsonl || fail=1
baseline_step go-changed "$OUT"/raw-go-changed-*.jsonl || fail=1
{
  echo "### Shards where vtc ran no test (inputs unchanged since the base, or nothing affected in the shard)"
  echo
  for CORPUS in "${corpora[@]}"; do
    runs="$(jq -s '[.[] | select(.tool == "vtc" and .phase == "run" and .kind == null)] | length' "$OUT"/raw-go-changed-shard-"$CORPUS"-*.jsonl || echo 0)"
    echo "- $CORPUS: $(find "$OUT" -maxdepth 1 -name "chgk-skip-$CORPUS-*" | wc -l) of $runs shard runs"
  done
} >> "$summary"
exit "$fail"
