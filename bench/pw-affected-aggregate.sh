#!/usr/bin/env bash
# Usage: bench/pw-affected-aggregate.sh
# Proves, for every change of ci-k4-changed, that each failure of plain `npx playwright test` over the change also
# fails under every sharded tool and that vtc ran exactly the spec files the change reaches, then writes
# results/playwright-affected.json and the job summary. With BENCH_TOOLS=all it also writes
# baselines-new/; with vtc the failures come from the stored references and vtc is compared with baselines/.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
# shellcheck source=bench/pw-affected-reach.sh
. "$ROOT/bench/pw-affected-reach.sh"
SUITE=playwright CORPUS=realistic
fail=0
RAW="$OUT/raw-playwright-affected-parity-$CORPUS.jsonl"
empty="$OUT/paffk-empty.json"
echo '{"suites": []}' > "$empty"
summary="${GITHUB_STEP_SUMMARY:-/dev/stdout}"

# reports <glob>: the files the glob names, or an empty report when a tool ran nothing.
reports() {
  local files
  mapfile -t files < <(compgen -G "$1" || true)
  if [ "${#files[@]}" -eq 0 ]; then files=("$empty"); fi
  printf '%s\n' "${files[@]}"
}

for id in src fixture fail; do
  sfx="$(suffix "$id")"
  scenario="ci-k4-changed$sfx"
  ref="$(ref_or "playwright-affected/$CORPUS-changed-cold$sfx" "$OUT/paff-pw-$CORPUS-changed-cold$sfx-1.json")"
  pairs=("paffk-vtc-$CORPUS-$id-REP-*.json:vtc")
  if natives; then
    pairs+=("paffk-pw-$CORPUS-$id-REP-*.json:playwright --shard" "paffk-nsx-$CORPUS-$id-REP-*-report-*.json:nsx (nx affected)")
  fi
  for ((r = 1; r <= REPS; r++)); do
    for pair in "${pairs[@]}"; do
      glob="${pair%%:*}" tool="${pair#*:}"
      mapfile -t got < <(reports "$OUT/${glob/REP/$r}")
      parity playwright --failing-only --ref "$ref" --got "${got[@]}" \
        --set "scenario=$scenario" --set "tool=$tool" --set "rep=$r" || fail=1
      if [ "$tool" = vtc ]; then
        reach "$id" vtc "${got[@]}" || fail=1
      fi
    done
  done
done
"$ROOT/bin/summarize" --suite playwright-affected --first realistic --out "$ROOT/results/playwright-affected.json" --markdown "$summary" \
  --tools "playwright (1 job),playwright --shard,nsx (nx affected),vtc" "$OUT"/raw-playwright-affected-*.jsonl || fail=1
baseline_step playwright-affected "$OUT"/raw-playwright-affected-*.jsonl || fail=1
{
  echo "### vtc result-cache replays (last repetition)"
  echo
  echo '```'
  for f in "$OUT"/paff-vtc-log-*-"$REPS".txt "$OUT"/paffk-vtc-log-*-"$REPS"-*.txt; do
    [ -f "$f" ] || continue
    echo "$(basename "$f" .txt): $(grep -hiE 'replay|cache|plan' "$f" | head -n 4 | tr '\n' ' ')"
  done
  echo '```'
} >> "$summary"
exit "$fail"
