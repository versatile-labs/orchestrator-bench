#!/usr/bin/env bash
# Usage: bench/rw-ci-k4.sh <corpus> plan
#        bench/rw-ci-k4.sh <corpus> <shard 1..4>
# ci-k4-pr: the merged change of corpora/realworld/corpora.env (PRB to PRH, 5 to 20 files) over four jobs, as a CI
# matrix runs it. The plan job fills vtc's caches with one unmeasured run of the parent (the previous CI run), which
# records the timings, then measures vtc's planning of the change for each repetition and uploads the plan and the
# timings. Each shard job fills its own tools' caches the same way, restores them before every run, takes the plan and
# the timings from the plan job (so the four shards cut one plan), and runs its share of what the change reaches: the
# plain runner with its own selection and split (go: every fourth package of `go list`, with -count=1 as vtc's
# gate; Jest: `--changedSince` and `--shard`; Playwright: `--only-changed` and `--shard`) against vtc's shard. The
# turbo arm has no split and is not measured here.
# shellcheck source=bench/rw-lib.sh
. "$(dirname "$0")/rw-lib.sh"
MODE="$2"
SC=ci-k4-pr
PLANDIR="$WORK/plan/rwplan-$CORPUS"
if [ "$MODE" = plan ]; then
  RAW="$OUT/raw-realworld-ci-k4-plan-$CORPUS.jsonl"
else
  I="$MODE"
  RAW="$OUT/raw-realworld-ci-k4-$CORPUS-$I.jsonl"
fi
COMMIT="$("$ROOT/bin/rw-fetch" "$CORPUS" "$R")"
rw_chain pr "$(rw_var PRB)" "$(rw_var PRH)"
BASE="${CH[0]}"
HEAD="${CH[1]}"

k4_tools() {
  case "$RW_SUITE" in
    go) echo "go vtc" ;;
    jest) echo "jest-changed vtc" ;;
    playwright) echo "pw-changed vtc" ;;
  esac
}

rw_goto "$BASE"
rw_install
rw_rebuild
rw_config
rw_exports
rw_probe
rw_env

