# shellcheck shell=bash
# What each playwright-affected change reaches (bench/pw-affected-prep.sh): its spec files and its Nx test projects,
# and the check that a tool ran exactly those spec files.

# suffix <id>: the scenario suffix of a change.
suffix() {
  case "$1" in
    src) echo "" ;;
    fixture) echo -fixture ;;
    fail) echo -injected-failure ;;
  esac
}

expected_files() {
  case "$1" in
    src) printf '%s\n' p2/import.spec.ts p3/profile.spec.ts p3/reports.spec.ts ;;
    fixture) printf '%s\n' p5/todo-basic.spec.ts p5/todo-filters.spec.ts ;;
    fail) printf '%s\n' p4/zz-injected.spec.ts ;;
  esac
}

expected_projects() {
  case "$1" in
    src) printf '%s\n' p2 p3 ;;
    fixture) printf '%s\n' p5 ;;
    fail) printf '%s\n' p4 ;;
  esac
}

# reach <id> <tool> <playwright json...>: fails unless the reports ran exactly the spec files change <id> reaches,
# so a tool that misses the change cannot pass by running nothing.
reach() {
  local id="$1" tool="$2" got want f files=()
  shift 2
  for f in "$@"; do
    if [ -s "$f" ]; then files+=("$f"); fi
  done
  got=""
  if [ "${#files[@]}" -gt 0 ]; then
    got="$(jq -r '.. | objects | select(has("specs")) | .specs[] | select(((([.tests[]?.results | length] | add) // 0) > 0)) | .file' "${files[@]}" | sed 's#^tests/##' | sort -u)"
  fi
  want="$(expected_files "$id" | sort)"
  if [ "$got" != "$want" ]; then
    echo "::error::$tool ran [$(echo "$got" | tr '\n' ' ')] for change $id, want [$(echo "$want" | tr '\n' ' ')]" >&2
    return 1
  fi
}
