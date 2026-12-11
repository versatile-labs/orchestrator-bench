#!/usr/bin/env bash
# Usage: bench/go-changed-plan.sh <corpus>
# The plan job of ci-k4-changed. For each change: one unmeasured vtc run of the base records the
# timings (the previous CI run), then the naive split (go list) and vtc plan of the change are measured.
# When the vtc build offers `plan --affected`, vtc plans only the packages the change reaches.
# With BUILD=on vtc also builds the test binaries of the plan once (`plan --build`), in the same checkout
# path the shards use, and keeps each change's build in $BASE/builds/rep-<rep> for its own artifact.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
GATE="${VTC_GATE:-ci-changed}"
SUITE=go CORPUS="$1"
RAW="$OUT/raw-go-changed-plan-$CORPUS.jsonl"
mapfile -t ids < <(awk -v c="$CORPUS" '$1 == c { print $2 }' "$ROOT/corpora/go/changes.txt")
ids+=(fail)
record_env "go=$(go env GOVERSION)"
calibrate
r=0
for id in "${ids[@]}"; do
  if [ "$id" = fail ]; then rep=fail scenario=ci-k4-changed-injected-failure; else r=$((r + 1)) rep="$r" scenario=ci-k4-changed; fi
  C="$WORK/changed-$id"
  if [ "${BUILD:-off}" = on ]; then C="$WORK/changed"; fi
  P="$OUT/chg-plan-$CORPUS/$id"
  mkdir -p "$P"
  base="$("$ROOT/bench/go-change-prep.sh" "$CORPUS" "$id" "$C")"
  COMMIT="$(git -C "$C" rev-parse HEAD)"
  cd "$C"
  git -c advice.detachedHead=false checkout -q "$base"
  GOCACHE="$WORK/gocache-calibrate" shinsoku run "$GATE" --ui stream > /dev/null 2>&1 || true
  rm -rf "$WORK/gocache-calibrate"
  git -c advice.detachedHead=false checkout -q "$COMMIT"
  affected=()
  if grep -q -- --affected <<< "$(shinsoku plan --help 2>&1 || true)"; then affected=(--affected --base "$base" --force-selection); fi
  building=()
  if [ "${BUILD:-off}" = on ]; then building=(--build); fi
  for tool in $(rotate_measured "$r" go gocache vtc); do
    export GOCACHE="$WORK/gocache-plan"
    rm -rf "$GOCACHE"
    case "$tool" in
      go) measure --set "scenario=$scenario" --set "tool=go test" --set "rep=$rep" --set phase=plan --set "change=$id" -- \
        sh -c "go list ./... > '$P/naive.txt'" ;;
      gocache) measure --set "scenario=$scenario" --set "tool=go test (setup-go cache)" --set "rep=$rep" --set phase=plan --set "change=$id" -- \
        sh -c "go list ./... > '$P/naive-gocache.txt'" ;;
      vtc) measure --set "scenario=$scenario" --set tool=vtc --set "rep=$rep" --set phase=plan --set "change=$id" -- \
        shinsoku plan "$GATE" --shards 4 "${affected[@]}" "${building[@]}" --out .shinsoku/plan.json ;;
    esac
  done
  cp .shinsoku/plan.json "$P/plan.json"
  if [ "${BUILD:-off}" = on ]; then
    mkdir -p "$BASE/builds"
    cp -a .shinsoku/build "$BASE/builds/rep-$rep"
    du -sh "$BASE/builds/rep-$rep" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
  fi
  if [ "${#affected[@]}" -gt 0 ]; then touch "$P/affected"; fi
  cd "$WORK"
done
