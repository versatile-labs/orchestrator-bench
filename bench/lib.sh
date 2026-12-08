# shellcheck shell=bash
# Shared setup of the bench scripts: folders, the measure wrapper and the repetition order.
set -euo pipefail
ROOT="${ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
BASE="${RUNNER_TEMP:-/tmp/orchestrator-bench}"
WORK="$BASE/work"
OUT="$BASE/out"
TOOLS="$BASE/tools"
REPS="${REPS:-5}"
mkdir -p "$WORK" "$OUT" "$TOOLS"
if [ -x "$TOOLS/shinsoku" ]; then
  export PATH="$TOOLS:$PATH"
fi

measure() {
  "$ROOT/bin/measure" --out "$RAW" --set "suite=$SUITE" --set "corpus=$CORPUS" --set "commit=$COMMIT" "$@"
}

parity() {
  "$ROOT/bin/parity" "$@" --record "$RAW" --set "suite=$SUITE" --set "corpus=$CORPUS"
}

# traced <name>: the words that run the next command with VTC_TRACE set to $OUT/trace/<name>.jsonl.
# A vtc build without the trace ignores the variable, so every ref can be measured with it.
traced() {
  mkdir -p "$OUT/trace"
  printf '%s\n' env "VTC_TRACE=$OUT/trace/$1.jsonl"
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
