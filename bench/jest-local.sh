#!/usr/bin/env bash
# Usage: bench/jest-local.sh
# One machine: npx jest against shinsoku jest run; also writes the timings the CI shards plan from.
# shellcheck source=bench/jest-setup.sh
. "$(dirname "$0")/jest-setup.sh"
RAW="$OUT/raw-jest-local.jsonl"
fail=0
npx jest --json --outputFile="$WORK/prime.json" > /dev/null 2>&1 || true
shinsoku jest run --out .shinsoku/jest-prime || true
for ((r = 1; r <= REPS; r++)); do
  for tool in $(rotate "$r" jest vtc); do
    case "$tool" in
      jest)
        measure --set scenario=one-machine --set tool=jest --set "rep=$r" --set phase=run -- \
          npx jest --json --outputFile="$OUT/jest-$r.json" || true
        ;;
      vtc)
        measure --set scenario=one-machine --set tool=vtc --set "rep=$r" --set phase=run -- \
          shinsoku jest run --out ".shinsoku/jest-r$r" || true
        ;;
    esac
  done
  parity jest --root "$C" --ref "$OUT/jest-$r.json" --got ".shinsoku/jest-r$r/*/report-*.json" \
    --set scenario=one-machine --set tool=vtc --set "rep=$r" || fail=1
done
shinsoku jest times merge .shinsoku/jest-prime/* .shinsoku/jest-r*/* --out "$OUT/jest-times.json"
cp "$OUT/jest-1.json" "$OUT/jest-reference.json"
exit "$fail"
