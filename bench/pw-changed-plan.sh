#!/usr/bin/env bash
# Usage: bench/pw-changed-plan.sh
# The plan job of playwright-changed. One unmeasured run of the base records the timings each tool
# plans from (the previous CI run). With BENCH_TOOLS=all, plain `npx playwright test --only-changed`
# in one job is measured and is the parity reference; then each tool's planning step of the change.
# shellcheck source=bench/pw-changed-setup.sh
. "$(dirname "$0")/pw-changed-setup.sh"
RAW="$OUT/raw-playwright-changed-plan-$CORPUS.jsonl"
P="$OUT/plan-changed-$CORPUS"
mkdir -p "$P"
pw_env

git -c advice.detachedHead=false checkout -q "$BASE_REV"
if natives; then
  PLAYWRIGHT_JSON_OUTPUT_FILE="$WORK/calibrate.json" npx playwright test --reporter=json > /dev/null || true
  "$NSX" extract-timing --report-file "$WORK/calibrate.json" --output-file "$WORK/nsx-shard.json" --project chromium
  "$NSX" merge-timing --new "$WORK/nsx-shard.json" --output "$P/nsx-timing.json"
fi
shinsoku playwright plan e2e --shards "$K"
for ((i = 0; i < K; i++)); do
  shinsoku playwright test --shard "$i" --out ".shinsoku/calibrate/$i" || true
done
shinsoku playwright times merge .shinsoku/calibrate/* --out .shinsoku/playwright-times.json
rm -rf .shinsoku/calibrate .shinsoku/playwright-plan.json test-results
git -c advice.detachedHead=false checkout -q "$COMMIT"

if natives; then
  for ((r = 1; r <= REPS; r++)); do
    measure --set "scenario=$SCEN" --set "tool=playwright --only-changed (1 job)" --set "rep=$r" --set phase=run -- \
      env PLAYWRIGHT_JSON_OUTPUT_FILE="$OUT/chgfull-$CORPUS-$r.json" npx playwright test --reporter=json "--only-changed=$BASE_REV" > /dev/null || true
  done
  files="$(jq '[.. | objects | select(has("specs")) | .file] | unique | length' "$OUT/chgfull-$CORPUS-1.json")"
  if [ "$files" != 3 ]; then
    echo "playwright --only-changed reached $files spec files, want 3" >&2
    exit 1
  fi
fi

for ((r = 1; r <= REPS; r++)); do
  for tool in $(rotate_measured "$r" nsx vtc); do
    case "$tool" in
      nsx)
        measure --set "scenario=$SCEN" --set tool=nsx --set "rep=$r" --set phase=plan -- sh -c \
          "npx playwright test --list --reporter=json --project chromium '--only-changed=$BASE_REV' > '$WORK/list.json' && '$NSX' assign --test-list '$WORK/list.json' --timing-file '$P/nsx-timing.json' --shards $K --project chromium --output-format json > '$P/nsx-assignment.json'"
        ;;
      vtc)
        measure --set "scenario=$SCEN" --set tool=vtc --set "rep=$r" --set phase=plan -- \
          shinsoku playwright plan e2e --shards "$K" --since "$BASE_REV"
        ;;
    esac
  done
done
cp .shinsoku/playwright-plan.json "$P/vtc-plan.json"
