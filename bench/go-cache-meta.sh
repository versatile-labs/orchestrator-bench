#!/usr/bin/env bash
# Usage: bench/go-cache-meta.sh <corpus> <prepared corpus dir>
# Prints, for $GITHUB_OUTPUT, the key and the paths of the cache that actions/setup-go would keep for the corpus:
# the Go build cache and the module cache, each in its own folder under the runner's temp so it never meets
# the ones vtc's deps-cache restores (the go test arm pays for its modules as setup-go's restore does), keyed by
# the runner OS, the Go version and the content of go.sum (go.mod where the corpus has no go.sum, as
# setup-go would find no dependency file).
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
corpus="$1" dir="$2"
file="$dir/go.sum"
[ -f "$file" ] || file="$dir/go.mod"
{
  echo "key=gotest-cache-v2-$corpus-${RUNNER_OS:-local}-$(go env GOVERSION)-$(sha256sum < "$file" | cut -c1-16)"
  echo "paths<<EOF"
  echo "$BASE/gotest-gocache"
  echo "$BASE/gotest-gomodcache"
  echo "EOF"
}
