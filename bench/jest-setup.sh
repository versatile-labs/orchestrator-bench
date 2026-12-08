# shellcheck shell=bash
# Shared setup of the Jest jobs: the corpus named by $1 and its dependencies, outside any measurement.
# react and reactnative install with Yarn classic and the build steps their own CI runs before Jest.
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
# shellcheck source=/dev/null
. "$ROOT/corpora/jest/corpora.env"
yarn1() {
  npx --yes "yarn@$YARN_CLASSIC" --non-interactive "$@"
}
case "$CORPUS" in
  react)
    yarn1 install --frozen-lockfile
    yarn1 --cwd compiler install --frozen-lockfile
    ;;
  reactnative)
    yarn1 install --frozen-lockfile
    yarn1 --cwd ./packages/react-native-codegen run build
    yarn1 --cwd ./private/react-native-codegen-typescript-test run build
    ;;
  *)
    npm ci --ignore-scripts --no-audit --no-fund
    ;;
esac
if [ "$CORPUS" = mobx ]; then
  npm run build --workspaces --if-present > "$WORK/build.log" 2>&1 || tail -20 "$WORK/build.log"
fi

jest_env() {
  record_env "node=$(node --version)" "jest=$(jq -r .version node_modules/jest/package.json)" \
    "peer=$(jq -r '.packages["node_modules/@nsxbet/jest-orchestrator"].version' "$ROOT/tools/nsx-jest/package-lock.json")"
  calibrate
}
