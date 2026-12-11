#!/usr/bin/env bash
# Usage: bench/clock.sh start <name>
#        bench/clock.sh stop <name> <phase> <tool> <corpus> <raw file name> <job name> [shard]
# CLOCK_DIV divides the span when it covers several repetitions' work (the build artifacts: one per change).
# Times a CI step that no command wraps, such as the deps job or a cache restore. `stop` appends one
# measurement line per repetition of ci-k4-changed to the raw file: the wall time between the two calls
# and the busy CPU time of the whole machine over the same span (/proc/stat, so the runner's own
# background work is included). A phase that every repetition shares is recorded once per repetition,
# so bin/summarize charges it to each one. The job name is the job whose calibration normalises it.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
SUITE=go

busy_cpu() {
  awk '/^cpu / { print $2 + $3 + $4 + $7 + $8 + $9 }' /proc/stat
}

case "${1:?start or stop}" in
  start)
    date +%s.%N > "$BASE/clock-$2"
    busy_cpu > "$BASE/clock-$2.cpu"
    ;;
  stop)
    name="$2" phase="$3" tool="$4" CORPUS="$5" RAW="$OUT/$6" job="$7" shard="${8:-}"
    end="$(date +%s.%N)"
    cpu_end="$(busy_cpu)"
    div="${CLOCK_DIV:-1}"
    wall="$(awk -v a="$(cat "$BASE/clock-$name")" -v b="$end" -v d="$div" 'BEGIN { printf "%.3f", (b - a) / d }')"
    cpu="$(awk -v a="$(cat "$BASE/clock-$name.cpu")" -v b="$cpu_end" -v hz="$(getconf CLK_TCK)" -v d="$div" 'BEGIN { printf "%.3f", (b - a) / hz / d }')"
    n="$(awk -v c="$CORPUS" '$1 == c' "$ROOT/corpora/go/changes.txt" | wc -l)"
    for rep in $(seq 1 "$n"); do
      jq -cn --arg tool "$tool" --arg corpus "$CORPUS" --arg phase "$phase" --arg rep "$rep" --arg job "${job%.jsonl}" \
        --arg shard "$shard" --arg run_id "${GITHUB_RUN_ID:-local}" --argjson wall "$wall" --argjson cpu "$cpu" \
        '{suite: "go", corpus: $corpus, commit: "", job: $job, tool: $tool, scenario: "ci-k4-changed", rep: $rep, phase: $phase,
          wall_s: $wall, cpu_s: $cpu, rss_mb: 0, pss_mb: 0, exit: 0, method: "clock", run_id: $run_id} + (if $shard == "" then {} else {shard: $shard} end)' >> "$RAW"
    done
    if [ "$phase" = deps ] && ! jq -e 'select(.kind == "calibration")' "$RAW" > /dev/null 2>&1; then
      record_env "go=$(go env GOVERSION)"
      calibrate
    fi
    ;;
esac
