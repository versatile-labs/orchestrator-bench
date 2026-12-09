# shellcheck shell=bash
# What each jest-affected change reaches (bench/jest-affected-prep.sh): its test files and its Nx test projects, and
# the check that a tool ran exactly those files.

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
    src) printf '%s\n' packages/t2/m001.test.js packages/t3/m002.test.js packages/t2/m006.test.js ;;
    fixture) printf '%s\n' packages/t1/m000.test.js packages/t1/m005.test.js ;;
    fail) printf '%s\n' packages/t4/zz_injected.test.js ;;
  esac
}

expected_projects() {
  case "$1" in
    src) printf '%s\n' t2 t3 ;;
    fixture) printf '%s\n' t1 ;;
    fail) printf '%s\n' t4 ;;
  esac
}

# reach <id> <tool> <jest json...>: fails unless the reports ran exactly the test files change <id> reaches, so a
# tool that misses the change cannot pass by running nothing.
reach() {
  local id="$1" tool="$2" got want f files=()
  shift 2
  for f in "$@"; do
    if [ -s "$f" ]; then files+=("$f"); fi
  done
  got=""
  if [ "${#files[@]}" -gt 0 ]; then
    got="$(jq -r '.testResults[].name' "${files[@]}" | sed 's#^.*/packages/#packages/#' | sort -u)"
  fi
  want="$(expected_files "$id" | sort)"
  if [ "$got" != "$want" ]; then
    echo "::error::$tool ran [$(echo "$got" | tr '\n' ' ')] for change $id, want [$(echo "$want" | tr '\n' ' ')]" >&2
    return 1
  fi
}
