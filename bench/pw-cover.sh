#!/usr/bin/env bash
# Usage: bench/pw-cover.sh
# The playwright-coverage job: vtc's `select: playwright-coverage` against `playwright --only-changed` and
# the full run, on a change to the application's source. Opt-in; no other workflow runs it.
# Warm-up on the history before the change: `shinsoku shadow` at each warm commit runs the selection and the
# full run on one tree; the full run records which sources each spec loaded and the agreements earn trust.
# Then, for each change: the plain full run (the reference), `--only-changed`, and vtc's plan and shard.
# Parity: every failure of the full run must fail under the tool (parity --failing-only).
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=playwright CORPUS=coverage
(cd "$ROOT/corpora/playwright" && npm ci --no-audit --no-fund)
C="$WORK/cover"
eval "$("$ROOT/bench/pw-cover-prep.sh" "$C" | sed -n -E 's/^(BASE|WARM|SCENARIOS)=(.*)$/\1="\2"/p')"
cp -a "$ROOT/corpora/playwright/node_modules" "$C/node_modules"
cd "$C"
npx playwright install --with-deps chromium
export CI=true
fail=0
SUMMARY="$OUT/summary-coverage.md"
RAW="$OUT/raw-playwright-coverage.jsonl"
: > "$RAW"

now() { echo "$EPOCHREALTIME"; }
elapsed() { awk -v a="$1" -v b="$2" 'BEGIN { printf "%.3f", b - a }'; }
median() { sort -n | awk '{ v[NR] = $1 } END { print (NR % 2) ? v[(NR + 1) / 2] : (v[NR / 2] + v[NR / 2 + 1]) / 2 }'; }
files_of() { jq '[.. | objects | select(has("specs")) | .file] | unique | length' "$1"; }
tests_of() { jq '[.. | objects | select(has("specs")) | .specs[] | .tests[]] | length' "$1"; }

record_env "node=$(node --version)" "playwright=$(jq -r .version node_modules/@playwright/test/package.json)"

git -c advice.detachedHead=false checkout -q "$BASE"
prev="$BASE"
warm=0
for c in $(git rev-list --reverse "$BASE..$WARM"); do
  git -c advice.detachedHead=false checkout -q "$c"
  warm=$((warm + 1))
  echo "::group::shadow $warm at $(git log -1 --format=%s)"
  shinsoku shadow --base "$prev" || echo "::warning::shadow $warm exited $?"
  echo "::endgroup::"
  prev="$c"
done
shinsoku shadow status || true
echo "::group::coverage map"
ls -la .shinsoku/playwright-coverage || true
jq -c '{step, commit, dirty, facts, specs: (.specs | length), sample: (.specs | to_entries | .[0:2] | map({key, n: (.value | length), first: .value[0:4]}))}' .shinsoku/playwright-coverage/*.json || true
echo "warm=$WARM base=$BASE head=$(git rev-parse HEAD)"
echo "::endgroup::"
{
  echo "### playwright-coverage"
  echo
  echo "vtc \`$(cat "$TOOLS/vtc.sha" 2> /dev/null || echo unknown)\`; warm-up: $warm shadow runs."
  echo
  echo '```'
  shinsoku shadow status 2>&1 || true
  echo '```'
  echo
  echo "| change | specs (vtc / only-changed / full) | tests (vtc / only-changed / full) | wall s (vtc plan+run / only-changed / full) | parity vtc | parity only-changed |"
  echo "| --- | --- | --- | --- | --- | --- |"
} > "$SUMMARY"

run_scenario() {
  local sc="$1" r vt=() nt=() ft=() t0 t1 p1 p2 verdict_v verdict_n
  git -c advice.detachedHead=false checkout -q "$sc"
  for ((r = 1; r <= REPS; r++)); do
    t0="$(now)"
    PLAYWRIGHT_JSON_OUTPUT_FILE="$OUT/full-$sc-$r.json" npx playwright test --reporter=json > /dev/null || true
    t1="$(now)"
    ft+=("$(elapsed "$t0" "$t1")")
    t0="$(now)"
    PLAYWRIGHT_JSON_OUTPUT_FILE="$OUT/native-$sc-$r.json" npx playwright test --reporter=json "--only-changed=$WARM" > /dev/null || true
    t1="$(now)"
    nt+=("$(elapsed "$t0" "$t1")")
    t0="$(now)"
    shinsoku playwright plan e2e --shards 1 --since "$WARM" > "$OUT/plan-$sc-$r.txt" 2>&1 || true
    shinsoku playwright test --shard 0 --out ".shinsoku/pw/$sc-$r" || true
    t1="$(now)"
    vt+=("$(elapsed "$t0" "$t1")")
    cp ".shinsoku/pw/$sc-$r/report.json" "$OUT/vtc-$sc-$r.json" || true
  done
  verdict_v=SAME
  verdict_n=SAME
  for ((r = 1; r <= REPS; r++)); do
    parity playwright --root "$C" --failing-only --ref "$OUT/full-$sc-$r.json" --got "$OUT/vtc-$sc-$r.json" \
      --set "scenario=$sc" --set tool=vtc --set "rep=$r" || verdict_v=DIFF
    parity playwright --root "$C" --failing-only --ref "$OUT/full-$sc-$r.json" --got "$OUT/native-$sc-$r.json" \
      --set "scenario=$sc" --set tool=only-changed --set "rep=$r" || verdict_n=DIFF
  done
  if [ "$verdict_v" = DIFF ]; then
    fail=1
  fi
  p1="$(printf '%s\n' "${vt[@]}" | median)"
  p2="$(printf '%s\n' "${nt[@]}" | median)"
  printf '| %s | %s / %s / %s | %s / %s / %s | %s / %s / %s | %s | %s |\n' "$sc" \
    "$(files_of "$OUT/vtc-$sc-1.json")" "$(files_of "$OUT/native-$sc-1.json")" "$(files_of "$OUT/full-$sc-1.json")" \
    "$(tests_of "$OUT/vtc-$sc-1.json")" "$(tests_of "$OUT/native-$sc-1.json")" "$(tests_of "$OUT/full-$sc-1.json")" \
    "$p1" "$p2" "$(printf '%s\n' "${ft[@]}" | median)" "$verdict_v" "$verdict_n" >> "$SUMMARY"
}

for sc in $SCENARIOS; do
  run_scenario "$sc"
done
cat "$SUMMARY" >> "${GITHUB_STEP_SUMMARY:-/dev/stdout}"
exit "$fail"
