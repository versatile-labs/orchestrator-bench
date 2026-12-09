#!/usr/bin/env bash
# Usage: bench/pw-cache-aggregate.sh
# Proves each sharded tool, vtc replaying from its result cache included, ran the whole suite with the
# reference's outcomes, measures its balance, then writes results/playwright-cache.json and how many files
# vtc replayed. With BENCH_TOOLS=all it also writes baselines-new/; with vtc it compares with baselines/.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=playwright CORPUS=realistic K=4 SCEN=ci-k4-warm-cache
fail=0
RAW="$OUT/raw-playwright-cache-parity-$CORPUS.jsonl"
ref="$(ref_or "playwright-cache/$CORPUS" "$OUT/warmfull-$CORPUS-1.json")"
if ! natives && [ ! -f "$ref" ]; then
  echo "::error::no stored reference $ref: seed baselines/playwright-cache.json and baselines/refs/playwright-cache/ from a tools=all run on main" >&2
  exit 1
fi
for f in "$OUT"/cache-fill-"$CORPUS"-*.txt; do
  if ! grep -Eq '^cache +[0-9]+ files? replayed, [1-9][0-9]* files? stored' "$f"; then
    echo "::error::$(basename "$f"): the unmeasured run stored nothing, so the measured runs cannot replay: $(grep -h '^shard ' "$f" | head -1)" >&2
    fail=1
  fi
done
for f in "$OUT"/cache-rep-"$CORPUS"-*.txt; do
  if ! grep -Eq '^cache +[1-9][0-9]* files? replayed, 0 files stored' "$f"; then
    echo "::error::$(basename "$f"): the measured run did not replay every file: $(grep -h '^cache ' "$f" | head -1)" >&2
    fail=1
  fi
done
pairs=("vtc-warm:vtc")
if natives; then
  pairs=("native-warm:playwright --shard" "vtc-warm:vtc" "nocache-warm:vtc (no cache)")
fi
for ((r = 1; r <= REPS; r++)); do
  for pair in "${pairs[@]}"; do
    prefix="${pair%%:*}" tool="${pair#*:}"
    parity playwright --ref "$ref" --got "$OUT/$prefix-$CORPUS-$r-*.json" --set "scenario=$SCEN" --set "tool=$tool" --set "rep=$r" || fail=1
    "$ROOT/bin/balance" --ref "$ref" --shards "$K" --got "$OUT/$prefix-$CORPUS-$r-*.json" --record "$RAW" \
      --set "suite=$SUITE" --set "corpus=$CORPUS" --set "scenario=$SCEN" --set "tool=$tool" --set "rep=$r" || true
  done
done
summary="${GITHUB_STEP_SUMMARY:-/dev/stdout}"
"$ROOT/bin/summarize" --suite playwright-cache --first realistic --out "$ROOT/results/playwright-cache.json" --markdown "$summary" \
  --tools "playwright (1 job),playwright --shard,vtc (no cache),vtc" "$OUT"/raw-playwright-cache-*.jsonl || fail=1
baseline_step playwright-cache "$OUT"/raw-playwright-cache-*.jsonl || fail=1
{
  echo "### Files vtc replayed from its result cache"
  echo
  for f in "$OUT"/cache-fill-"$CORPUS"-*.txt "$OUT"/cache-rep-"$CORPUS"-*.txt; do
    [ -f "$f" ] || continue
    echo "- $(basename "$f" .txt): $(grep -h '^cache ' "$f" | head -1)"
  done
} >> "$summary"
exit "$fail"
