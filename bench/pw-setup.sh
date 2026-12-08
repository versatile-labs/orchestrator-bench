# shellcheck shell=bash
# Shared setup of the Playwright jobs: install the corpus and chromium, outside any measurement.
# shellcheck source=bench/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
SUITE=playwright CORPUS=generated
C="$ROOT/corpora/playwright"
COMMIT="$(git -C "$ROOT" rev-parse HEAD)"
cd "$C"
npm ci --no-audit --no-fund
npx playwright install --with-deps chromium

pw_json() {
  local out="$1"
  shift
  PLAYWRIGHT_JSON_OUTPUT_FILE="$out" npx playwright test --reporter=json "$@"
}
