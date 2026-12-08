#!/usr/bin/env bash
# Usage: bench/go-plan.sh <corpus>
# The plan job of the CI k=4 scenario: one unmeasured vtc run records times, then each repetition
# measures the naive split (go list) and vtc plan, with $VTC_PLAN_FLAGS (for example --build, which
# builds the test binaries once inside the measured plan). Writes the plans to $OUT/plan-<corpus>/.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=go CORPUS="$1"
C="$WORK/corpus"
COMMIT="$("$ROOT/bin/corpus" go "$CORPUS" "$C" "$TOOLS")"
RAW="$OUT/raw-go-plan-$CORPUS.jsonl"
P="$OUT/plan-$CORPUS"
mkdir -p "$P"
cd "$C"
go mod download
GOCACHE="$WORK/gocache-cal" shinsoku run ci --ui stream || true
for ((r = 1; r <= REPS; r++)); do
  for tool in $(rotate "$r" go vtc); do
    export GOCACHE="$WORK/gocache-plan-$r-$tool"
    rm -rf "$GOCACHE"
    case "$tool" in
      go) measure --set scenario=ci-k4 --set "tool=go test" --set "rep=$r" --set phase=plan -- \
        sh -c "go list ./... > '$P/naive.txt'" ;;
      vtc) measure --set scenario=ci-k4 --set tool=vtc --set "rep=$r" --set phase=plan -- \
        env ${VTC_PLAN_ENV:-} shinsoku plan ci --shards 4 --out .shinsoku/plan.json ${VTC_PLAN_FLAGS:-} ;;
    esac
  done
done
cp .shinsoku/plan.json "$P/plan.json"
if [ -d .shinsoku/build ]; then
  cp -r .shinsoku/build "$P/build"
  du -sb .shinsoku/build | awk '{print "build dir bytes: " $1}' | tee "$OUT/build-size-$CORPUS.txt"
fi
