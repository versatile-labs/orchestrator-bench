# shellcheck shell=bash
# Shared part of the realworld jobs: a corpus is a real product at a pinned commit (corpora/realworld/corpora.env),
# and its own history is replayed as a linear chain of bench commits, one real commit per step. Every tool starts each
# series from the caches it saved after one unmeasured run of the base, installs and builds happen outside any
# measurement, and every measured run is one `bin/measure` line with scenario, tool, rep and phase.
# shellcheck source=bench/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
RW_CORPUS="$1"
read -r RW_SUITE RW_PREFIX < <(awk -v c="$RW_CORPUS" '$1 == c { print $2, $3 }' "$ROOT/corpora/realworld/corpora.txt")
if [ -z "${RW_SUITE:-}" ]; then
  echo "unknown realworld corpus $RW_CORPUS" >&2
  exit 2
fi
# shellcheck source=/dev/null
. "$ROOT/corpora/realworld/corpora.env"
SUITE=realworld CORPUS="$RW_CORPUS"
R="$WORK/repo"
FULL="${RW_FULL:-off}"
STRICT="${RW_STRICT:-off}"
export GIT_AUTHOR_DATE="2026-01-01T00:00:00Z" GIT_COMMITTER_DATE="2026-01-01T00:00:00Z"
export GIT_AUTHOR_NAME=bench GIT_AUTHOR_EMAIL=bench@example.invalid
export GIT_COMMITTER_NAME=bench GIT_COMMITTER_EMAIL=bench@example.invalid

rw_var() {
  local v="${RW_PREFIX}_$1"
  printf '%s' "${!v}"
}

STORE="${XDG_CACHE_HOME:-$HOME/.cache}/shinsoku/results"
C="$R/$(rw_var DIR)"

# tools_of: the tools measured on this corpus; rotate_all turns their order every repetition.
tools_of() {
  case "$RW_SUITE" in
    go) echo "go vtc" ;;
    jest)
      if [ "$RW_CORPUS" = medusa ]; then echo "jest-changed turbo-affected vtc"; else echo "jest-changed vtc"; fi
      if [ "$FULL" = on ]; then echo "jest-full"; fi
      ;;
    playwright)
      echo "pw-changed vtc"
      if [ "$FULL" = on ]; then echo "pw-full"; fi
      ;;
  esac
}

rotate_all() {
  local r="$1" items
  mapfile -t items < <(tools_of | tr ' ' '\n' | grep .)
  rotate "$r" "${items[@]}"
}

tool_label() {
  case "$1" in
    go) echo "go test" ;;
    jest-changed) echo "jest --changedSince" ;;
    jest-full) echo "jest (full)" ;;
    turbo-affected) echo "turbo --affected" ;;
    pw-changed) echo "playwright --only-changed" ;;
    pw-full) echo "playwright (full)" ;;
    vtc) echo "vtc" ;;
  esac
}

# rw_chain <name> <sha>...: replays the trees of the commits as a linear chain of bench commits in $R and leaves
# their ids in CH (CH[0] is the root). The configuration files are ignored by git, so a change never contains them.
rw_chain() {
  local name="$1" prev="" id tree s
  shift
  CH=()
  for s in "$@"; do
    tree="$(git -C "$R" rev-parse "$s^{tree}")"
    if [ -z "$prev" ]; then
      id="$(git -C "$R" commit-tree "$tree" -m "replay $name root $s")"
    else
      id="$(git -C "$R" commit-tree "$tree" -p "$prev" -m "replay $name $s")"
    fi
    prev="$id"
    CH+=("$id")
  done
}

rw_goto() {
  git -C "$R" checkout -q -f --detach "$1"
}

rw_lock_changed() {
  local names
  names="$(git -C "$R" diff --name-only "$1" "$2")"
  grep -Eq '(^|/)(go\.mod|go\.sum|package\.json|package-lock\.json|yarn\.lock|pnpm-lock\.yaml)$' <<< "$names"
}

# rw_install: dependencies and builds of the checked-out commit, as the product's own CI does them; unmeasured.
rw_install() {
  case "$RW_CORPUS" in
    hugo | prometheus)
      (cd "$C" && go mod download)
      ;;
    medusa)
      (cd "$C" && corepack enable && yarn install --immutable && yarn build)
      ;;
    mattermost-redux)
      (cd "$R/webapp" && npm ci --no-audit --no-fund)
      ;;
    lexical)
      (cd "$C" && corepack enable && pnpm install --frozen-lockfile && pnpm exec playwright install --with-deps chromium)
      ;;
  esac
}