# k4_fill <tool>: the previous CI run of the parent, which fills the tool's caches and, for vtc, records its timings.
k4_fill() {
  local tool="$1" cfg
  read -r -a cfg <<< "$(jest_config_args)"
  cd "$C"
  case "$RW_SUITE/$tool" in
    go/go) GOCACHE="$WORK/gocache-go" go test -json ./... > /dev/null 2>&1 || true ;;
    go/vtc) GOCACHE="$WORK/gocache-vtc" shinsoku run warm --ui stream > /dev/null 2>&1 || true ;;
    jest/jest-changed) npx jest "${cfg[@]}" --cacheDirectory="$WORK/jestcache-jest" --json --outputFile=/dev/null > /dev/null 2>&1 || true ;;
    jest/vtc)
      shinsoku jest run --shard 1/1 --out .shinsoku/fill -- "${cfg[@]}" --cacheDirectory="$WORK/jestcache-vtc" > /dev/null 2>&1 || true
      shinsoku jest times merge .shinsoku/fill/* --out "$WORK/jest-times.json" || true
      ;;
    playwright/vtc)
      shinsoku playwright plan e2e --shards 1 > /dev/null 2>&1 && shinsoku playwright test --shard 0 --cache --out .shinsoku/fill > /dev/null 2>&1 || true
      shinsoku playwright times merge .shinsoku/fill/* --out "$WORK/playwright-times.json" || true
      ;;
  esac
}

fill_all() {
  local tool d
  for tool in $(k4_tools); do
    for d in $(cache_dirs "$tool"); do rm -rf "$d"; done
    rm -rf "$C/.shinsoku"
    k4_fill "$tool"
    save_caches "$tool" base
  done
}

fill_all

# k4_times: puts the timings of the plan job where vtc reads them.
k4_times() {
  mkdir -p "$C/.shinsoku"
  case "$RW_SUITE" in
    jest) cp "$PLANDIR/jest-times.json" "$C/.shinsoku/jest-times.json" 2> /dev/null || true ;;
    playwright) cp "$PLANDIR/playwright-times.json" "$C/.shinsoku/playwright-times.json" 2> /dev/null || true ;;
  esac
}

if [ "$MODE" = plan ]; then
  OUTP="$OUT/rwplan-$CORPUS"
  mkdir -p "$OUTP"
  cp "$WORK/jest-times.json" "$OUTP/" 2> /dev/null || true
  cp "$WORK/playwright-times.json" "$OUTP/" 2> /dev/null || true
  rw_goto "$HEAD"
  rw_rebuild
  cd "$C"
  for ((r = 1; r <= REPS; r++)); do
    case "$RW_SUITE" in
      go)
        measure --set "scenario=$SC" --set tool=vtc --set "rep=$r" --set phase=plan -- \
          env GOCACHE="$WORK/gocache-vtc" shinsoku plan ci-changed --shards 4 --affected --base "$BASE" --force-selection --out .shinsoku/plan.json || true
        cp .shinsoku/plan.json "$OUTP/plan.json" 2> /dev/null || true
        ;;
      playwright)
        cp "$WORK/playwright-times.json" .shinsoku/playwright-times.json 2> /dev/null || true
        measure --set "scenario=$SC" --set tool=vtc --set "rep=$r" --set phase=plan -- \
          shinsoku playwright plan e2e --shards 4 --since "$BASE" || true
        cp .shinsoku/playwright-plan.json "$OUTP/playwright-plan.json" 2> /dev/null || true
        ;;
    esac
  done
  exit 0
fi

# k4_run <tool> <rep>: the measured shard of one tool, on the checked-out change.
k4_run() {
  local tool="$1" r="$2" label pkgs out
  out="$OUT/rwk-$CORPUS-$r-$I-$tool"
  label="$(tool_label "$tool")"
  local m=(--set "scenario=$SC" --set "tool=$label" --set "rep=$r" --set "shard=$I")
  cd "$C"
  read -r -a cfg <<< "$(jest_config_args)"
  case "$RW_SUITE/$tool" in
    go/go)
      pkgs="$(go list ./... | awk -v i="$((I - 1))" '(NR - 1) % 4 == i' | tr '\n' ' ')"
      measure "${m[@]}" --set phase=run -- env GOCACHE="$WORK/gocache-go" sh -c "go test -count=1 -timeout=0 -json $pkgs > '$out.json'" || true
      ;;
    go/vtc)
      mkdir -p .shinsoku
      cp "$PLANDIR/plan.json" .shinsoku/plan.json 2> /dev/null || true
      measure "${m[@]}" --set phase=run -- env GOCACHE="$WORK/gocache-vtc" shinsoku test --shard "$((I - 1))" --out ".shinsoku/shards/$r/$I" || true
      cp ".shinsoku/shards/$r/$I/test.json" "$out.json" 2> /dev/null || true
      ;;
    jest/jest-changed)
      measure "${m[@]}" --set phase=run -- npx jest "${cfg[@]}" --cacheDirectory="$WORK/jestcache-jest" --changedSince="$BASE" --shard="$I/4" --json --outputFile="$out.json" || true
      ;;
    jest/vtc)
      k4_times
      measure "${m[@]}" --set phase=run -- shinsoku jest run --affected --base "$BASE" --shard "$I/4" --out .shinsoku/k -- "${cfg[@]}" --cacheDirectory="$WORK/jestcache-vtc" || true
      rm -rf "$out.vtc"
      mkdir -p "$out.vtc"
      cp -r .shinsoku/k/. "$out.vtc/" 2> /dev/null || true
      ;;
    playwright/pw-changed)
      measure "${m[@]}" --set phase=run -- env PLAYWRIGHT_JSON_OUTPUT_FILE="$out.json" npx playwright test --project=chromium --only-changed="$BASE" --shard="$I/4" --reporter=json || true
      ;;
    playwright/vtc)
      mkdir -p .shinsoku
      cp "$PLANDIR/playwright-plan.json" .shinsoku/playwright-plan.json 2> /dev/null || true
      measure "${m[@]}" --set phase=run -- shinsoku playwright test --shard "$((I - 1))" --cache --out .shinsoku/k || true
      cp .shinsoku/k/report.json "$out.vtc.json" 2> /dev/null || true
      ;;
  esac
}

for ((r = 1; r <= REPS; r++)); do
  mapfile -t order < <(k4_tools | tr ' ' '\n')
  for tool in $(rotate "$r" "${order[@]}"); do
    rw_goto "$BASE"
    restore_caches "$tool" base
    rw_goto "$HEAD"
    rw_rebuild
    k4_run "$tool" "$r"
  done
done
