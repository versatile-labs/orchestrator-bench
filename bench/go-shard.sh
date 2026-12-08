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
mkdir -p .shinsoku
cp "$P/plan.json" .shinsoku/plan.json
pkgs="$(awk -v i="$I" '(NR - 1) % 4 == i' "$P/naive.txt" | tr '\n' ' ')"
for ((r = 1; r <= REPS; r++)); do
  for tool in $(rotate "$r" go vtc); do
    export GOCACHE="$WORK/gocache-$r-$tool"
    rm -rf "$GOCACHE"
    case "$tool" in
      go)
        measure --set scenario=ci-k4 --set "tool=go test" --set "rep=$r" --set phase=run --set "shard=$I" -- \
          sh -c "if [ -n '$pkgs' ]; then go test -count=1 -timeout=0 -json $pkgs; fi > '$OUT/naive-$CORPUS-$r-$I.json'" || true
        ;;
      vtc)
        rm -rf .shinsoku/build
        if [ -d "$P/build" ]; then cp -r "$P/build" .shinsoku/build; fi
        measure --set scenario=ci-k4 --set tool=vtc --set "rep=$r" --set phase=run --set "shard=$I" -- \
          env ${VTC_SHARD_ENV:-} shinsoku test --shard "$I" --out ".shinsoku/shards/r$r/$I" || true
        mkdir -p "$OUT/vtc-$CORPUS-r$r"
        cp -r ".shinsoku/shards/r$r/$I" "$OUT/vtc-$CORPUS-r$r/$I"
        ;;
    esac
  done
done
