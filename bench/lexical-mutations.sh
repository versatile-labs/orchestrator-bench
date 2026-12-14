#!/usr/bin/env bash
# Usage: bench/lexical-mutations.sh learn | mutate <name> | aggregate <dir>
# Correctness of the Playwright selection on Lexical. `learn` runs the base commit (LEXICAL_P) twice with the plain
# suite, to know which specs fail or flake with no change, and once as vtc does to learn its coverage map. `mutate`
# applies one patch of corpora/realworld/lexical-mutations/, selects specs with `playwright --only-changed` and with
# `shinsoku playwright plan --since`, then runs the whole suite: the specs that fail there (minus the base failures)
# are the truth, and a selection that misses one is a false negative. `aggregate` joins every mutation into a table.
# Environment: MUT_VTC_BUILD (select.build for playwright-coverage; empty omits it).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
W="${RUNNER_TEMP:-/tmp}/mut"
OUT="$W/out"
R="$W/lexical"
STATE="$W/state"
MUTS="$ROOT/corpora/realworld/lexical-mutations"
BUILD="${MUT_VTC_BUILD:-}"
STORE="${XDG_CACHE_HOME:-$HOME/.cache}/shinsoku/results"
export PATH="${RUNNER_TEMP:-/tmp}/tools:$PATH"
export CI=true E2E_PORT=4000 E2E_BROWSER=chromium
export GIT_AUTHOR_NAME=bench GIT_AUTHOR_EMAIL=bench@example.invalid GIT_COMMITTER_NAME=bench GIT_COMMITTER_EMAIL=bench@example.invalid
mkdir -p "$OUT" "$STATE"

fetch_base() {
  # shellcheck source=/dev/null
  . "$ROOT/corpora/realworld/corpora.env"
  "$ROOT/bin/rw-fetch" lexical "$R" > /dev/null
  git -C "$R" config advice.detachedHead false
  git -C "$R" checkout -q -f --detach "$LEXICAL_P"
  BASE="$LEXICAL_P"
  (cd "$R" && corepack enable && pnpm install --frozen-lockfile > /dev/null && pnpm exec playwright install --with-deps chromium > /dev/null && pnpm run prepare-ci > /dev/null)
}

write_config() {
  local sel="playwright-coverage"
  if [ -n "$BUILD" ]; then sel="{by: playwright-coverage, build: $BUILD}"; fi
  printf 'version: 1\ngates:\n  check:\n    trust: {agreements: 1}\n    steps:\n      - id: e2e\n        run: npx playwright test --project chromium\n        select: %s\n        split: {by: playwright, shards: 4, args: ["--project", "chromium"]}\n' "$sel" > "$R/shinsoku.yml"
}

specs_of_json() {
  jq -r '[.. | objects | select(has("specs")) | .specs[] | .file] | unique | .[]' "$1" 2> /dev/null | sed 's#.*__tests__/##' | sort -u
}

failing_of_json() {
  jq -r '[.. | objects | select(has("specs")) | .specs[] | select(.ok == false) | .file] | unique | .[]' "$1" 2> /dev/null | sed 's#.*__tests__/##' | sort -u
}

ran_of_json() {
  jq -r '(.stats.expected // 0) + (.stats.unexpected // 0) + (.stats.flaky // 0)' "$1" 2> /dev/null || echo 0
}

plain_suite() {
  (cd "$R" && npx playwright test --project=chromium --retries=1 --reporter=json > "$1" 2> "$1.err") || true
}

json_list() {
  printf '%s\n' "$@" | jq -R . | jq -sc 'map(select(. != ""))'
}

learn() {
  fetch_base
  write_config
  (cd "$R" && npx playwright test --project=chromium --list --reporter=json > "$OUT/all.json" 2> /dev/null) || true
  specs_of_json "$OUT/all.json" > "$OUT/all-specs.txt"
  plain_suite "$OUT/base-1.json"
  plain_suite "$OUT/base-2.json"
  {
    failing_of_json "$OUT/base-1.json"
    failing_of_json "$OUT/base-2.json"
  } | sort -u > "$OUT/base-fail.txt"
  (
    cd "$R"
    shinsoku playwright plan e2e --shards 1 > /dev/null 2>&1 && shinsoku playwright test --shard 0 --cache --out .shinsoku/fill > "$OUT/learn-test.log" 2>&1 || true
    shinsoku shadow --base "$(git rev-parse HEAD)" 2>&1 | tail -n 60 > "$OUT/learn-shadow.log" || true
  )
  mkdir -p "$STATE/store"
  tar -C "$R" -czf "$OUT/state.tgz" .shinsoku/playwright-coverage .shinsoku/shadow .shinsoku/fill
  if [ -d "$STORE" ]; then tar -C "$STORE" -czf "$OUT/store.tgz" .; fi
  ls -la "$OUT" "$R/.shinsoku/playwright-coverage" || true
}

