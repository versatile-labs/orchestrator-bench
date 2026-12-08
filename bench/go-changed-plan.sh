#!/usr/bin/env bash
# Usage: bench/go-changed-plan.sh <corpus>
# The plan job of ci-k4-changed. For each change: one unmeasured vtc run of the base records the
# timings (the previous CI run), then the naive split (go list) and vtc plan of the change are measured.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=go CORPUS="$1"
RAW="$OUT/raw-go-changed-plan-$CORPUS.jsonl"
mapfile -t ids < <(awk -v c="$CORPUS" '$1 == c { print $2 }' "$ROOT/corpora/go/changes.txt")
ids+=(fail)
r=0
for id in "${ids[@]}"; do
  if [ "$id" = fail ]; then rep=fail scenario=ci-k4-changed-injected-failure; else r=$((r + 1)) rep="$r" scenario=ci-k4-changed; fi
  C="$WORK/changed-$id"
  P="$OUT/chg-plan-$CORPUS/$id"
  mkdir -p "$P"
  base="$("$ROOT/bench/go-change-prep.sh" "$CORPUS" "$id" "$C")"
  COMMIT="$(git -C "$C" rev-parse HEAD)"
  cd "$C"
  git -c advice.detachedHead=false checkout -q "$base"
  GOCACHE="$WORK/gocache-calibrate" shinsoku run ci --ui stream > /dev/null 2>&1 || true
  rm -rf "$WORK/gocache-calibrate"
  git -c advice.detachedHead=false checkout -q "$COMMIT"
  for tool in $(rotate "$r" go vtc); do
    export GOCACHE="$WORK/gocache-plan"
    rm -rf "$GOCACHE"
    case "$tool" in
      go) measure --set "scenario=$scenario" --set "tool=go test" --set "rep=$rep" --set phase=plan --set "change=$id" -- \
        sh -c "go list ./... > '$P/naive.txt'" ;;
      vtc)
        mapfile -t tr < <(traced "go-changed-plan-$CORPUS-$scenario-r$rep")
        measure --set "scenario=$scenario" --set tool=vtc --set "rep=$rep" --set phase=plan --set "change=$id" -- \
          "${tr[@]}" shinsoku plan ci --shards 4 --out .shinsoku/plan.json ;;
    esac
  done
  cp .shinsoku/plan.json "$P/plan.json"
  cd "$WORK"
done
