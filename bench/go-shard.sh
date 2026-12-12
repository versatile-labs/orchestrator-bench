#!/usr/bin/env bash
# Usage: bench/go-shard.sh <corpus> <shard 0..3>
# One CI shard: the naive split (every fourth package of go list) against vtc test --shard, fresh GOCACHE each run.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=go CORPUS="$1" I="$2"
C="$WORK/corpus"
COMMIT="$("$ROOT/bin/corpus" go "$CORPUS" "$C" "$TOOLS")"
RAW="$OUT/raw-go-shard-$CORPUS-$I.jsonl"
P="$WORK/plan-$CORPUS"
cd "$C"
go mod download
record_env "go=$(go env GOVERSION)"
calibrate
mkdir -p .shinsoku
cp "$P/plan.json" .shinsoku/plan.json
if [ "${FIXED_PLAN:-off}" = on ]; then
  shinsoku plan ci --shards 4 --out "$WORK/own-plan.json" > /dev/null 2>&1 || true
  jq --arg tool "$(jq -r .identity.tool "$WORK/own-plan.json")" '.identity.tool = $tool' "$ROOT/corpora/go/fixed-plans/$CORPUS.json" > .shinsoku/plan.json
fi
pkgs=""
if natives; then
  pkgs="$(awk -v i="$I" '(NR - 1) % 4 == i' "$P/naive.txt" | tr '\n' ' ')"
fi
for ((r = 1; r <= REPS; r++)); do
  for tool in $(rotate_measured "$r" go vtc); do
    export GOCACHE="$WORK/gocache-$r-$tool"
    rm -rf "$GOCACHE"
    case "$tool" in
      go)
        measure --set scenario=ci-k4 --set "tool=go test" --set "rep=$r" --set phase=run --set "shard=$I" -- \
          sh -c "if [ -n '$pkgs' ]; then go test -count=1 -timeout=0 -json $pkgs; fi > '$OUT/naive-$CORPUS-$r-$I.json'" || true
        ;;
      vtc)
        measure --set scenario=ci-k4 --set tool=vtc --set "rep=$r" --set phase=run --set "shard=$I" -- \
          shinsoku test --shard "$I" --out ".shinsoku/shards/r$r/$I" || true
        mkdir -p "$OUT/vtc-$CORPUS-r$r"
        cp -r ".shinsoku/shards/r$r/$I" "$OUT/vtc-$CORPUS-r$r/$I"
        ;;
    esac
  done
done
