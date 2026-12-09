#!/usr/bin/env bash
# Usage: bench/jest-affected-aggregate.sh
# Proves, for every change of ci-k4-changed, that each failure of plain `npx jest` over the change also fails under
# every sharded tool and that vtc ran exactly the test files the change reaches (when its build has `--affected`),
# then writes results/jest-affected.json and the job summary. With BENCH_TOOLS=all it also writes baselines-new/; with
# vtc the failures come from the stored references and vtc is compared with baselines/.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
# shellcheck source=bench/jest-affected-reach.sh
. "$ROOT/bench/jest-affected-reach.sh"
SUITE=jest CORPUS=realistic
fail=0
RAW="$OUT/raw-jest-affected-parity-$CORPUS.jsonl"
root="$WORK/$CORPUS"
empty="$OUT/jaffk-empty.json"
echo '{"testResults": []}' > "$empty"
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
  ref="$(ref_or "jest-affected/$CORPUS-changed-cold$sfx" "$OUT/jaff-jest-$CORPUS-changed-cold$sfx-1.json")"
  pairs=("jaffk-vtc-$CORPUS-$id-REP-*-report-*.json:vtc")
  if natives; then
    pairs+=("jaffk-jest-$CORPUS-$id-REP-*.json:jest --shard" "jaffk-nsx-$CORPUS-$id-REP-*-report-*.json:nsx (nx affected)")
  fi
  for ((r = 1; r <= REPS; r++)); do
    for pair in "${pairs[@]}"; do
      glob="${pair%%:*}" tool="${pair#*:}"
      mapfile -t got < <(reports "$OUT/${glob/REP/$r}")
      parity jest --failing-only --root "$root" --ref "$ref" --got "${got[@]}" \
        --set "scenario=$scenario" --set "tool=$tool" --set "rep=$r" || fail=1
      if [ "$tool" = vtc ] && [ -f "$OUT/jaffk-vtc-affected" ]; then
        reach "$id" vtc "${got[@]}" || fail=1
      fi
    done
  done
done
"$ROOT/bin/summarize" --suite jest-affected --first realistic --out "$ROOT/results/jest-affected.json" --markdown "$summary" \
  --tools "jest,jest --shard,nsx (nx affected),vtc" "$OUT"/raw-jest-affected-*.jsonl || fail=1
baseline_step jest-affected "$OUT"/raw-jest-affected-*.jsonl || fail=1
{
  echo "### vtc affected selection and replays (last repetition)"
  echo
  echo '```'
  for f in "$OUT"/jaff-vtc-log-*-"$REPS".txt "$OUT"/jaffk-vtc-log-*-"$REPS"-*.txt; do
    [ -f "$f" ] || continue
    echo "$(basename "$f" .txt): $(grep -hE '^(affected|cache) ' "$f" | tr '\n' ' ')"
  done
  echo '```'
} >> "$summary"
exit "$fail"
