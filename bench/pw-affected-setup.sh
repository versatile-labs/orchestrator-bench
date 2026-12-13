# shellcheck shell=bash
# Shared setup of the playwright-affected jobs, outside any measurement: the corpus packages (NSXBet's
# playwright-orchestrator among them), Chromium and, with BENCH_TOOLS=all, Nx (NX_VERSION, exact, installed in the
# workspace), which runs NSXBet's orchestrator per project as `nx affected` targets with its local cache on
# (bench/nsx-pw-target.sh). vtc plans with `playwright plan --since <base>` and runs with `playwright test --cache`.
# shellcheck source=bench/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
SUITE=playwright CORPUS=realistic
C="$WORK/$CORPUS"
STORE="${XDG_CACHE_HOME:-$HOME/.cache}/shinsoku/results"
NX_VERSION="${NX_VERSION:-24.1.1}"
NSX="$C/node_modules/.bin/playwright-orchestrator"
export NX_CACHE_DIRECTORY="$C/.nx/cache" NX_WORKSPACE_DATA_DIRECTORY="$C/.nx/workspace-data"
export NX_DAEMON=false NX_NO_CLOUD=true NX_TUI=false BENCH_ROOT="$ROOT" NSX STORE NX_VERSION
# shellcheck source=bench/pw-affected-reach.sh
. "$ROOT/bench/pw-affected-reach.sh"

# use_change <id>: builds change <id> at $C with the dependencies of the first install, sets BASE_REV and COMMIT
# and enters $C on the change.
use_change() {
  BASE_REV="$("$ROOT/bench/pw-affected-prep.sh" "$1" "$C")"
  COMMIT="$(git -C "$C" rev-parse HEAD)"
  if [ ! -d "$WORK/node_modules" ]; then
    (
      cd "$C"
      npm ci --no-audit --no-fund
      if natives; then
        npm install --no-save --ignore-scripts --no-audit --no-fund "nx@$NX_VERSION"
      fi
      git checkout -q -- .
      npx playwright install --with-deps chromium
    )
    cp -a "$C/node_modules" "$WORK/node_modules"
  fi
  rm -rf "$C/node_modules"
  cp -a "$WORK/node_modules" "$C/node_modules"
  cd "$C"
}

# nx_reach <id>: fails unless `nx affected` selects exactly the test projects change <id> reaches.
nx_reach() {
  local got want
  got="$(npx nx show projects --affected --base="$BASE_REV" --head=HEAD --withTarget test | sort)"
  want="$(expected_projects "$1" | sort)"
  echo "nx affected projects for change $1: $(echo "$got" | tr '\n' ' ')" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
  if [ "$got" != "$want" ]; then
    echo "::error::nx affected selected [$(echo "$got" | tr '\n' ' ')] for change $1, want [$(echo "$want" | tr '\n' ' ')]" >&2
    return 1
  fi
}

# fill_base [nx target]: the previous CI run of the base, restored later as a CI cache would: vtc runs every spec
# file with --cache, filling its result store and recording its timings ($WORK/pw-times.json), and, with
# BENCH_TOOLS=all, Nx runs the target on every project, filling its cache. The base is the same for every change.
fill_base() {
  git -c advice.detachedHead=false checkout -q "$BASE_REV"
  rm -rf "$STORE" .shinsoku .nx test-results tests/*/.nsx tests/*/.nxplain
  shinsoku playwright plan e2e --shards 1 --level file > /dev/null 2>&1 || true
  shinsoku playwright test --shard 0 --cache --out .shinsoku/fill > /dev/null 2>&1 || true
  shinsoku playwright times merge .shinsoku/fill --out "$WORK/pw-times.json" || true
  if natives && [ -n "${1:-}" ]; then
    npx nx run-many -t "$1" --outputStyle=static > /dev/null 2>&1 || true
    npx nx run-many -t plain --outputStyle=static > /dev/null 2>&1 || true
  fi
  mkdir -p "$STORE" .nx
  rm -rf "$WORK/store-base" "$WORK/nx-base"
  cp -a "$STORE" "$WORK/store-base"
  cp -a .nx "$WORK/nx-base"
  echo "base fill: vtc result store $(find "$STORE" -type f | wc -l) entries, nx cache $(find .nx -type f | wc -l) files" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
  rm -rf .shinsoku test-results tests/*/.nsx tests/*/.nxplain
  git -c advice.detachedHead=false checkout -q "$COMMIT"
}

# reset <cold|warm>: cold is a fresh runner (no vtc store, no Nx cache); warm restores both from the base fill. vtc's
# timings from the base run stay in place either way, as the previous CI run's would.
reset() {
  rm -rf "$STORE" .shinsoku .nx test-results tests/*/.nsx tests/*/.nxplain
  mkdir -p .shinsoku
  cp "$WORK/pw-times.json" .shinsoku/playwright-times.json 2> /dev/null || true
  if [ "$1" = warm ]; then
    mkdir -p "$(dirname "$STORE")"
    cp -a "$WORK/store-base" "$STORE"
    cp -a "$WORK/nx-base" .nx
  fi
}

# nsx_reports <dest prefix>: copies the reports the Nx targets left, one file per project and shard.
nsx_reports() {
  local f p
  for f in tests/*/.nsx/report-*.json; do
    [ -f "$f" ] || continue
    p="$(basename "$(dirname "$(dirname "$f")")")"
    cp "$f" "$1-$p-$(basename "$f")"
  done
}

# plain_reports <dest prefix>: copies the report each project's plain Nx target left.
plain_reports() {
  local f p
  for f in tests/*/.nxplain/report.json; do
    [ -f "$f" ] || continue
    p="$(basename "$(dirname "$(dirname "$f")")")"
    cp "$f" "$1-$p-report.json"
  done
}

pw_affected_env() {
  local nx=none
  if [ -f node_modules/nx/package.json ]; then nx="$(jq -r .version node_modules/nx/package.json)"; fi
  record_env "node=$(node --version)" "playwright=$(jq -r .version node_modules/@playwright/test/package.json)" \
    "peer=$(jq -r '.packages["node_modules/@nsxbet/playwright-orchestrator"].version' "$ROOT/corpora/playwright/package-lock.json")" \
    "nx=$nx"
  calibrate
}
