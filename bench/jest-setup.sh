# shellcheck shell=bash
# Shared setup of the Jest jobs: the corpus named by $1 and its dependencies, outside any measurement.
# shellcheck source=bench/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
SUITE=jest CORPUS="$1"
C="$WORK/$CORPUS"
COMMIT="$("$ROOT/bin/corpus" jest "$CORPUS" "$C")"
cd "$C"
npm ci --ignore-scripts --no-audit --no-fund
