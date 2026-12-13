#!/usr/bin/env bash
# Usage: bench/jest-affected-local.sh
# One machine, one change since the base: plain `npx jest` (the whole suite), NSXBet's jest-orchestrator run by
# `nx affected -t test` with the Nx cache on, and vtc `jest run --affected --base <base>` with its result store.
# changed-cold starts from a fresh runner; changed-warm restores each tool's caches from its run of the base. The
# change is an edit of a source file three test files import (no suffix), of a fixture two import (-fixture) or a
# failing test file (-injected-failure). Every failure of `npx jest` must also fail under the other tools, and the
# affected tools must reach exactly the files (vtc) and projects (Nx) the change touches.
# shellcheck source=bench/jest-affected-setup.sh
. "$(dirname "$0")/jest-affected-setup.sh"
RAW="$OUT/raw-jest-affected-local-$CORPUS.jsonl"
fail=0
first=1
for id in src fixture fail; do
  use_change "$id"
  SFX="$(suffix "$id")"
  if [ "$first" = 1 ]; then
    jest_affected_env
    fill_base test
    first=0
  fi
  if natives; then
    nx_reach "$id" || fail=1
  fi
  for kind in changed-cold changed-warm; do
    scenario="$kind$SFX"
    for ((r = 1; r <= REPS; r++)); do
      for tool in $(rotate_measured "$r" jest nx nsx vtc); do
        reset "${kind#changed-}"
        case "$tool" in
          jest)
            measure --set "scenario=$scenario" --set tool=jest --set "rep=$r" --set phase=run --set "change=$id" -- \
              npx jest --json --outputFile="$OUT/jaff-jest-$CORPUS-$scenario-$r.json" || true
            ;;
          nx)
            measure --set "scenario=$scenario" --set "tool=nx (plain affected)" --set "rep=$r" --set phase=run --set "change=$id" -- \
              sh -c "npx nx affected -t plain --base='$BASE_REV' --head=HEAD --outputStyle=static > '$OUT/jaff-nx-log-$CORPUS-$scenario-$r.txt' 2>&1" || true
            plain_reports "$OUT/jaff-nxp-$CORPUS-$scenario-$r"
            ;;
          nsx)
            measure --set "scenario=$scenario" --set "tool=nsx (nx affected)" --set "rep=$r" --set phase=run --set "change=$id" -- \
              sh -c "npx nx affected -t test --base='$BASE_REV' --head=HEAD --outputStyle=static > '$OUT/jaff-nsx-log-$CORPUS-$scenario-$r.txt' 2>&1" || true
            nsx_reports "$OUT/jaff-nsx-$CORPUS-$scenario-$r"
            ;;
          vtc)
            vtc_args .shinsoku/r 1/1
            measure --set "scenario=$scenario" --set tool=vtc --set "rep=$r" --set phase=run --set "change=$id" -- \
              "${VTC[@]}" > "$OUT/jaff-vtc-log-$CORPUS-$scenario-$r.txt" 2>&1 || true
            mkdir -p "$OUT/jaff-vtc-$CORPUS-$scenario-$r"
            cp .shinsoku/r/1/report-*.json "$OUT/jaff-vtc-$CORPUS-$scenario-$r/" 2> /dev/null || true
            ;;
        esac
      done
      ref="$(ref_or "jest-affected/$CORPUS-$scenario" "$OUT/jaff-jest-$CORPUS-$scenario-1.json")"
      parity jest --failing-only --root "$C" --ref "$ref" --got "$OUT/jaff-vtc-$CORPUS-$scenario-$r/report-*.json" \
        --set "scenario=$scenario" --set tool=vtc --set "rep=$r" || fail=1
      if [ "$AFFECTED" = yes ]; then
        reach "$id" vtc "$OUT/jaff-vtc-$CORPUS-$scenario-$r"/report-*.json || fail=1
      fi
      if natives; then
        parity jest --failing-only --root "$C" --ref "$ref" --got "$OUT/jaff-nxp-$CORPUS-$scenario-$r-*.json" \
          --set "scenario=$scenario" --set "tool=nx (plain affected)" --set "rep=$r" || fail=1
        parity jest --failing-only --root "$C" --ref "$ref" --got "$OUT/jaff-nsx-$CORPUS-$scenario-$r-*.json" \
          --set "scenario=$scenario" --set "tool=nsx (nx affected)" --set "rep=$r" || fail=1
      fi
    done
    {
      echo "#### $scenario: last run of each affected tool"
      echo
      echo '```'
      tail -n 15 "$OUT/jaff-vtc-log-$CORPUS-$scenario-$REPS.txt" 2> /dev/null || true
      grep -iE 'cache|Successfully ran|Ran target|failed' "$OUT/jaff-nsx-log-$CORPUS-$scenario-$REPS.txt" 2> /dev/null | tail -n 15 || true
      echo '```'
    } >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
  done
  cd "$WORK"
done
exit "$fail"
