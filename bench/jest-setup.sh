# shellcheck shell=bash
# Shared setup of the Jest jobs: the pinned corpus and its dependencies, outside any measurement.
# shellcheck source=bench/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
SUITE=jest CORPUS=mobx
C="$WORK/mobx"
COMMIT="$("$ROOT/bin/corpus" jest mobx "$C")"
cd "$C"
npm ci --ignore-scripts --no-audit --no-fund