# rw_rebuild: what a developer runs again after switching commit; unmeasured, the same for every tool.
rw_rebuild() {
  case "$RW_CORPUS" in
    lexical) (cd "$C" && pnpm run prepare-ci) ;;
  esac
}

# rw_step <from> <to>: moves the checkout to <to>, reinstalling when the dependency files changed.
rw_step() {
  local from="$1" to="$2"
  rw_goto "$to"
  if rw_lock_changed "$from" "$to"; then
    rw_install
  fi
  rw_rebuild
}

rw_env() {
  case "$RW_SUITE" in
    go) record_env "go=$(go env GOVERSION)" ;;
    jest) record_env "node=$(node --version)" "jest=$(cd "$C" && node -p 'require("jest/package.json").version' 2> /dev/null || echo unknown)" ;;
    playwright) record_env "node=$(node --version)" "playwright=$(cd "$C" && node -p 'require("@playwright/test/package.json").version' 2> /dev/null || echo unknown)" ;;
  esac
  calibrate
}

rw_exports() {
  case "$RW_CORPUS" in
    hugo) unset CI ;;
    mattermost-redux) export TZ=Etc/UTC LC_ALL=en_US.UTF-8 LANG=en_US.UTF-8 NODE_OPTIONS=--max_old_space_size=5120 ;;
    lexical) export CI=true E2E_PORT=4000 E2E_BROWSER=chromium ;;
  esac
}

# rw_config: the files vtc reads, written next to the suite and ignored by git.
rw_config() {
  case "$RW_SUITE" in
    go) cp "$ROOT/corpora/go/shinsoku.yml" "$C/shinsoku.yml" ;;
    playwright)
      printf 'version: 1\ngates:\n  check:\n    steps:\n      - id: e2e\n        run: npx playwright test --project=chromium\n        split: {by: playwright, shards: 4, args: ["--project", "chromium"]}\n' > "$C/shinsoku.yml"
      ;;
  esac
}

jest_config_args() {
  case "$RW_CORPUS" in
    mattermost-redux) echo "-c jest.config.mattermost-redux.js" ;;
  esac
}

# Cache folders of each tool, saved after the base run and restored before every series.
cache_dirs() {
  case "$1" in
    go) echo "$WORK/gocache-go" ;;
    vtc)
      echo "$STORE"
      if [ "$RW_SUITE" = go ]; then echo "$WORK/gocache-vtc"; fi
      if [ "$RW_SUITE" = jest ]; then echo "$WORK/jestcache-vtc"; fi
      ;;
    jest-changed | jest-full) echo "$WORK/jestcache-jest" ;;
    turbo-affected) echo "$WORK/turbocache" "$WORK/jestcache-turbo" ;;
  esac
}

slot() {
  echo "$1" | tr '/' '_'
}

save_caches() {
  local tool="$1" tag="$2" d
  rm -rf "$WORK/saved-$tool-$tag"
  mkdir -p "$WORK/saved-$tool-$tag"
  for d in $(cache_dirs "$tool"); do
    mkdir -p "$d"
    cp -a "$d" "$WORK/saved-$tool-$tag/$(slot "$d")"
  done
}

restore_caches() {
  local tool="$1" tag="$2" d
  for d in $(cache_dirs "$tool"); do
    rm -rf "$d"
    mkdir -p "$(dirname "$d")"
    cp -a "$WORK/saved-$tool-$tag/$(slot "$d")" "$d"
  done
  rm -rf "$C/.shinsoku"
}

