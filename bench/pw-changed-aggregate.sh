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
PEER="playwright --only-changed --shard"
wall_gate='[.[] | select(.scenario == "ci-k4-changed" and .tool == "vtc")][0].wall_s as $v
  | ([.[] | select(.scenario == "ci-k4-changed" and .tool == $peer)][0].wall_s) as $p
  | ($base | [.rows[] | select(.scenario == "ci-k4-changed" and .tool == "vtc")][0].wall_s) as $b
  | if ($p != null and $v > $p) then error("vtc wall \($v) s is above \($peer) \($p) s")
    elif ($b != null and $v > $b * 1.05) then error("vtc wall \($v) s is above its baseline \($b) s (5% runner noise allowed)")
    else "vtc wall \($v) s, peer \($p) s, baseline \($b) s" end'
jq -e -r --arg peer "$PEER" --slurpfile base "$ROOT/baselines/playwright-changed.json" '. as $all | ($base[0]) as $base | $all | '"$wall_gate" \
  "$ROOT/results/playwright-changed.json" || fail=1
jq -r --arg peer "$PEER" '[.[] | select(.scenario == "ci-k4-changed" and (.tool == "vtc" or .tool == $peer)) | "\(.tool) CPU \(.cpu_s) s (information, not gated)"] | .[]' "$ROOT/results/playwright-changed.json"
baseline_step playwright-changed "$OUT"/raw-playwright-changed-*.jsonl || fail=1
exit "$fail"
