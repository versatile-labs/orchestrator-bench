#!/usr/bin/env bash
# Usage: bench/go-local.sh <corpus>
# One machine: plain go test against vtc run, warm (test cache primed) and cold (fresh GOCACHE, -count=1).
# With BENCH_TOOLS=vtc only vtc runs and parity reads the stored reference.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=go CORPUS="$1"
C="$WORK/corpus"
COMMIT="$("$ROOT/bin/corpus" go "$CORPUS" "$C" "$TOOLS")"
RAW="$OUT/raw-go-local-$CORPUS.jsonl"
cd "$C"
go mod download
record_env "go=$(go env GOVERSION)"
calibrate
fail=0

run_tool() {
  local scenario="$1" tool="$2" r="$3" flags=""
  if [ "$scenario" = cold ]; then
    flags="-count=1"
    export GOCACHE="$WORK/gocache-cold"
    rm -rf "$GOCACHE" "${XDG_CACHE_HOME:-$HOME/.cache}/shinsoku" "${XDG_CACHE_HOME:-$HOME/.cache}/vxc"
  else
    export GOCACHE="$WORK/gocache-warm"
  fi
  case "$tool" in
    go)
      measure --set "scenario=$scenario" --set "tool=go test" --set "rep=$r" --set phase=run -- \
        sh -c "go test $flags -json ./... > '$OUT/go-$CORPUS-$scenario-$r.json'" || true
      ;;
    vtcbase)
      measure --set "scenario=$scenario" --set "tool=vtc main" --set "rep=$r" --set phase=run -- \
        "$TOOLS/base/shinsoku" run "$scenario" --ui stream || true
      ;;
    vtc)
      measure --set "scenario=$scenario" --set tool=vtc --set "rep=$r" --set phase=run -- \
        shinsoku run "$scenario" --ui stream || true
      local runs=(.shinsoku/runs/*/)
      cp -r "${runs[-1]}" "$OUT/vtc-$CORPUS-$scenario-$r"
      ;;
  esac
}

arms=(go vtc)
if [ -n "${BASE_REF:-}" ]; then
  arms=(go vtcbase vtc)
fi
for scenario in warm cold; do
  for tool in $(measured "${arms[@]}"); do
    run_tool "$scenario" "$tool" 0
  done
  rm -f "$RAW.tmp"
  grep -v '"rep": "0"' "$RAW" > "$RAW.tmp" || true
  mv "$RAW.tmp" "$RAW"
  for ((r = 1; r <= REPS; r++)); do
    for tool in $(rotate_measured "$r" "${arms[@]}"); do
      run_tool "$scenario" "$tool" "$r"
    done
    parity go --ref "$(ref_or "go/$CORPUS-$scenario" "$OUT/go-$CORPUS-$scenario-$r.json")" --got "$OUT/vtc-$CORPUS-$scenario-$r/steps/*.json" \
      --set "scenario=$scenario" --set tool=vtc --set "rep=$r" || fail=1
  done
  if [ "$scenario" = warm ]; then
    profiled "go-$CORPUS-warm" sh -c 'go test -json ./... > /dev/null'
    profiled "vtc-$CORPUS-warm" shinsoku run warm --ui stream
  fi
done
exit "$fail"
