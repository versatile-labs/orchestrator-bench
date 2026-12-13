#!/usr/bin/env bash
# Usage: bench/rss-budget.sh <baselines json> [run id]
# The memory budget of vtc against the plain runner: in every cold and ci-k4 row that this run measured, vtc's peak RSS
# stays at or below go test's from the same job in a ci-k4 row (1.0 times) and at or below 1.3 times in a cold row. It fails the old 912 MB against 421 MB (the one-machine -p raise
# that grew with the slots) and any return of it. It also fails when it has nothing to check: a missing file, no vtc cold or
# ci-k4 row from this run, or a vtc row without a go test row beside it.
set -euo pipefail
file="${1:?baselines json}" run="${2:-${GITHUB_RUN_ID:-}}"
if [ -z "$run" ] || [ ! -s "$file" ]; then
  echo "::error::rss budget: no run id or no measurements ($file), so nothing was checked" >&2
  exit 1
fi
out="$(jq -r --arg run "$run" '
  .rows as $rows
  | [$rows[] | select(.tool == "vtc" and (.scenario | test("^(cold|ci-k4)$")) and ((.run_ids // []) | index($run)))] as $mine
  | if ($mine | length) == 0 then "NOROWS" else
    $mine[] as $v
    | ([$rows[] | select(.tool == "go test" and .corpus == $v.corpus and .scenario == $v.scenario)] | first) as $g
    | if $g == null then "NOPEER \($v.corpus) \($v.scenario)"
      elif $v.rss_mb > (if $v.scenario == "ci-k4" then 1.0 else 1.3 end) * $g.rss_mb then "OVER \($v.corpus) \($v.scenario): vtc \($v.rss_mb) MB against go test \($g.rss_mb) MB"
      else "OK \($v.corpus) \($v.scenario): vtc \($v.rss_mb) MB, go test \($g.rss_mb) MB" end
    end' "$file")"
echo "$out"
if grep -qE '^(NOROWS|NOPEER|OVER)' <<< "$out"; then
  echo "::error::rss budget failed: a ci-k4 row is over go test's peak memory (or a cold row over 1.3 times it), or there was nothing to check" >&2
  exit 1
fi
