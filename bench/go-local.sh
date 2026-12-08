#!/usr/bin/env bash
# Usage: bench/go-local.sh <corpus>
# One machine: plain go test against vtc run, warm (test cache primed) and cold (fresh GOCACHE, -count=1).
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=go CORPUS="$1"
C="$WORK/corpus"
COMMIT="$("$ROOT/bin/corpus" go "$CORPUS" "$C" "$TOOLS")"
RAW="$OUT/raw-go-local-$CORPUS.jsonl"
cd "$C"
go mod download
fail=0

run_tool() {
  local scenario="$1" tool="$2" r="$3" flags=""
  if [ "$scenario" = cold ]; then
    flags="-count=1"
    export GOCACHE="$WORK/gocache-cold"
    rm -rf "$GOCACHE"
  else
    export GOCACHE="$WORK/gocache-warm"
  fi
  case "$tool" in
    go)
      measure --set "scenario=$scenario" --set "tool=go test" --set "rep=$r" --set phase=run -- \
        sh -c "go test $flags -json ./... > '$OUT/go-$CORPUS-$scenario-$r.json'" || true
      ;;
    vtc)
      local tr=()
      if [ "$r" != 0 ]; then mapfile -t tr < <(traced "go-local-$CORPUS-$scenario-r$r"); fi
      measure --set "scenario=$scenario" --set tool=vtc --set "rep=$r" --set phase=run -- \
        "${tr[@]}" shinsoku run "$scenario" --ui stream || true
      local runs=(.shinsoku/runs/*/)
      cp -r "${runs[-1]}" "$OUT/vtc-$CORPUS-$scenario-$r"
      ;;
  esac
}

for scenario in warm cold; do
  for tool in go vtc; do
    run_tool "$scenario" "$tool" 0
  done
  rm -f "$RAW.tmp"
  grep -v '"rep": "0"' "$RAW" > "$RAW.tmp" || true
  mv "$RAW.tmp" "$RAW"
  for ((r = 1; r <= REPS; r++)); do
    for tool in $(rotate "$r" go vtc); do
      run_tool "$scenario" "$tool" "$r"
    done
    parity go --ref "$OUT/go-$CORPUS-$scenario-$r.json" --got "$OUT/vtc-$CORPUS-$scenario-$r/steps/*.json" \
      --set "scenario=$scenario" --set tool=vtc --set "rep=$r" || fail=1
  done
done
exit "$fail"
