#!/usr/bin/env bash
# Usage: bench/rw-ci-k4.sh <corpus> <shard 1..4>
# One CI shard of ci-k4-pr: the merged change of corpora/realworld/corpora.env (PRB to PRH, 5 to 20 files) over four
# jobs. Each job fills its tools' caches with one unmeasured run of the parent (the previous CI run), restores them
# before every run, and runs its share of what the change reaches: the plain runner with its own selection (go: every
# fourth package of `go list`; Jest: `--changedSince` and `--shard`; Playwright: `--only-changed` and `--shard`) against
# vtc's plan (a plan phase, then the shard). turbo has no split and is not measured here.
# shellcheck source=bench/rw-lib.sh
. "$(dirname "$0")/rw-lib.sh"
I="$2"
RAW="$OUT/raw-realworld-ci-k4-$CORPUS-$I.jsonl"
SC=ci-k4-pr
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
rw_env

for tool in $(k4_tools); do
  for d in $(cache_dirs "$tool"); do rm -rf "$d"; done
  rm -rf "$C/.shinsoku"
  cd "$C"
  read -r -a cfg <<< "$(jest_config_args)"
  case "$RW_SUITE/$tool" in
    go/go) GOCACHE="$WORK/gocache-go" go test -json ./... > /dev/null 2>&1 || true ;;
    go/vtc) GOCACHE="$WORK/gocache-vtc" shinsoku run warm --ui stream > /dev/null 2>&1 || true ;;
    jest/jest-changed) npx jest "${cfg[@]}" --cacheDirectory="$WORK/jestcache-jest" --json --outputFile=/dev/null > /dev/null 2>&1 || true ;;
    jest/vtc) shinsoku jest run --shard 1/1 --out .shinsoku/fill -- "${cfg[@]}" --cacheDirectory="$WORK/jestcache-vtc" > /dev/null 2>&1 || true ;;
    playwright/vtc)
      shinsoku playwright plan e2e --shards 1 > /dev/null 2>&1 && shinsoku playwright test --shard 0 --cache --out .shinsoku/fill > /dev/null 2>&1 || true
      ;;
  esac
  save_caches "$tool" base
done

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
      pkgs="$(GOCACHE="$WORK/gocache-go" go list ./... | awk -v i="$((I - 1))" '(NR - 1) % 4 == i' | tr '\n' ' ')"
      measure "${m[@]}" --set phase=run -- env GOCACHE="$WORK/gocache-go" sh -c "go test -json $pkgs > '$out.json'" || true
      ;;
    go/vtc)
      measure "${m[@]}" --set phase=plan -- env GOCACHE="$WORK/gocache-vtc" shinsoku plan ci-changed --shards 4 --affected --base "$BASE" --force-selection --out .shinsoku/plan.json || true
      measure "${m[@]}" --set phase=run -- env GOCACHE="$WORK/gocache-vtc" shinsoku test --shard "$((I - 1))" --out ".shinsoku/shards/$r/$I" || true
      cp ".shinsoku/shards/$r/$I/test.json" "$out.json" 2> /dev/null || true
      ;;
    jest/jest-changed)
      measure "${m[@]}" --set phase=run -- npx jest "${cfg[@]}" --cacheDirectory="$WORK/jestcache-jest" --changedSince="$BASE" --shard="$I/4" --json --outputFile="$out.json" || true
      ;;
    jest/vtc)
      rm -rf .shinsoku/k
      measure "${m[@]}" --set phase=run -- shinsoku jest run --affected --base "$BASE" --shard "$I/4" --out .shinsoku/k -- "${cfg[@]}" --cacheDirectory="$WORK/jestcache-vtc" || true
      rm -rf "$out.vtc"
      mkdir -p "$out.vtc"
      cp -r .shinsoku/k/. "$out.vtc/" 2> /dev/null || true
      ;;
    playwright/pw-changed)
      measure "${m[@]}" --set phase=run -- env PLAYWRIGHT_JSON_OUTPUT_FILE="$out.json" npx playwright test --project=chromium --only-changed="$BASE" --shard="$I/4" --reporter=json || true
      ;;
    playwright/vtc)
      measure "${m[@]}" --set phase=plan -- shinsoku playwright plan e2e --shards 4 --since "$BASE" || true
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
