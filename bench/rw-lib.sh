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
VTC_SELECT="${RW_VTC_SELECT:-off}"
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
      if [ -n "${RW_ONLY:-}" ]; then echo "vtc"; else echo "pw-changed vtc"; fi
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

# rw_chain <name> <sha>...: replays the trees of the commits (of their SUBTREE folder, when the corpus has one) as a
# linear chain of bench commits in $R and leaves their ids in CH (CH[0] is the root). The configuration files are
# ignored by git, so a change never contains them. A bench commit is a function of its tree and its parent alone (fixed
# identity and dates, and no chain name in the message), so chains that start at the same real commit share one root:
# a coverage map recorded on it is an ancestor of every commit the other chains reach, and git finds a merge base
# where separate roots left unrelated histories.
rw_replay() {
  local tree="$1" msg="$2"
  shift 2
  GIT_AUTHOR_NAME=bench GIT_AUTHOR_EMAIL=bench@invalid GIT_AUTHOR_DATE=2001-01-01T00:00:00Z \
    GIT_COMMITTER_NAME=bench GIT_COMMITTER_EMAIL=bench@invalid GIT_COMMITTER_DATE=2001-01-01T00:00:00Z \
    git -C "$R" commit-tree "$tree" -m "$msg" "$@"
}

rw_chain() {
  local prev="" id tree s
  shift
  CH=()
  for s in "$@"; do
    if [ -n "$(rw_var SUBTREE)" ]; then
      tree="$(git -C "$R" rev-parse "$s:$(rw_var SUBTREE)")"
    else
      tree="$(git -C "$R" rev-parse "$s^{tree}")"
    fi
    if [ -z "$prev" ]; then
      id="$(rw_replay "$tree" "replay root $s")"
    else
      id="$(rw_replay "$tree" "replay $s" -p "$prev")"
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
    mattermost)
      (cd "$R" && npm ci --no-audit --no-fund)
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
    mattermost) export TZ=Etc/UTC LC_ALL=en_US.UTF-8 LANG=en_US.UTF-8 NODE_OPTIONS=--max_old_space_size=5120 ;;
    lexical) export CI=true E2E_PORT=4000 E2E_BROWSER=chromium ;;
  esac
}

# rw_config: the files vtc reads, written next to the suite and ignored by git.
rw_config() {
  case "$RW_SUITE" in
    go) cp "$ROOT/corpora/go/shinsoku.yml" "$C/shinsoku.yml" ;;
    playwright)
      if [ "$VTC_SELECT" = playwright-coverage ]; then
        printf 'version: 1\ngates:\n  check:\n    trust: {agreements: 1}\n    steps:\n      - id: e2e\n        run: npx playwright test --project chromium\n        select: playwright-coverage\n        split: {by: playwright, shards: 1, args: ["--project", "chromium"]}\n' > "$C/shinsoku.yml"
      else
        printf 'version: 1\ngates:\n  check:\n    steps:\n      - id: e2e\n        run: npx playwright test --project chromium\n        split: {by: playwright, shards: 4, args: ["--project", "chromium"]}\n' > "$C/shinsoku.yml"
      fi
      ;;
  esac
}

