# shellcheck shell=bash
# Shared setup of the Jest jobs: the corpus named by $1 and its dependencies, outside any measurement.
# NSXBet's jest-orchestrator is installed only when every tool is measured (BENCH_TOOLS=all).
# shellcheck source=bench/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
SUITE=jest CORPUS="$1"
C="$WORK/$CORPUS"
COMMIT="$("$ROOT/bin/corpus" jest "$CORPUS" "$C")"
if natives; then
  (cd "$ROOT/tools/nsx-jest" && npm ci --ignore-scripts --no-audit --no-fund)
fi
NSXJ="$ROOT/tools/nsx-jest/node_modules/.bin/jest-orchestrator"
export NSXJ
cd "$C"
npm ci --ignore-scripts --no-audit --no-fund
if [ "$CORPUS" = mobx ]; then
  npm run build --workspaces --if-present > "$WORK/build.log" 2>&1 || tail -20 "$WORK/build.log"
fi

jest_env() {
  record_env "node=$(node --version)" "jest=$(jq -r .version node_modules/jest/package.json)" \
    "peer=$(jq -r '.packages["node_modules/@nsxbet/jest-orchestrator"].version' "$ROOT/tools/nsx-jest/package-lock.json")"
  calibrate
}
