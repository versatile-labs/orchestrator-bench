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
      measure --set "scenario=$scenario" --set tool=vtc --set "rep=$r" --set phase=run -- \
        shinsoku run "$scenario" --ui stream || true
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

trusted_setup() {
  local file T="$1" log="$2"
  rm -rf "$T"
  cp -a "$C" "$T"
  cd "$T"
  rm -rf .shinsoku
  printf 'version: 1\ngates:\n  check:\n    trust: {agreements: 1}\n    steps:\n      - id: test\n        run: go test ./...\n        select: gotest\n        split: {by: gotest, shards: 4, tests: true}\n' > shinsoku.yml
  git add shinsoku.yml
  git -c user.email=bench@example.invalid -c user.name=bench commit -q -m trusted
  export GOCACHE="$WORK/gocache-warm"
  go test ./... > /dev/null 2>&1 || true
  shinsoku run --ui stream > "$log" 2>&1 || true
  file="$(git ls-files '*.go' | grep -v _test | head -n 1)"
  printf '\nvar _ = 1\n' >> "$file"
  shinsoku shadow --base HEAD >> "$log" 2>&1 || true
  git checkout -q -- "$file"
  shinsoku run --ui stream >> "$log" 2>&1 || true
  if shinsoku run --ui stream 2>&1 | tee -a "$log" | grep -q 'NOTHING AFFECTED'; then
    echo "trusted $CORPUS ($T): the unchanged run skips go test"
  else
    echo "trusted $CORPUS ($T): the unchanged run does not skip go test" >&2
    grep -E 'nothing changed since|whole' "$log" | tail -n 3 >&2 || true
  fi
  cd "$C"
}

run_trusted() {
  local tool="$1" r="$2" before after
  cd "$T"
  export GOCACHE="$WORK/gocache-warm"
  case "$tool" in
    go)
      measure --set scenario=trusted --set "tool=go test" --set "rep=$r" --set phase=run -- \
        sh -c "go test -json ./... > '$OUT/go-$CORPUS-trusted-$r.json'" || true
      ;;
    vtc)
      before="$(find .shinsoku/runs -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | tail -n 1)"
      measure --set scenario=trusted --set tool=vtc --set "rep=$r" --set phase=run -- \
        sh -c "shinsoku run --ui stream > '$OUT/vtc-$CORPUS-trusted-$r.log' 2>&1" || true
      after="$(find .shinsoku/runs -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | tail -n 1)"
      mkdir -p "$OUT/vtc-$CORPUS-trusted-$r/steps"
      if [ -n "$after" ] && [ "$after" != "$before" ]; then
        cp -r "$after/." "$OUT/vtc-$CORPUS-trusted-$r/"
      fi
      : > "$OUT/vtc-$CORPUS-trusted-$r/steps/skipped.json"
      ;;
  esac
  cd "$C"
}

trusted_go_calls() {
  local shim="$WORK/go-shim" real calls="$OUT/trusted-go-calls-$CORPUS.txt"
  real="$(command -v go)"
  mkdir -p "$shim"
  printf '#!/bin/sh\necho "$*" >> "%s"\nexec "%s" "$@"\n' "$calls" "$real" > "$shim/go"
  chmod +x "$shim/go"
  (
    export PATH="$shim:$PATH" GOCACHE="$WORK/gocache-warm"
    trusted_setup "$WORK/corpus-trusted-shim" "$OUT/trusted-setup-shim-$CORPUS.log"
    : > "$calls"
    cd "$WORK/corpus-trusted-shim"
    shinsoku run --ui stream 2>&1 | tail -n 1
  )
  echo "trusted $CORPUS: go processes started by an unchanged vtc run: $(wc -l < "$calls")"
  cat "$calls"
}

T="$WORK/corpus-trusted"
trusted_setup "$T" "$OUT/trusted-setup-$CORPUS.log"
for tool in go vtc; do
  run_trusted "$tool" 0
done
rm -f "$RAW.tmp"
grep -v '"rep": "0"' "$RAW" > "$RAW.tmp" || true
mv "$RAW.tmp" "$RAW"
for ((r = 1; r <= REPS; r++)); do
  for tool in $(rotate "$r" go vtc); do
    run_trusted "$tool" "$r"
  done
  parity go --failing-only --ref "$OUT/go-$CORPUS-trusted-$r.json" --got "$OUT/vtc-$CORPUS-trusted-$r/steps/*.json" \
    --set scenario=trusted --set tool=vtc --set "rep=$r" || fail=1
done
trusted_go_calls
exit "$fail"