jest_config_args() {
  case "$RW_CORPUS" in
    medusa) echo "--testPathPatterns=src --testPathIgnorePatterns=/integration-tests/" ;;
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
      if [ "$RW_SUITE" = playwright ] && [ "$VTC_SELECT" = playwright-coverage ]; then echo "$C/.shinsoku/playwright-coverage" "$C/.shinsoku/shadow"; fi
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
  rm -rf "$C/.shinsoku"
  for d in $(cache_dirs "$tool"); do
    rm -rf "$d"
    mkdir -p "$(dirname "$d")"
    cp -a "$WORK/saved-$tool-$tag/$(slot "$d")" "$d"
  done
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
      if [ "$VTC_SELECT" = playwright-coverage ]; then
        rm -rf .shinsoku/runs
        local rc=0
        "${m[@]}" shinsoku run --gate check --affected --base "$base" --force-selection --ui stream 2>&1 | tee "$out.run.txt" || rc=$?
        cp .shinsoku/runs/*/steps/'e2e#01.json' "$out.vtc.json" 2> /dev/null || true
        if [ ! -s "$out.vtc.json" ]; then
          echo "::warning::vtc left no report for $out (run exit $rc or nothing ran)"
        fi
        mkdir -p "$out.cov"
        cp -a .shinsoku/playwright-coverage/. "$out.cov/" 2> /dev/null || true
        return 0
      fi
      rm -rf .shinsoku/rw
      local rc=0
      "${m[@]}" sh -c "shinsoku playwright plan e2e --shards 1 --since '$base' > '$out.plan.txt' 2>&1; cat '$out.plan.txt'; shinsoku playwright test --shard 0 --cache --out .shinsoku/rw" || rc=$?
      mkdir -p "$out.cov"
      cp -a .shinsoku/playwright-coverage/. "$out.cov/" 2> /dev/null || true
      cp -a .shinsoku/rw/*.cov "$out.cov/" 2> /dev/null || true
      if [ "$rc" -ne 0 ] && [ ! -s .shinsoku/rw/report.json ]; then
        echo "::error::vtc exited $rc and left no report for $out, so the parity below compares nothing"
        fail=1
      fi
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

# rw_check <kind> <scenario> <tool label> <rep> <plain files> <tool files>: every failure of the plain reference must
# also fail under the tool; also records how many test runs each side holds, so a run that selected nothing shows.
rw_check() {
  local kind="$1" sc="$2" label="$3" rep="$4" out status=0 nums refn gotn
  out="$(parity "$kind" --root "$C" --failing-only --ref "$5" --got "$6" \
    --set "scenario=$sc" --set "tool=$label" --set "rep=$rep" 2>&1)" || status=$?
  printf '%s\n' "$out"
  nums="$(sed -n -E 's/.* ([0-9]+) reference runs, ([0-9]+) orchestrated.*/\1 \2/p' <<< "$out" | head -n 1)"
  if [ -n "$nums" ]; then
    read -r refn gotn <<< "$nums"
    jq -cn --arg scenario "$sc" --arg tool "$label" --arg rep "$rep" --arg corpus "$CORPUS" --argjson plain "$refn" --argjson got "$gotn" \
      '{kind: "tests", scenario: $scenario, tool: $tool, rep: $rep, corpus: $corpus, plain_runs: $plain, tool_runs: $got}' >> "$RAW"
  fi
  if [ "$status" -ne 0 ]; then
    rw_parity_fail
  fi
}

# rw_parity <scenario> <rep> <out prefix>: the dev-loop checks of one scenario.
rw_parity() {
  local scenario="$1" rep="$2" pre="$3"
  case "$RW_SUITE" in
    go)
      rw_check go "$scenario" vtc "$rep" "$pre-go.json" "$pre-vtc.vtc/steps/*.json"
      ;;
    jest)
      rw_check jest "$scenario" vtc "$rep" "$pre-jest-changed.json" "$pre-vtc.vtc/*/report-*.json"
      if [ "$RW_CORPUS" = medusa ]; then
        rw_check jest "$scenario" "turbo --affected" "$rep" "$pre-jest-changed.json" "$pre-turbo-affected.turbo/*.json"
      fi
      ;;
    playwright)
      rw_check playwright "$scenario" vtc "$rep" "$pre-pw-changed.json" "$pre-vtc.vtc.json"
      ;;
  esac
}

# rw_probe: stops the job when this vtc build lacks a flag a scenario relies on, so a usage error never shows up as a
# fast run.
rw_probe() {
  local miss=() help
  case "$RW_SUITE" in
    go)
      help="$(shinsoku run --help 2>&1 || true)"
      grep -q -- --affected <<< "$help" || miss+=("run --affected")
      help="$(shinsoku plan --help 2>&1 || true)"
      grep -q -- --affected <<< "$help" || miss+=("plan --affected")
      ;;
    jest)
      help="$(shinsoku jest run --help 2>&1 || true)"
      grep -q -- --affected <<< "$help" || miss+=("jest run --affected")
      ;;
    playwright)
      help="$(shinsoku playwright plan --help 2>&1 || true)"
      grep -q -- --since <<< "$help" || miss+=("playwright plan --since")
      ;;
  esac
  if [ "${#miss[@]}" -gt 0 ]; then
    echo "::error::this vtc build lacks ${miss[*]}; pass a vtc_ref that has it" >&2
    exit 1
  fi
}
