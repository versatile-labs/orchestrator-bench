#!/usr/bin/env bash
# Usage: bench/jest-local.sh <corpus>
# One machine: npx jest against shinsoku jest run, warm (Jest's transform cache primed) and cold (--no-cache).
# Also writes the timings the CI shards plan from, and measures the planning step of
# NSXBet's jest-orchestrator (discover and assign) for the CI k=4 scenario. With BENCH_TOOLS=vtc only vtc
# runs, parity reads the stored reference and the CI shards get only vtc's timings.
# shellcheck source=bench/jest-setup.sh
. "$(dirname "$0")/jest-setup.sh"
RAW="$OUT/raw-jest-local-$CORPUS.jsonl"
fail=0
jest_env
if natives; then
  npx jest --json --outputFile="$WORK/prime.json" > /dev/null 2>&1 || true
fi
shinsoku jest run --out .shinsoku/jest-prime || true
for scenario in warm cold; do
  extra=()
  if [ "$scenario" = cold ]; then
    extra=(--no-cache)
  fi
  for ((r = 1; r <= REPS; r++)); do
    for tool in $(rotate_measured "$r" jest vtc); do
      case "$tool" in
        jest)
          measure --set "scenario=$scenario" --set tool=jest --set "rep=$r" --set phase=run -- \
            npx jest "${extra[@]}" --json --outputFile="$OUT/jest-$CORPUS-$scenario-$r.json" || true
          ;;
        vtc)
          measure --set "scenario=$scenario" --set tool=vtc --set "rep=$r" --set phase=run -- \
            shinsoku jest run --out ".shinsoku/jest-$scenario-r$r" -- "${extra[@]}" || true
          mkdir -p "$OUT/vtc-jest-$CORPUS-$scenario-r$r"
          cp -r ".shinsoku/jest-$scenario-r$r/." "$OUT/vtc-jest-$CORPUS-$scenario-r$r/" || true
          ;;
      esac
    done
    parity jest --root "$C" --ref "$(ref_or "jest/$CORPUS-$scenario" "$OUT/jest-$CORPUS-$scenario-$r.json")" --got ".shinsoku/jest-$scenario-r$r/*/report-*.json" \
      --set "scenario=$scenario" --set tool=vtc --set "rep=$r" || fail=1
  done
done
mkdir -p "$OUT/plan-jest-$CORPUS"
timed=()
for dir in .shinsoku/jest-prime/* .shinsoku/jest-warm-r*/*; do
  if [ -f "$dir/times.json" ]; then
    timed+=("$dir")
  fi
done
if [ "${#timed[@]}" -gt 0 ]; then
  shinsoku jest times merge "${timed[@]}" --out "$OUT/plan-jest-$CORPUS/jest-times.json"
else
  echo "no passing vtc record left timings: the CI shards plan without them" >&2
fi
if ! natives; then
  exit "$fail"
fi
P="$OUT/plan-jest-$CORPUS"
"$NSXJ" discover --root . --output "$WORK/nsx-tests.json" || true
"$NSXJ" assign --manifest "$WORK/nsx-tests.json" --shards 1 --output "$WORK/nsx-calibrate.json" || true
"$NSXJ" run-shard --root . --assignment "$WORK/nsx-calibrate.json" --shard 1 --output "$WORK/nsx-calibrate-timing.json" || true
timings=""
if "$NSXJ" merge-timing --new "$WORK/nsx-calibrate-timing.json" --output "$P/nsx-timing.json"; then
  timings="--timings '$P/nsx-timing.json'"
fi
for ((r = 1; r <= REPS; r++)); do
  measure --set scenario=ci-k4 --set tool=nsx --set "rep=$r" --set phase=plan -- sh -c \
    "'$NSXJ' discover --root . --output '$WORK/nsx-tests.json' && '$NSXJ' assign --manifest '$WORK/nsx-tests.json' $timings --shards 4 --output '$P/nsx-assignment.json'" || true
done
cp "$OUT/jest-$CORPUS-warm-1.json" "$OUT/jest-reference-$CORPUS.json"
exit "$fail"
