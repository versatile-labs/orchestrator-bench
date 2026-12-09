# shellcheck shell=bash
# Shared setup of the bench scripts: folders, the measure wrapper, the repetition order, the tool
# selection (BENCH_TOOLS=vtc measures vtc only, all measures every tool), calibration and versions.
set -euo pipefail
ROOT="${ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
BASE="${RUNNER_TEMP:-/tmp/orchestrator-bench}"
WORK="$BASE/work"
OUT="$BASE/out"
TOOLS="$BASE/tools"
REPS="${REPS:-3}"
BENCH_TOOLS="${BENCH_TOOLS:-vtc}"
mkdir -p "$WORK" "$OUT" "$TOOLS"
if [ -x "$TOOLS/shinsoku" ]; then
  export PATH="$TOOLS:$PATH"
fi

measure() {
  "$ROOT/bin/measure" --out "$RAW" --set "suite=$SUITE" --set "corpus=$CORPUS" --set "commit=$COMMIT" \
    --set "job=$(basename "$RAW" .jsonl)" "$@"
}

natives() {
  [ "$BENCH_TOOLS" = all ]
}

measured() {
  if natives; then
    printf '%s\n' "$@"
  else
    printf 'vtc\n'
  fi
}

rotate_measured() {
  local r="$1" items
  shift
  mapfile -t items < <(measured "$@")
  rotate "$r" "${items[@]}"
}

ref_or() {
  if natives; then
    printf '%s\n' "$2"
  else
    printf '%s\n' "$ROOT/baselines/refs/$1.ref.json"
  fi
}

# vxtest_on <dir>: puts the vxtest that bin/build-vxtest built on PATH, with <dir> as the user cache; nothing without one.
vxtest_on() {
  if [ -x "$TOOLS/vxtest/vxtest" ]; then
    mkdir -p "$1"
    export PATH="$TOOLS/vxtest:$PATH" XDG_CACHE_HOME="$1"
  fi
}

calibrate() {
  if [ -x "$TOOLS/calibrate" ]; then
    "$ROOT/bin/measure" --out "$RAW" --set kind=calibration --set "suite=$SUITE" --set "corpus=$CORPUS" \
      --set "job=$(basename "$RAW" .jsonl)" -- "$TOOLS/calibrate" > /dev/null || true
  fi
}

record_env() {
  local args=(
    --arg job "$(basename "$RAW" .jsonl)" --arg suite "$SUITE" --arg corpus "$CORPUS"
    --arg runner_image "${ImageOS:-unknown}/${ImageVersion:-unknown}"
    --arg vtc_sha "$(cat "$TOOLS/vtc.sha" 2> /dev/null || echo unknown)" --arg vtc_ref "${VTC_REF:-}"
    --arg vxtest_sha "$(cat "$TOOLS/vxtest.sha" 2> /dev/null || echo none)"
    --arg bench_commit "${GITHUB_SHA:-local}" --arg run_id "${GITHUB_RUN_ID:-local}"
  )
  local kv
  for kv in "$@"; do
    args+=(--arg "${kv%%=*}" "${kv#*=}")
  done
  jq -cn "${args[@]}" '$ARGS.named + {kind: "env"}' >> "$RAW"
}

baseline_step() {
  local workflow="$1" summary="${GITHUB_STEP_SUMMARY:-/dev/stdout}"
  shift
  if natives; then
    "$ROOT/bin/baseline" write --workflow "$workflow" --out "$ROOT/baselines-new" --keep "$ROOT/baselines/$workflow.json" "$OUT" || return 1
    {
      echo "### New baseline"
      echo
      echo "This run measured every tool on \`${GITHUB_REF_NAME:-local}\`. The artifact \`baselines-$workflow\` holds"
      echo "\`$workflow.json\` and \`refs/$workflow/\`: copy them into \`baselines/\` and commit, from a run on main only."
      echo
    } >> "$summary"
    if [ -f "$ROOT/baselines/$workflow.json" ]; then
      "$ROOT/bin/baseline" compare --workflow "$workflow" --baseline "$ROOT/baselines/$workflow.json" --markdown "$summary" "$@" || true
    fi
  else
    "$ROOT/bin/baseline" compare --workflow "$workflow" --baseline "$ROOT/baselines/$workflow.json" --markdown "$summary" --strict "$@"
  fi
}

parity() {
  "$ROOT/bin/parity" "$@" --record "$RAW" --set "suite=$SUITE" --set "corpus=$CORPUS"
}

profiling() {
  [ "${PROFILE:-off}" = on ]
}

# profiled <name> <command...>: with PROFILE=on, runs the command once more, unmeasured, and keeps in
# $OUT/profile/<name>/ vtc's CPU and allocation profiles (VTC_PPROF), its trace (VTC_TRACE; a build without it
# ignores the variable), every process it started (strace) and their summary, which also goes to the job summary.
profiled() {
  local name="$1" dir="$OUT/profile/$1"
  shift
  profiling || return 0
  mkdir -p "$dir/pprof"
  VTC_PPROF="$dir/pprof" VTC_TRACE="$dir/trace.jsonl" strace -f -q -ttt -s 256 --seccomp-bpf -e trace=execve -e signal=none \
    -o "$dir/strace.txt" "$@" > "$dir/stdout.txt" 2> "$dir/stderr.txt" || true
  "$ROOT/bin/spawns" "$dir/strace.txt" > "$dir/spawns.txt" || true
  local p
  for p in "$dir"/pprof/cpu-*.pprof; do
    [ -s "$p" ] && go tool pprof -top -nodecount=30 "$p" > "${p%.pprof}.top.txt" 2> /dev/null || true
  done
  {
    echo "#### profile $name"
    echo
    echo '```'
    cat "$dir/spawns.txt"
    echo '```'
  } >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
}

rotate() {
  local r="$1"
  shift
  local items=("$@") n="$#" k
  for ((k = 0; k < n; k++)); do
    printf '%s\n' "${items[$(((k + r) % n))]}"
  done
}

shards_of() {
  case "$1" in
    nsx-basic) echo 3 ;;
    *) echo 4 ;;
  esac
}