rw_keep_run() {
  local runs=(.shinsoku/runs/*/)
  rm -rf "$1.vtc"
  if [ -d "${runs[-1]}" ]; then cp -r "${runs[-1]}" "$1.vtc"; fi
}

# run_tool <tool> <base commit> <out prefix> [measure args...]: one run of the tool on the checked-out commit,
# selecting what changed since <base>. With no measure args the run is unmeasured (a cache fill).
run_tool() {
  local tool="$1" base="$2" out="$3" cfg n f
  shift 3
  local m=("$@")
  if [ "${#m[@]}" -eq 0 ]; then
    m=(env)
  else
    m=(measure "${m[@]}" --)
  fi
  read -r -a cfg <<< "$(jest_config_args)"
  cd "$C"
  case "$RW_SUITE/$tool" in
    go/go)
      "${m[@]}" env GOCACHE="$WORK/gocache-go" sh -c "go test -json ./... > '$out.json'" || true
      ;;
    go/vtc)
      "${m[@]}" env GOCACHE="$WORK/gocache-vtc" shinsoku run changed --affected --base "$base" --force-selection --ui stream || true
      rw_keep_run "$out"
      ;;
    jest/jest-changed)
      "${m[@]}" npx jest "${cfg[@]}" --cacheDirectory="$WORK/jestcache-jest" --changedSince="$base" --json --outputFile="$out.json" || true
      ;;
    jest/jest-full)
      "${m[@]}" npx jest "${cfg[@]}" --cacheDirectory="$WORK/jestcache-jest" --json --outputFile="$out.json" || true
      ;;
    jest/turbo-affected)
      find "$C/packages" -name '.bench-jest.json' -delete 2> /dev/null || true
      "${m[@]}" env TURBO_CACHE_DIR="$WORK/turbocache" TURBO_SCM_BASE="$base" TURBO_SCM_HEAD=HEAD \
        yarn turbo run test --affected --no-daemon --output-logs=errors-only -- --cacheDirectory="$WORK/jestcache-turbo" --json --outputFile=.bench-jest.json || true
      rm -rf "$out.turbo"
      mkdir -p "$out.turbo"
      n=0
      while IFS= read -r -d '' f; do
        n=$((n + 1))
        cp "$f" "$out.turbo/$n.json"
      done < <(find "$C/packages" -name '.bench-jest.json' -print0 2> /dev/null)
      ;;
    jest/vtc)
      rm -rf .shinsoku/rw
      "${m[@]}" shinsoku jest run --affected --base "$base" --shard 1/1 --out .shinsoku/rw -- "${cfg[@]}" --cacheDirectory="$WORK/jestcache-vtc" || true
      rm -rf "$out.vtc"
      mkdir -p "$out.vtc"
      cp -r .shinsoku/rw/. "$out.vtc/" 2> /dev/null || true
      ;;
    playwright/pw-changed)
      "${m[@]}" env PLAYWRIGHT_JSON_OUTPUT_FILE="$out.json" npx playwright test --project=chromium --only-changed="$base" --reporter=json || true
      ;;
    playwright/pw-full)
      "${m[@]}" env PLAYWRIGHT_JSON_OUTPUT_FILE="$out.json" npx playwright test --project=chromium --reporter=json || true
      ;;
    playwright/vtc)
      "${m[@]}" sh -c "shinsoku playwright plan e2e --shards 1 --since '$base' && shinsoku playwright test --shard 0 --cache --out .shinsoku/rw" || true
      cp .shinsoku/rw/report.json "$out.vtc.json" 2> /dev/null || true
      ;;
  esac
}

rw_parity_fail() {
  echo "::warning::parity DIFF in $RW_CORPUS (kept in the results; RW_STRICT=on fails the job)"
  if [ "$STRICT" = on ]; then
    # shellcheck disable=SC2034
    fail=1
  fi
}

# rw_parity <scenario> <rep> <out prefix>: every failure of the plain reference must also fail under vtc (and turbo).
rw_parity() {
  local scenario="$1" rep="$2" pre="$3"
  case "$RW_SUITE" in
    go)
      parity go --failing-only --ref "$pre-go.json" --got "$pre-vtc.vtc/steps/*.json" \
        --set "scenario=$scenario" --set tool=vtc --set "rep=$rep" || rw_parity_fail
      ;;
    jest)
      parity jest --root "$C" --failing-only --ref "$pre-jest-changed.json" --got "$pre-vtc.vtc/*/report-*.json" \
        --set "scenario=$scenario" --set tool=vtc --set "rep=$rep" || rw_parity_fail
      if [ "$RW_CORPUS" = medusa ]; then
        parity jest --root "$C" --failing-only --ref "$pre-jest-changed.json" --got "$pre-turbo-affected.turbo/*.json" \
          --set "scenario=$scenario" --set "tool=turbo --affected" --set "rep=$rep" || rw_parity_fail
      fi
      ;;
    playwright)
      parity playwright --failing-only --ref "$pre-pw-changed.json" --got "$pre-vtc.vtc.json" \
        --set "scenario=$scenario" --set tool=vtc --set "rep=$rep" || rw_parity_fail
      ;;
  esac
}
