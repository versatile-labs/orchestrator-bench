#!/usr/bin/env bash
# Usage: bench/pw-affected-local.sh
# One machine, one change since the base: plain `npx playwright test` (the whole suite), NSXBet's
# playwright-orchestrator run by `nx affected -t test` with the Nx cache on, and vtc `playwright plan --since <base>`
# then `playwright test --cache` with its result store. changed-cold starts from a fresh runner; changed-warm restores
# each tool's caches from its run of the base. The change is an edit of a source file three spec files import (no
# suffix), of a fixture two import (-fixture) or a failing spec file (-injected-failure). Every failure of plain
# Playwright must also fail under the other tools, and the affected tools must reach exactly the spec files (vtc)
# and projects (Nx) the change touches.
# shellcheck source=bench/pw-affected-setup.sh
. "$(dirname "$0")/pw-affected-setup.sh"
RAW="$OUT/raw-playwright-affected-local-$CORPUS.jsonl"
fail=0
first=1
for id in src fixture fail; do
  use_change "$id"
  SFX="$(suffix "$id")"
  if [ "$first" = 1 ]; then
    pw_affected_env
    fill_base test
    first=0
  fi
  if natives; then
    nx_reach "$id" || fail=1
  fi
  for kind in changed-cold changed-warm; do
    scenario="$kind$SFX"
    for ((r = 1; r <= REPS; r++)); do
      for tool in $(rotate_measured "$r" native nx nsx vtc); do
        reset "${kind#changed-}"
        case "$tool" in
          native)
            measure --set "scenario=$scenario" --set "tool=playwright (1 job)" --set "rep=$r" --set phase=run --set "change=$id" -- \
              env PLAYWRIGHT_JSON_OUTPUT_FILE="$OUT/paff-pw-$CORPUS-$scenario-$r.json" npx playwright test --reporter=json > /dev/null || true
            ;;
          nx)
            measure --set "scenario=$scenario" --set "tool=nx (plain affected)" --set "rep=$r" --set phase=run --set "change=$id" -- \
              sh -c "npx nx affected -t plain --base='$BASE_REV' --head=HEAD --outputStyle=static > '$OUT/paff-nx-log-$CORPUS-$scenario-$r.txt' 2>&1" || true
            plain_reports "$OUT/paff-nxp-$CORPUS-$scenario-$r"
            ;;
          nsx)
            measure --set "scenario=$scenario" --set "tool=nsx (nx affected)" --set "rep=$r" --set phase=run --set "change=$id" -- \
              sh -c "npx nx affected -t test --base='$BASE_REV' --head=HEAD --outputStyle=static > '$OUT/paff-nsx-log-$CORPUS-$scenario-$r.txt' 2>&1" || true
            nsx_reports "$OUT/paff-nsx-$CORPUS-$scenario-$r"
            ;;
          vtc)
            measure --set "scenario=$scenario" --set tool=vtc --set "rep=$r" --set phase=run --set "change=$id" -- \
              sh -c "{ shinsoku playwright plan e2e --shards 1 --since '$BASE_REV' && shinsoku playwright test --shard 0 --cache --out .shinsoku/r; } > '$OUT/paff-vtc-log-$CORPUS-$scenario-$r.txt' 2>&1" || true
            cp .shinsoku/r/report.json "$OUT/paff-vtc-$CORPUS-$scenario-$r.json" 2> /dev/null || true
            ;;
        esac
      done
      ref="$(ref_or "playwright-affected/$CORPUS-$scenario" "$OUT/paff-pw-$CORPUS-$scenario-1.json")"
      parity playwright --failing-only --ref "$ref" --got "$OUT/paff-vtc-$CORPUS-$scenario-$r.json" \
        --set "scenario=$scenario" --set tool=vtc --set "rep=$r" || fail=1
      reach "$id" vtc "$OUT/paff-vtc-$CORPUS-$scenario-$r.json" || fail=1
      if natives; then
        parity playwright --failing-only --ref "$ref" --got "$OUT/paff-nxp-$CORPUS-$scenario-$r-*.json" \
          --set "scenario=$scenario" --set "tool=nx (plain affected)" --set "rep=$r" || fail=1
        parity playwright --failing-only --ref "$ref" --got "$OUT/paff-nsx-$CORPUS-$scenario-$r-*.json" \
          --set "scenario=$scenario" --set "tool=nsx (nx affected)" --set "rep=$r" || fail=1
      fi
    done
    {
      echo "#### $scenario: last run of each affected tool"
      echo
      echo '```'
      tail -n 15 "$OUT/paff-vtc-log-$CORPUS-$scenario-$REPS.txt" 2> /dev/null || true
      grep -iE 'cache|Successfully ran|Ran target|failed' "$OUT/paff-nsx-log-$CORPUS-$scenario-$REPS.txt" 2> /dev/null | tail -n 15 || true
      echo '```'
    } >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
  done
  cd "$WORK"
done
exit "$fail"
