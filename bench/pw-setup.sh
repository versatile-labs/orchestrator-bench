# shellcheck shell=bash
# Shared setup of the Playwright jobs for the corpus named by $1, outside any measurement.
# realistic: our generated suite, four shards. nsx-basic: examples/basic of NSXBet/test-orchestrator
# at a pinned commit, cloned at run time and run as-is, three shards as its README plans.
# sveltekit and astro: real products' e2e suites at a pinned commit (corpora/playwright/corpora.env),
# installed and built as their own CI does; corpora/playwright/shims/ renames their one Chromium project
# to chromium, drops the Chrome channel for the bundled Chromium and, for sveltekit, keeps the JS project
# of test/playwright at the four workers its CI uses, with the app's own setup.js before every run.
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
  sveltekit | astro)
    # shellcheck source=/dev/null
    . "$ROOT/corpora/playwright/corpora.env"
    upper="$(echo "$CORPUS" | tr '[:lower:]' '[:upper:]')"
    repo_var="${upper}_REPO" ref_var="${upper}_REF" pnpm_var="${upper}_PNPM" dir_var="${upper}_DIR"
    R="$WORK/$CORPUS"
    C="$R/${!dir_var}"
    COMMIT="${!ref_var}"
    if [ ! -x "$WORK/pnpm/node_modules/.bin/pnpm" ] || [ "$(cat "$WORK/pnpm/version" 2> /dev/null)" != "${!pnpm_var}" ]; then
      rm -rf "$WORK/pnpm"
      npm install --prefix "$WORK/pnpm" --no-audit --no-fund "pnpm@${!pnpm_var}"
      echo "${!pnpm_var}" > "$WORK/pnpm/version"
    fi
    export PATH="$WORK/pnpm/node_modules/.bin:$R/node_modules/.bin:$PATH"
    if [ ! -d "$R/.git" ]; then
      git init -q "$R"
      git -C "$R" fetch -q --depth 1 "${!repo_var}" "${!ref_var}"
      git -C "$R" -c advice.detachedHead=false checkout -q FETCH_HEAD
      mv "$C/playwright.config.js" "$C/playwright.upstream.config.js"
      cp "$ROOT/corpora/playwright/shims/$CORPUS.config.js" "$C/playwright.config.js"
      (cd "$R" && pnpm install --frozen-lockfile)
      case "$CORPUS" in
        sveltekit)
          (cd "$R" && pnpm run sync-all)
          mkdir -p "$C/node_modules/@playwright"
          ln -sfn "$R/node_modules/@playwright/test" "$C/node_modules/@playwright/test"
          cp "$ROOT/corpora/playwright/shims/sveltekit.setup.js" "$C/bench.setup.js"
          (cd "$C" && node test/playwright/setup.js)
          ;;
        astro)
          (cd "$R" && pnpm run build)
          ;;
      esac
    fi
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
