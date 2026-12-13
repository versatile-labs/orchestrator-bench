#!/usr/bin/env bash
# Usage: bench/pw-changed-aggregate.sh
# Proves each sharded tool ran the tests `playwright --only-changed` reaches with the same outcomes,
# measures its balance, then writes results/playwright-changed.json. With BENCH_TOOLS=all it also writes
# baselines-new/; with vtc only vtc is checked, against the stored reference, and compared with baselines/.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=playwright CORPUS=realistic K=4
fail=0
RAW="$OUT/raw-playwright-changed-parity-$CORPUS.jsonl"
ref="$(ref_or "playwright-changed/$CORPUS" "$OUT/chgfull-$CORPUS-1.json")"
if ! natives && [ ! -f "$ref" ]; then
  echo "::error::no stored reference $ref: seed baselines/playwright-changed.json and baselines/refs/playwright-changed/ from a tools=all run on main" >&2
  exit 1
fi
pairs=("vtc-chg:vtc")
if natives; then
  pairs=("native-chg:playwright --only-changed --shard" "vtc-chg:vtc" "nsx-chg:nsx")
fi
for ((r = 1; r <= REPS; r++)); do
  for pair in "${pairs[@]}"; do
    prefix="${pair%%:*}" tool="${pair#*:}"
    parity playwright --ref "$ref" --got "$OUT/$prefix-$CORPUS-$r-*.json" --set scenario=ci-k4-changed --set "tool=$tool" --set "rep=$r" || fail=1
    "$ROOT/bin/balance" --ref "$ref" --shards "$K" --got "$OUT/$prefix-$CORPUS-$r-*.json" --record "$RAW" \
      --set "suite=$SUITE" --set "corpus=$CORPUS" --set scenario=ci-k4-changed --set "tool=$tool" --set "rep=$r" || true
  done
done
"$ROOT/bin/summarize" --suite playwright-changed --first realistic --out "$ROOT/results/playwright-changed.json" --markdown "${GITHUB_STEP_SUMMARY:-/dev/stdout}" \
  --tools "playwright --only-changed (1 job),playwright --only-changed --shard,vtc,nsx" "$OUT"/raw-playwright-changed-*.jsonl || fail=1
if natives; then
  jq -s -e '
    [.[] | select(.scenario == "ci-k4-changed" and .phase == "run" and (.tool == "vtc" or .tool == "playwright --only-changed --shard"))]
    | group_by(.tool, .rep) | map({tool: .[0].tool, cpu: (map(.cpu_s) | add)})
    | group_by(.tool) | map({key: .[0].tool, value: (map(.cpu) | sort | .[length / 2 | floor])}) | from_entries
    | (.vtc <= .["playwright --only-changed --shard"]) or (error("vtc CPU \(.vtc) s is above playwright --only-changed --shard \(.["playwright --only-changed --shard"]) s"))' \
    "$OUT"/raw-playwright-changed-shard-*.jsonl > /dev/null || fail=1
fi
baseline_step playwright-changed "$OUT"/raw-playwright-changed-*.jsonl || fail=1
exit "$fail"
