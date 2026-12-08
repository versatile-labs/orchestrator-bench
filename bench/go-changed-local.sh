#!/usr/bin/env bash
# Usage: bench/go-changed-local.sh <corpus>
# One machine, one commit changed: go test ./... against vtc run --affected --base <parent> --force-selection.
# changed-cold: fresh GOCACHE (a fresh CI runner). changed-warm: GOCACHE restored from the tool's own run
# of the parent (like actions/cache). Each listed change is one repetition; the injected failure is its own case.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=go CORPUS="$1"
RAW="$OUT/raw-go-changed-local-$CORPUS.jsonl"
mapfile -t ids < <(awk -v c="$CORPUS" '$1 == c { print $2 }' "$ROOT/corpora/go/changes.txt")
ids+=(fail)
fail=0
r=0
for id in "${ids[@]}"; do
  if [ "$id" = fail ]; then rep=fail; else r=$((r + 1)); rep="$r"; fi
  C="$WORK/changed-$id"
  base="$("$ROOT/bench/go-change-prep.sh" "$CORPUS" "$id" "$C")"
  COMMIT="$(git -C "$C" rev-parse HEAD)"
  cd "$C"
  git -c advice.detachedHead=false checkout -q "$base"
  for tool in go vtc; do
    rm -rf "$WORK/gocache-parent-$tool" .shinsoku
    if [ "$tool" = go ]; then
      GOCACHE="$WORK/gocache-parent-$tool" go test -json ./... > /dev/null 2>&1 || true
    else
      GOCACHE="$WORK/gocache-parent-$tool" shinsoku run changed --ui stream > /dev/null 2>&1 || true
    fi
  done
  rm -rf .shinsoku
  git -c advice.detachedHead=false checkout -q "$COMMIT"
  for kind in changed-cold changed-warm; do
    scenario="$kind"
    if [ "$id" = fail ]; then scenario="$kind-injected-failure"; fi
    for tool in $(rotate "$r" go vtc); do
      export GOCACHE="$WORK/gocache-run"
      rm -rf "$GOCACHE" .shinsoku
      if [ "$kind" = changed-warm ]; then
        cp -a "$WORK/gocache-parent-$tool" "$GOCACHE"
      fi
      case "$tool" in
        go)
          measure --set "scenario=$scenario" --set "tool=go test" --set "rep=$rep" --set phase=run --set "change=$id" -- \
            sh -c "go test -json ./... > '$OUT/chg-go-$CORPUS-$scenario-$rep.json'" || true
          ;;
        vtc)
          mapfile -t tr < <(traced "go-changed-local-$CORPUS-$scenario-r$rep")
          measure --set "scenario=$scenario" --set tool=vtc --set "rep=$rep" --set phase=run --set "change=$id" -- \
            "${tr[@]}" shinsoku run changed --affected --base "$base" --force-selection --ui stream || true
          runs=(.shinsoku/runs/*/)
          cp -r "${runs[-1]}" "$OUT/chg-vtc-$CORPUS-$scenario-$rep"
          ;;
      esac
    done
    parity go --failing-only --ref "$OUT/chg-go-$CORPUS-$scenario-$rep.json" --got "$OUT/chg-vtc-$CORPUS-$scenario-$rep/steps/*.json" \
      --set "scenario=$scenario" --set tool=vtc --set "rep=$rep" || fail=1
  done
  cd "$WORK"
done
exit "$fail"
