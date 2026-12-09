#!/usr/bin/env bash
# Usage: bench/go-change-prep.sh <corpus> <id> <dest>
# Builds the base and the change of one `changed` case at <dest> and prints the base commit.
# The base is the parent plus shinsoku.yml, so the configuration is never part of the change.
# <id> is a commit of the corpus, synth-<k> (an edit of one leaf and one core generated package)
# real-<k> (the same packages with their Base constant changed, so their code and every dependent's change),
# or fail (a failing test added to one package). Commits carry fixed dates, so every job builds
# the same hashes.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
corpus="$1" id="$2" dest="$3"
tools="${RUNNER_TEMP:-/tmp/orchestrator-bench}/tools"
export GIT_AUTHOR_DATE="2026-01-01T00:00:00Z" GIT_COMMITTER_DATE="2026-01-01T00:00:00Z"
export GIT_AUTHOR_NAME=bench GIT_AUTHOR_EMAIL=bench@example.invalid
export GIT_COMMITTER_NAME=bench GIT_COMMITTER_EMAIL=bench@example.invalid
rm -rf "$dest"
first_real() { awk -v c="$corpus" '$1 == c && $2 !~ /^synth-/ { print $2; exit }' "$here/corpora/go/changes.txt"; }

case "$corpus" in
  cobra | echo)
    # shellcheck source=/dev/null
    . "$here/corpora/go/corpora.env"
    upper="$(echo "$corpus" | tr '[:lower:]' '[:upper:]')"
    repo_var="${upper}_REPO"
    sha="$id"
    if [ "$id" = fail ]; then
      sha="$(first_real)"
    fi
    git init -q "$dest"
    git -C "$dest" fetch -q --depth 2 "${!repo_var}" "$sha"
    git -C "$dest" -c advice.detachedHead=false checkout -q "$sha^"
    ;;
  gen300 | realistic)
    mkdir -p "$dest"
    tar -xzf "$tools/$corpus.tgz" -C "$dest"
    ;;
esac

cp "$here/corpora/go/shinsoku.yml" "$dest/shinsoku.yml"
git -C "$dest" add shinsoku.yml
git -C "$dest" commit -q -m "bench configuration"
base="$(git -C "$dest" rev-parse HEAD)"

leaf_packages() {
  local p
  for p in "$dest"/p[0-9][0-9][0-9]; do
    p="$(basename "$p")"
    if ! grep -rqs --include='*.go' "gen300/$p\"" "$dest"; then
      echo "$p"
    fi
  done
}

case "$id" in
  fail)
    case "$corpus" in
      cobra) pkg=doc name=doc ;;
      echo) pkg=middleware name=middleware ;;
      *) mapfile -t leaves < <(leaf_packages); pkg="${leaves[0]}" name="$pkg" ;;
    esac
    printf 'package %s\n\nimport "testing"\n\nfunc TestBenchInjectedFailure(t *testing.T) {\n\tt.Fatal("injected by orchestrator-bench")\n}\n' "$name" > "$dest/$pkg/zz_bench_injected_test.go"
    git -C "$dest" add -A
    git -C "$dest" commit -q -m "inject a failing test"
    ;;
  synth-*)
    k="${id#synth-}"
    mapfile -t leaves < <(leaf_packages)
    leaf="${leaves[$((k - 1))]}"
    core="$(printf 'p%03d' "$((k - 1))")"
    for p in "$leaf" "$core"; do
      sed -i "s/^\treturn Base/\treturn 0*$k + Base/" "$dest/$p/$p.go"
    done
    git -C "$dest" add -A
    git -C "$dest" commit -q -m "edit $leaf and $core"
    ;;
  real-*)
    k="${id#real-}"
    mapfile -t leaves < <(leaf_packages)
    leaf="${leaves[$((k - 1))]}"
    core="$(printf 'p%03d' "$((k - 1))")"
    for p in "$leaf" "$core"; do
      sed -i "s/^const Base = \([0-9]*\)$/const Base = \1 + $k/" "$dest/$p/$p.go"
    done
    git -C "$dest" add -A
    git -C "$dest" commit -q -m "change the constant of $leaf and $core"
    ;;
  *)
    git -C "$dest" cherry-pick --allow-empty -x "$id" > /dev/null
    ;;
esac
(cd "$dest" && go mod download) > /dev/null 2>&1 || true
echo "$base"
