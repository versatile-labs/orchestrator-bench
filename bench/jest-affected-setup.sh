# shellcheck shell=bash
# Shared setup of the jest-affected jobs, outside any measurement. With BENCH_TOOLS=all: NSXBet's jest-orchestrator
# and Nx (NX_VERSION, exact, installed in the workspace), which runs it per project as `nx affected` targets with its
# local cache on (bench/nsx-jest-target.sh). AFFECTED=yes when the vtc build offers `jest run --affected`; otherwise
# vtc runs the whole suite (replaying from its result store when the build has one) and its reach is not checked.
# shellcheck source=bench/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
SUITE=jest CORPUS=realistic
C="$WORK/$CORPUS"
STORE="${XDG_CACHE_HOME:-$HOME/.cache}/shinsoku/results"
NX_VERSION="${NX_VERSION:-24.1.1}"
export NX_CACHE_DIRECTORY="$C/.nx/cache" NX_WORKSPACE_DATA_DIRECTORY="$C/.nx/workspace-data"
export NX_DAEMON=false NX_NO_CLOUD=true NX_TUI=false BENCH_ROOT="$ROOT"
if natives; then
  (cd "$ROOT/tools/nsx-jest" && npm ci --ignore-scripts --no-audit --no-fund)
fi
NSXJ="$ROOT/tools/nsx-jest/node_modules/.bin/jest-orchestrator"
AFFECTED=no
if grep -q -- --affected <<< "$(shinsoku jest run --help 2>&1 || true)"; then
  AFFECTED=yes
fi
export NSXJ AFFECTED STORE NX_VERSION
# shellcheck source=bench/jest-affected-reach.sh
. "$ROOT/bench/jest-affected-reach.sh"

# use_change <id>: builds change <id> at $C with the dependencies of the first install, sets BASE_REV and COMMIT
# and enters $C on the change.
use_change() {
  BASE_REV="$("$ROOT/bench/jest-affected-prep.sh" "$1" "$C")"
  COMMIT="$(git -C "$C" rev-parse HEAD)"
  if [ ! -d "$WORK/node_modules" ]; then
    (
      cd "$C"
      npm ci --ignore-scripts --no-audit --no-fund
      if natives; then
        npm install --no-save --ignore-scripts --no-audit --no-fund "nx@$NX_VERSION"
      fi
      git checkout -q -- .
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

# fill_base [nx target]: the previous CI run of the base, restored later as a CI cache would: vtc fills its result
# store over the whole suite (its timings go to $WORK/jest-times.json) and, with BENCH_TOOLS=all, Nx runs the target
# on every project, filling its cache. Both fill Jest's transform cache (.jest-cache). Copies stay in $WORK; the base
# is the same for every change.
fill_base() {
  git -c advice.detachedHead=false checkout -q "$BASE_REV"
  rm -rf "$STORE" .shinsoku .nx .jest-cache packages/*/.nsx packages/*/.nxplain
  shinsoku jest run --shard 1/1 --out .shinsoku/fill > /dev/null 2>&1 || true
  shinsoku jest times merge .shinsoku/fill/* --out "$WORK/jest-times.json" || true
  if natives && [ -n "${1:-}" ]; then
    npx nx run-many -t "$1" --outputStyle=static > /dev/null 2>&1 || true
    npx nx run-many -t plain --outputStyle=static > /dev/null 2>&1 || true
  fi
  mkdir -p "$STORE" .nx .jest-cache
  rm -rf "$WORK/store-base" "$WORK/nx-base" "$WORK/jestcache-base"
  cp -a "$STORE" "$WORK/store-base"
  cp -a .nx "$WORK/nx-base"
  cp -a .jest-cache "$WORK/jestcache-base"
  echo "base fill: vtc result store $(find "$STORE" -type f | wc -l) entries, nx cache $(find .nx -type f | wc -l) files" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
  rm -rf .shinsoku packages/*/.nsx packages/*/.nxplain
  git -c advice.detachedHead=false checkout -q "$COMMIT"
}

# reset <cold|warm>: cold is a fresh runner (no vtc store, no Nx cache, no Jest cache); warm restores the three from
# the base fill.
reset() {
  rm -rf "$STORE" .shinsoku .nx .jest-cache packages/*/.nsx packages/*/.nxplain
  if [ "$1" = warm ]; then
    mkdir -p "$(dirname "$STORE")"
    cp -a "$WORK/store-base" "$STORE"
    cp -a "$WORK/nx-base" .nx
    cp -a "$WORK/jestcache-base" .jest-cache
  fi
}

# vtc_args <out> <i/n>: sets VTC to vtc's command for that shard of the change, affected when the build can.
vtc_args() {
  VTC=(shinsoku jest run --shard "$2" --out "$1")
  if [ "$AFFECTED" = yes ]; then
    VTC+=(--affected --base "$BASE_REV")
  fi
}

# nsx_reports <dest prefix>: copies the reports the Nx targets left, one file per project and shard.
nsx_reports() {
  local f p
  for f in packages/*/.nsx/report-*.json; do
    [ -f "$f" ] || continue
    p="$(basename "$(dirname "$(dirname "$f")")")"
    cp "$f" "$1-$p-$(basename "$f")"
  done
}

# plain_reports <dest prefix>: copies the report each project's plain Nx target left.
plain_reports() {
  local f p
  for f in packages/*/.nxplain/report.json; do
    [ -f "$f" ] || continue
    p="$(basename "$(dirname "$(dirname "$f")")")"
    cp "$f" "$1-$p-report.json"
  done
}

jest_affected_env() {
  local nx=none
  if [ -f node_modules/nx/package.json ]; then nx="$(jq -r .version node_modules/nx/package.json)"; fi
  record_env "node=$(node --version)" "jest=$(jq -r .version node_modules/jest/package.json)" \
    "peer=$(jq -r '.packages["node_modules/@nsxbet/jest-orchestrator"].version' "$ROOT/tools/nsx-jest/package-lock.json")" \
    "nx=$nx" "vtc_affected=$AFFECTED"
  echo "vtc jest run --affected: $AFFECTED (no: this vtc build runs the whole suite)" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
  calibrate
}