vtc_runs() {
  cd "$R"
  rm -rf .shinsoku/playwright-failed .shinsoku/run-plain .shinsoku/run-ordered
  rm -f .shinsoku/playwright-plan.json
  shinsoku playwright plan e2e --shards 1 --since "$BASE" > "$OUT/run-plan.txt" 2>&1 || true
  if [ ! -f .shinsoku/playwright-plan.json ]; then echo '{}' > "$OUT/runs.json"; return 0; fi
  cp .shinsoku/playwright-plan.json "$OUT/run-plan.json"
  local ordered
  ordered="$(jq '.plan.first // [] | length' .shinsoku/playwright-plan.json)"
  jq 'del(.plan.first)' "$OUT/run-plan.json" > .shinsoku/playwright-plan.json
  vtc_run plain
  if [ "$ordered" -gt 0 ]; then
    cp "$OUT/run-plan.json" .shinsoku/playwright-plan.json
    rm -rf .shinsoku/playwright-failed
    vtc_run ordered
  fi
  jq -n --argjson ordered "$ordered" '{ordered_tests: $ordered}' > "$OUT/runs-meta.json"
}

vtc_run() {
  local label="$1" t0 t1
  t0="$(date +%s.%N)"
  shinsoku playwright test --shard 0 --out ".shinsoku/run-$label" > "$OUT/run-$label.txt" 2>&1 || true
  t1="$(date +%s.%N)"
  awk -v a="$t0" -v b="$t1" 'BEGIN {printf "%.1f\n", b - a}' > "$OUT/run-$label.wall"
}

mutate() {
  local name="$1" kind rebuild desc patch="$MUTS/$1.patch"
  IFS=$'\t' read -r _ kind rebuild desc < <(awk -F'\t' -v n="$name" '$1 == n' "$MUTS/mutations.tsv")
  fetch_base
  write_config
  tar -C "$R" -xzf "$LEARN/state.tgz"
  if [ -f "$LEARN/store.tgz" ]; then
    rm -rf "$STORE"
    mkdir -p "$STORE"
    tar -C "$STORE" -xzf "$LEARN/store.tgz"
  fi
  cd "$R"
  git apply --binary "$patch"
  git add -A
  local build_failed=false
  if [ "$rebuild" = rebuild ]; then
    pnpm run prepare-ci > "$OUT/rebuild.log" 2>&1 || build_failed=true
  fi
  npx playwright test --project=chromium --only-changed="$BASE" --list --reporter=json > "$OUT/oc.json" 2> "$OUT/oc.err" || true
  specs_of_json "$OUT/oc.json" > "$OUT/oc.txt"
  shinsoku playwright times merge .shinsoku/fill > "$OUT/times.txt" 2>&1 || true
  rm -f .shinsoku/playwright-plan.json
  shinsoku playwright plan e2e --shards 1 --since "$BASE" > "$OUT/vtc-plan.txt" 2>&1 || true
  if [ -f .shinsoku/playwright-plan.json ]; then
    jq -r '[.plan.tests[].file] | unique | .[]' .shinsoku/playwright-plan.json | sed 's#.*__tests__/##' | sort -u > "$OUT/vtc.txt"
  else
    cp "$LEARN/all-specs.txt" "$OUT/vtc.txt"
    echo "no plan file: counted as every spec" >> "$OUT/vtc-plan.txt"
  fi
  if [ "$rebuild" = stale ]; then
    pnpm run prepare-ci > "$OUT/rebuild.log" 2>&1 || build_failed=true
  fi
  local ran=0
  if [ "$build_failed" = false ]; then
    plain_suite "$OUT/truth.json"
    ran="$(ran_of_json "$OUT/truth.json")"
  fi
  vtc_runs
  local truth_all=false
  if [ "$build_failed" = true ] || [ "${ran:-0}" -lt 1 ]; then
    truth_all=true
    cp "$LEARN/all-specs.txt" "$OUT/truth.txt"
  else
    failing_of_json "$OUT/truth.json" > "$OUT/truth.txt"
  fi
  comm -23 "$OUT/truth.txt" "$LEARN/base-fail.txt" > "$OUT/truth-eff.txt"
  comm -23 "$OUT/truth-eff.txt" "$OUT/oc.txt" > "$OUT/fn-oc.txt"
  comm -23 "$OUT/truth-eff.txt" "$OUT/vtc.txt" > "$OUT/fn-vtc.txt"
  grep -E '^ +rank [0-9]+ ' "$OUT/vtc-plan.txt" | awk '{print $4}' | sed 's#.*__tests__/##' > "$OUT/rank.txt" || true
  if [ "$truth_all" = false ]; then
    python3 "$ROOT/bench/first-failure.py" "$OUT/truth.json" "$LEARN/all-specs.txt" "$OUT/rank.txt" "$OUT/oc.txt" > "$OUT/ttff.json" || echo '{}' > "$OUT/ttff.json"
  else
    echo '{}' > "$OUT/ttff.json"
  fi
  for label in plain ordered; do
    if [ -f "$OUT/run-$label.txt" ]; then
      python3 "$ROOT/bench/ttff-real.py" "$OUT/truth-eff.txt" "$OUT/run-$label.txt" "$OUT/run-$label.wall" "$R/.shinsoku/run-$label/record.json" > "$OUT/run-$label.json" || echo '{}' > "$OUT/run-$label.json"
    else
      echo 'null' > "$OUT/run-$label.json"
    fi
  done
  local note
  note="$(grep -E '^(scope|changed) ' "$OUT/vtc-plan.txt" | tr '\n' ' ' | cut -c1-600)"
  jq -n --arg name "$name" --arg kind "$kind" --arg desc "$desc" --arg note "$note" \
    --argjson build_failed "$build_failed" --argjson truth_all "$truth_all" \
    --argjson total "$(wc -l < "$LEARN/all-specs.txt")" \
    --argjson truth "$(json_list $(cat "$OUT/truth-eff.txt"))" \
    --argjson oc "$(json_list $(cat "$OUT/oc.txt"))" \
    --argjson vtc "$(json_list $(cat "$OUT/vtc.txt"))" \
    --argjson fn_oc "$(json_list $(cat "$OUT/fn-oc.txt"))" \
    --argjson fn_vtc "$(json_list $(cat "$OUT/fn-vtc.txt"))" \
    --slurpfile ttff "$OUT/ttff.json" --slurpfile plain "$OUT/run-plain.json" --slurpfile ordered "$OUT/run-ordered.json" \
    '{name: $name, kind: $kind, desc: $desc, build_failed: $build_failed, suite_did_not_run: $truth_all, total: $total, truth: $truth, only_changed: $oc, vtc: $vtc, fn_only_changed: $fn_oc, fn_vtc: $fn_vtc, vtc_note: $note, ttff: ($ttff[0] // {}), run: {plain: $plain[0], ordered: $ordered[0]}}' > "$OUT/result.json"
  cat "$OUT/result.json"
}

