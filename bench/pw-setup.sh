# shellcheck shell=bash
# Shared setup of the Playwright jobs for the corpus named by $1, outside any measurement.
# realistic: our generated suite, four shards. nsx-basic: examples/basic of NSXBet/test-orchestrator
# at a pinned commit, cloned at run time and run as-is, three shards as its README plans.
# shellcheck source=bench/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
SUITE=playwright CORPUS="$1"
(cd "$ROOT/corpora/playwright" && npm ci --no-audit --no-fund)
NSX="$ROOT/corpora/playwright/node_modules/.bin/playwright-orchestrator"
K="$(shards_of "$CORPUS")"
SCEN="ci-k$K"
export NSX SCEN K
case "$CORPUS" in
  realistic)
    C="$ROOT/corpora/playwright"
    COMMIT="$(git -C "$ROOT" rev-parse HEAD)"
    ;;
  nsx-basic)
    # shellcheck source=/dev/null
    . "$ROOT/corpora/playwright/peer.env"
    if [ ! -d "$WORK/nsx/.git" ]; then
      git init -q "$WORK/nsx"
      git -C "$WORK/nsx" fetch -q --depth 1 "$NSX_REPO" "$NSX_REF"
      git -C "$WORK/nsx" -c advice.detachedHead=false checkout -q FETCH_HEAD
    fi
    C="$WORK/nsx/examples/basic"
    COMMIT="$NSX_REF"
    (cd "$C" && npm ci --no-audit --no-fund)
    printf 'version: 1\ngates:\n  check:\n    steps:\n      - id: e2e\n        run: npx playwright test\n        split: {by: playwright, shards: %s, args: []}\n' "$K" > "$C/shinsoku.yml"
    ;;
  *)
    echo "unknown corpus $CORPUS" >&2
    exit 2
    ;;
esac
cd "$C"
npx playwright install --with-deps chromium

pw_env() {
  record_env "node=$(node --version)" "playwright=$(jq -r .version node_modules/@playwright/test/package.json)" \
    "peer=$(jq -r '.packages["node_modules/@nsxbet/playwright-orchestrator"].version' "$ROOT/corpora/playwright/package-lock.json")"
  calibrate
}

pw_json() {
  local out="$1"
  shift
  PLAYWRIGHT_JSON_OUTPUT_FILE="$out" npx playwright test --reporter=json "$@"
}
