#!/usr/bin/env bash
# Usage: bench/rw-aggregate.sh <JSON list of corpora>
# Proves, for ci-k4-pr, that every failure of the plain shards also fails under vtc (the union of the four shards of each
# side), then writes results/realworld.json and the job summary from every raw file of the devloop and ci-k4 jobs. A
# parity DIFF is recorded and warned about; RW_STRICT=on makes it fail the job, since a real suite has flaky tests.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=realworld
fail=0
mapfile -t corpora < <(jq -r '.[]' <<< "$1")
for CORPUS in "${corpora[@]}"; do
  RAW="$OUT/raw-realworld-parity-$CORPUS.jsonl"
  suite="$(awk -v c="$CORPUS" '$1 == c { print $2 }' "$ROOT/corpora/realworld/corpora.txt")"
  for ((r = 1; r <= REPS; r++)); do
    case "$suite" in
      go)
        ref=("$OUT"/rwk-"$CORPUS"-"$r"-*-go.json)
        got=("$OUT"/rwk-"$CORPUS"-"$r"-*-vtc.json)
        kind=go
        ;;
      jest)
        ref=("$OUT"/rwk-"$CORPUS"-"$r"-*-jest-changed.json)
        got=("$OUT"/rwk-"$CORPUS"-"$r"-*-vtc.vtc/*/report-*.json)
        kind=jest
        ;;
      playwright)
        ref=("$OUT"/rwk-"$CORPUS"-"$r"-*-pw-changed.json)
        got=("$OUT"/rwk-"$CORPUS"-"$r"-*-vtc.vtc.json)
        kind=playwright
        ;;
    esac
    if [ ! -e "${ref[0]}" ]; then
      continue
    fi
    if [ ! -e "${got[0]}" ]; then
      got=(/dev/null)
    fi
    status=0
    out="$(parity "$kind" --failing-only --ref "${ref[@]}" --got "${got[@]}" \
      --set scenario=ci-k4-pr --set tool=vtc --set "rep=$r" 2>&1)" || status=$?
    printf '%s\n' "$out"
    nums="$(sed -n -E 's/.* ([0-9]+) reference runs, ([0-9]+) orchestrated.*/\1 \2/p' <<< "$out" | head -n 1)"
    if [ -n "$nums" ]; then
      read -r refn gotn <<< "$nums"
      jq -cn --arg scenario ci-k4-pr --arg tool vtc --arg rep "$r" --arg corpus "$CORPUS" --argjson plain "$refn" --argjson got "$gotn" \
        '{kind: "tests", scenario: $scenario, tool: $tool, rep: $rep, corpus: $corpus, plain_runs: $plain, tool_runs: $got}' >> "$RAW"
    fi
    if [ "$status" -ne 0 ]; then
      echo "::warning::parity DIFF in $CORPUS ci-k4-pr rep $r"
      if [ "${RW_STRICT:-off}" = on ]; then fail=1; fi
    fi
  done
done
"$ROOT/bin/summarize" --suite realworld --out "$ROOT/results/realworld.json" --markdown "${GITHUB_STEP_SUMMARY:-/dev/stdout}" \
  --tools "go test,jest --changedSince,turbo --affected,playwright --only-changed,jest (full),playwright (full),vtc" "$OUT"/raw-realworld-*.jsonl || fail=1
{
  echo "### Test runs per step (median over repetitions)"
  echo
  echo "What the plain runner's reference held, and what the tool ran, in each step: a step where both are 0 selected nothing."
  echo
  echo "| Corpus | Scenario | Tool | Plain runs | Tool runs |"
  echo "|---|---|---|---:|---:|"
  cat "$OUT"/raw-realworld-*.jsonl | jq -s -r '[.[] | select(.kind == "tests")] | group_by([.corpus, .scenario, .tool]) | .[]
    | (map(.plain_runs) | sort) as $p | (map(.tool_runs) | sort) as $t
    | "| \(.[0].corpus) | \(.[0].scenario) | \(.[0].tool) | \($p[($p | length) / 2 | floor]) | \($t[($t | length) / 2 | floor]) |"'
} >> "${GITHUB_STEP_SUMMARY:-/dev/stdout}"
exit "$fail"
