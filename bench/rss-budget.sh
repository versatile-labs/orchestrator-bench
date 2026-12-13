#!/usr/bin/env bash
# Usage: bench/rss-budget.sh <baselines json> <vtc sha>
# The memory budget of vtc against the plain runner: in every cold and ci-k4 row of this build's corpora, vtc's peak RSS
# stays at or below 1.3 times go test's from the same job. It fails the old 912 MB against 421 MB (the one-machine -p raise
# that grew with the slots) and any return of it, since a wide -p is what multiplies the compile and link memory.
set -euo pipefail
file="$1" sha="$2"
fails="$(jq -r --arg sha "$sha" '
  .rows as $rows
  | [$rows[] | select(.tool == "vtc" and (.scenario | test("^(cold|ci-k4)$")) and ((.env.vtc_sha // "") | startswith($sha)))]
  | .[] as $v
  | ([$rows[] | select(.tool == "go test" and .corpus == $v.corpus and .scenario == $v.scenario)] | first) as $g
  | select($g != null and $v.rss_mb > 1.3 * $g.rss_mb)
  | "\($v.corpus) \($v.scenario): vtc \($v.rss_mb) MB against go test \($g.rss_mb) MB"' "$file")"
if [ -n "$fails" ]; then
  echo "::error::vtc peak memory above 1.3 times go test: $fails" >&2
  exit 1
fi
echo "rss budget: vtc within 1.3 times go test's peak memory on every cold and ci-k4 row of this build"
