# shellcheck shell=bash
# Shared setup of the playwright-changed jobs, outside any measurement: the corpus packages, the
# change repository at $C (HEAD on the change, $BASE_REV its base) and Chromium.
# shellcheck source=bench/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
SUITE=playwright CORPUS=realistic K=4 SCEN=ci-k4-changed
(cd "$ROOT/corpora/playwright" && npm ci --no-audit --no-fund)
NSX="$ROOT/corpora/playwright/node_modules/.bin/playwright-orchestrator"
C="$WORK/changed"
BASE_REV="$("$ROOT/bench/pw-change-prep.sh" "$C")"
COMMIT="$(git -C "$C" rev-parse HEAD)"
export NSX C BASE_REV COMMIT K SCEN
cd "$C"
npx playwright install --with-deps chromium

pw_env() {
  record_env "node=$(node --version)" "playwright=$(jq -r .version node_modules/@playwright/test/package.json)" \
    "peer=$(jq -r '.packages["node_modules/@nsxbet/playwright-orchestrator"].version' "$ROOT/corpora/playwright/package-lock.json")"
  calibrate
}