aggregate() {
  local dir="$1"
  mkdir -p "$ROOT/results"
  jq -s 'sort_by(.name)' "$dir"/*/result.json > "$ROOT/results/lexical-mutations.json"
  {
    echo '| mutation | kind | truth (failing specs) | only-changed selected | only-changed FN | vtc selected | vtc FN |'
    echo '| --- | --- | --- | --- | --- | --- | --- |'
    jq -r '.[] | "| \(.name) | \(.kind) | \(.truth | length)\(if .suite_did_not_run then " (suite did not run)" else "" end) | \(.only_changed | length) | \(.fn_only_changed | length) | \(.vtc | length) | \(.fn_vtc | length) |"' "$ROOT/results/lexical-mutations.json"
    echo
    echo "total false negatives: only-changed $(jq '[.[].fn_only_changed | length] | add' "$ROOT/results/lexical-mutations.json"), vtc $(jq '[.[].fn_vtc | length] | add' "$ROOT/results/lexical-mutations.json"); mutations with a miss: only-changed $(jq '[.[] | select(.fn_only_changed | length > 0)] | length' "$ROOT/results/lexical-mutations.json"), vtc $(jq '[.[] | select(.fn_vtc | length > 0)] | length' "$ROOT/results/lexical-mutations.json")"
    echo
    echo '### Time to the first failing spec (replayed from the measured spec times on the suite workers)'
    echo '| mutation | failing specs | listing order (s) | vtc ranking (s) | rank of first failure | only-changed wall (s) |'
    echo '| --- | --- | --- | --- | --- | --- |'
    jq -r '.[] | select((.ttff.default // null) != null) | "| \(.name) | \(.truth | length) | \(.ttff.default) | \(.ttff.ranked) | \(.ttff.first_rank) of \(.ttff.specs) | \(.ttff.only_changed_wall) |"' "$ROOT/results/lexical-mutations.json"
    echo
    echo '### Real runs of the plan (one shard, selected specs only): wall and seconds to the first failing spec'
    echo '| mutation | specs run | one pass wall | one pass first failure | two passes wall | two passes first failure | priority tests | priority pass (s) |'
    echo '| --- | --- | --- | --- | --- | --- | --- | --- |'
    jq -r '.[] | select(.run.plain != null) | "| \(.name) | \(.vtc | length) | \(.run.plain.wall) | \(.run.plain.first // "-") | \(.run.ordered.wall // "same") | \(.run.ordered.first // (if .run.ordered then "-" else "same" end)) | \(.run.ordered.priority_tests // "-") | \(if .run.ordered.priority_ms then .run.ordered.priority_ms / 1000 else "-" end) |"' "$ROOT/results/lexical-mutations.json"
    echo
    echo '### What each tool missed'
    jq -r '.[] | select((.fn_only_changed | length) + (.fn_vtc | length) > 0) | "- \(.name): only-changed missed \(.fn_only_changed | join(", ")); vtc missed \(.fn_vtc | join(", "))"' "$ROOT/results/lexical-mutations.json"
  } | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
}

LEARN="${LEARN:-$W/learn}"
case "${1:-}" in
  learn) learn ;;
  mutate) mutate "$2" ;;
  aggregate) aggregate "$2" ;;
  *)
    echo "usage: $0 learn | mutate <name> | aggregate <dir>" >&2
    exit 2
    ;;
esac
