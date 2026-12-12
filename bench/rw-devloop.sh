#!/usr/bin/env bash
# Usage: bench/rw-devloop.sh <corpus>
# One machine, one real product, its own history replayed (corpora/realworld/corpora.env). Each tool starts every
# series from the caches it saved after one unmeasured run of the base, then moves one real commit at a time:
#   edit-1..3   three successive real commits, each rerun measured, the caches carried from one rerun to the next
#   pull-10     the next ten commits of the history at once
#   pr          one merged change of 5 to 20 files, from its parent
#   switch      a commit ahead of the base with the same dependencies, then switch-back to the base
# Every rerun selects what changed since the commit before it (`--affected --base`, `--changedSince`,
# `--only-changed`, `turbo --affected`) and every failure of the plain reference must also fail under the others.
# shellcheck source=bench/rw-lib.sh
. "$(dirname "$0")/rw-lib.sh"
RAW="$OUT/raw-realworld-devloop-$CORPUS.jsonl"
fail=0
COMMIT="$("$ROOT/bin/rw-fetch" "$CORPUS" "$R")"
rw_chain edit "$(rw_var P)" "$(rw_var E1)" "$(rw_var E2)" "$(rw_var E3)"
EDIT=("${CH[@]}")
rw_chain pull "$(rw_var P)" "$(rw_var TIP10)"
PULL=("${CH[@]}")
rw_chain pr "$(rw_var PRB)" "$(rw_var PRH)"
PR=("${CH[@]}")
rw_chain switch "$(rw_var P)" "$(rw_var SW)" "$(rw_var P)"
SWITCH=("${CH[@]}")

CUR=""
rw_move() {
  if [ -z "$CUR" ]; then
    rw_goto "$1"
    rw_install
    rw_rebuild
  else
    rw_step "$CUR" "$1"
  fi
  CUR="$1"
}

rw_move "${EDIT[0]}"
rw_config
rw_exports
rw_probe
rw_env

# rw_warm <tool>: the previous CI run of the checked-out commit, which fills the tool's caches.
rw_warm() {
  cd "$C"
  case "$RW_SUITE/$1" in
    go/go) GOCACHE="$WORK/gocache-go" go test -json ./... > /dev/null 2>&1 || true ;;
    go/vtc) GOCACHE="$WORK/gocache-vtc" shinsoku run warm --ui stream > /dev/null 2>&1 || true ;;
    jest/jest-changed | jest/jest-full)
      read -r -a cfg <<< "$(jest_config_args)"
      npx jest "${cfg[@]}" --cacheDirectory="$WORK/jestcache-jest" --json --outputFile=/dev/null > /dev/null 2>&1 || true
      ;;
    jest/turbo-affected)
      read -r -a cfg <<< "$(jest_config_args)"
      TURBO_CACHE_DIR="$WORK/turbocache" yarn turbo run test --no-daemon --output-logs=none -- --cacheDirectory="$WORK/jestcache-turbo" --json --outputFile=.bench-jest.json > /dev/null 2>&1 || true
      ;;
    jest/vtc)
      read -r -a cfg <<< "$(jest_config_args)"
      shinsoku jest run --shard 1/1 --out .shinsoku/fill -- "${cfg[@]}" --cacheDirectory="$WORK/jestcache-vtc" > /dev/null 2>&1 || true
      ;;
    playwright/vtc)
      shinsoku playwright plan e2e --shards 1 > /dev/null 2>&1 && shinsoku playwright test --shard 0 --cache --out .shinsoku/fill > "$OUT/warm-$2.log" 2>&1 || true
      mkdir -p "$OUT/raw-$2"
      find "$C/.shinsoku" -name "*.cov" -type d -prune -exec cp -a {} "$OUT/raw-$2/" ";" 2> /dev/null || true
      if [ "$VTC_SELECT" = playwright-coverage ]; then
        shinsoku shadow --base "$(git rev-parse HEAD)" 2>&1 | tail -n 40 || true
        shinsoku shadow --base "$(git rev-parse HEAD)" 2>&1 | tail -n 40 || true
      fi
      ;;
  esac
}

fill_base() {
  local tag="$1" tool d
  for tool in $(tools_of); do
    for d in $(cache_dirs "$tool"); do
      rm -rf "$d"
    done
    rm -rf "$C/.shinsoku"
    rw_warm "$tool" "$tag"
    if [ -d "$C/.shinsoku/playwright-coverage" ]; then
      mkdir -p "$OUT/coverage-map-$tag"
      cp -a "$C/.shinsoku/playwright-coverage/." "$OUT/coverage-map-$tag/"
    fi
    save_caches "$tool" "$tag"
  done
}

fill_base base
rw_move "${PR[0]}"
fill_base pr

# series <tool> <rep> <cache tag> <scenario names> <commit>...: the tool's caches restored at the first commit, then
# one measured rerun per step.
series() {
  local tool="$1" rep="$2" tag="$3" names="$4" i sc prev chain na
  shift 4
  chain=("$@")
  read -r -a na <<< "$names"
  rw_move "${chain[0]}"
  restore_caches "$tool" "$tag"
  for ((i = 1; i < ${#chain[@]}; i++)); do
    prev="${chain[i - 1]}"
    sc="${na[i - 1]}"
    if [ -n "${RW_ONLY:-}" ] && [[ " $RW_ONLY " != *" $sc "* ]]; then
      rw_move "${chain[i]}"
      continue
    fi
    rw_move "${chain[i]}"
    git -C "$C" diff --name-only "$prev" "${chain[i]}" > "$OUT/changed-$sc.txt" 2> /dev/null || true
    run_tool "$tool" "$prev" "$OUT/rw-$CORPUS-$sc-$rep-$tool" \
      --set "scenario=$sc" --set "tool=$(tool_label "$tool")" --set "rep=$rep" --set phase=run
  done
}

for ((r = 1; r <= REPS; r++)); do
  for tool in $(rotate_all "$r"); do
    series "$tool" "$r" base "edit-1 edit-2 edit-3" "${EDIT[@]}"
    if [ -z "${RW_ONLY:-}" ]; then
      series "$tool" "$r" base "pull-10" "${PULL[@]}"
      series "$tool" "$r" pr "pr" "${PR[@]}"
      series "$tool" "$r" base "switch switch-back" "${SWITCH[@]}"
    fi
  done
  for sc in edit-1 edit-2 edit-3 pull-10 pr switch switch-back; do
    if [ -n "${RW_ONLY:-}" ]; then continue; fi
    rw_parity "$sc" "$r" "$OUT/rw-$CORPUS-$sc-$r"
  done
done
exit "$fail"
