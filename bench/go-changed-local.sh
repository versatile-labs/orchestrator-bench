#!/usr/bin/env bash
# Usage: bench/go-changed-local.sh <corpus>
# One machine, one commit changed: go test ./... against vtc run --affected --base <parent> --force-selection.
# changed-cold: fresh GOCACHE (a fresh CI runner). changed-warm: GOCACHE restored from the tool's own run
# of the parent (like actions/cache). Each listed change is one repetition; the injected failure is its own case.
# With BENCH_TOOLS=vtc only vtc runs and parity reads the stored reference of each change. With a vxtest built (vxtest_ref),
# vtc's parent run and its changed-warm runs find it on PATH; changed-warm starts from a copy of the parent's user cache.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=go CORPUS="$1"
RAW="$OUT/raw-go-changed-local-$CORPUS.jsonl"
mapfile -t ids < <(awk -v c="$CORPUS" '$1 == c { print $2 }' "$ROOT/corpora/go/changes.txt")
ids+=(fail)
record_env "go=$(go env GOVERSION)"
calibrate
fail=0
r=0
for id in "${ids[@]}"; do
  if [ "$id" = fail ]; then rep=fail; else r=$((r + 1)); rep="$r"; fi
  C="$WORK/changed-$id"
  base="$("$ROOT/bench/go-change-prep.sh" "$CORPUS" "$id" "$C")"
  COMMIT="$(git -C "$C" rev-parse HEAD)"
  cd "$C"
  git -c advice.detachedHead=false checkout -q "$base"
  for tool in $(measured go vtc); do
    rm -rf "$WORK/gocache-parent-$tool" "$WORK/gocache-run" "$WORK/xdg-parent-$tool" .shinsoku
    if [ "$tool" = go ]; then
      GOCACHE="$WORK/gocache-run" go test -json ./... > /dev/null 2>&1 || true
    else
      (
        vxtest_on "$WORK/xdg-parent-$tool"
        GOCACHE="$WORK/gocache-run" shinsoku run changed --ui stream > /dev/null 2>&1
      ) || true
    fi
    [ ! -d "$WORK/gocache-run" ] || mv "$WORK/gocache-run" "$WORK/gocache-parent-$tool"
  done
  rm -rf .shinsoku
  git -c advice.detachedHead=false checkout -q "$COMMIT"
  for kind in changed-cold changed-warm; do
    scenario="$kind"
    if [ "$id" = fail ]; then scenario="$kind-injected-failure"; fi
    for tool in $(rotate_measured "$r" go vtc); do
      export GOCACHE="$WORK/gocache-run"
      rm -rf "$GOCACHE" "$WORK/xdg-run" .shinsoku
      if [ "$kind" = changed-warm ]; then
        cp -a "$WORK/gocache-parent-$tool" "$GOCACHE"
        [ ! -d "$WORK/xdg-parent-$tool" ] || cp -a "$WORK/xdg-parent-$tool" "$WORK/xdg-run"
      fi
      case "$tool" in
        go)
          measure --set "scenario=$scenario" --set "tool=go test" --set "rep=$rep" --set phase=run --set "change=$id" -- \
            sh -c "go test -json ./... > '$OUT/chg-go-$CORPUS-$scenario-$rep.json'" || true
          ;;
        vtc)
          (
            vxtest_on "$WORK/xdg-run"
            measure --set "scenario=$scenario" --set tool=vtc --set "rep=$rep" --set phase=run --set "change=$id" -- \
              shinsoku run changed --affected --base "$base" --force-selection --ui stream
          ) || true
          runs=(.shinsoku/runs/*/)
          cp -r "${runs[-1]}" "$OUT/chg-vtc-$CORPUS-$scenario-$rep"
          if [ -x "$TOOLS/vxtest/vxtest" ] && ! grep -aq "engine=vxtest" "$OUT/chg-vtc-$CORPUS-$scenario-$rep/report.json"; then echo "::warning::vtc ran no vxtest in $CORPUS $scenario $rep"; fi
          ;;
      esac
    done
    if [ "$kind" = changed-warm ] && [ "$id" != fail ]; then
      for tool in go vtc; do
        [ -d "$WORK/gocache-parent-$tool" ] || continue
        export GOCACHE="$WORK/gocache-run"
        rm -rf "$GOCACHE" "$WORK/xdg-run" .shinsoku
        cp -a "$WORK/gocache-parent-$tool" "$GOCACHE"
        if [ "$tool" = go ]; then
          profiled "go-$CORPUS-changed-warm-$rep" sh -c 'go test -json ./... > /dev/null'
        else
          [ ! -d "$WORK/xdg-parent-$tool" ] || cp -a "$WORK/xdg-parent-$tool" "$WORK/xdg-run"
          (
            vxtest_on "$WORK/xdg-run"
            profiled "vtc-$CORPUS-changed-warm-$rep" shinsoku run changed --affected --base "$base" --force-selection --ui stream
          )
        fi
      done
    fi
    parity go --failing-only --ref "$(ref_or "go-changed/$CORPUS-$scenario-$rep" "$OUT/chg-go-$CORPUS-$scenario-$rep.json")" --got "$OUT/chg-vtc-$CORPUS-$scenario-$rep/steps/*.json" \
      --set "scenario=$scenario" --set tool=vtc --set "rep=$rep" || fail=1
  done
  cd "$WORK"
done
exit "$fail"
