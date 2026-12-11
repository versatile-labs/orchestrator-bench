#!/usr/bin/env bash
# Usage: bench/go-changed-shard.sh <corpus> <shard 0..3>
# One CI shard of each change, fresh GOCACHE. The naive split runs every fourth package. vtc skips the
# shard when what it reads hashes the same as on the base (`shinsoku inputs --plan --shard --hash`, the
# key a CI cache of shard results would use), and runs `shinsoku test --shard` otherwise. With an
# affected plan (`plan --affected`), vtc always runs its shard and an empty one starts no go test.
# With DEPS_GOCACHE set (the deps_cache arm), vtc's GOCACHE starts from that restored cache of compiled
# dependencies instead of empty. go test stays cold, and with GOTEST_GOCACHE set a second go test arm
# ("go test (setup-go cache)") starts every repetition from a copy of that restored build cache, which
# holds what a run of go test on the base would have saved for actions/setup-go: compiled packages and
# the results of the tests that passed, and with GOTEST_GOMODCACHE its own module cache, read in place as
# setup-go's restore would leave it. Every repetition copies the build cache again, so none inherits another's.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"

# proof_built <rep> <shard> <id>: runs the shard once more, unmeasured, on an empty build cache under strace
# and fails when it ran go test: every shard must have run the plan's binaries. Corpus compiles are recorded only, since
# a test may build its own program (cobra's deadcode test runs go build).
proof_built() {
  local rep="$1" i="$2" id="$3" log mod compiled gotests
  log="$OUT/proof/strace-$CORPUS-$rep-$i.txt"
  mod="$(go list -m)"
  GOCACHE="$WORK/gocache-proof" strace -f -q -s 400 --seccomp-bpf -e trace=execve -e signal=none -o "$log" \
    shinsoku test --shard "$i" --out ".shinsoku/proof/$rep/$i" > /dev/null 2>&1 || true
  rm -rf "$WORK/gocache-proof"
  compiled="$(grep -cE "/compile\", \[.*\"-p\", \"$mod" "$log" || true)"
  gotests="$(grep -cE 'execve\("[^"]*/go", \["go", "test"' "$log" || true)"
  jq -cn --arg corpus "$CORPUS" --arg rep "$rep" --arg shard "$i" --argjson compiled "${compiled:-0}" --argjson gotest "${gotests:-0}" \
    '{kind: "proof", corpus: $corpus, rep: $rep, shard: $shard, corpus_compiles: $compiled, go_test_runs: $gotest}' >> "$RAW"
  if [ "${gotests:-0}" -ne 0 ]; then
    echo "shard $i of change $id did not run the plan's binaries: $gotests go test runs ($compiled corpus compiles)" >&2
    return 1
  fi
}
GATE="${VTC_GATE:-ci-changed}"
SUITE=go CORPUS="$1" I="$2"
RAW="$OUT/raw-go-changed-shard-$CORPUS-$I.jsonl"
mapfile -t ids < <(awk -v c="$CORPUS" '$1 == c { print $2 }' "$ROOT/corpora/go/changes.txt")
ids+=(fail)
record_env "go=$(go env GOVERSION)" "deps_cache=${DEPS_CACHE:-off}"
calibrate
r=0
for id in "${ids[@]}"; do
  if [ "$id" = fail ]; then rep=fail scenario=ci-k4-changed-injected-failure; else r=$((r + 1)) rep="$r" scenario=ci-k4-changed; fi
  C="$WORK/changed"
  P="$WORK/plan/chg-plan-$CORPUS/$id"
  base="$("$ROOT/bench/go-change-prep.sh" "$CORPUS" "$id" "$C")"
  COMMIT="$(git -C "$C" rev-parse HEAD)"
  git -C "$C" worktree add -q --detach "$WORK/base-$id" "$base"
  mkdir -p "$C/.shinsoku"
  cp "$P/plan.json" "$C/.shinsoku/plan.json"
  if [ "${BUILD:-off}" = on ]; then cp -a "$WORK/build/rep-$rep" "$C/.shinsoku/build"; fi
  hp=affected
  if [ ! -f "$P/affected" ]; then
    hp="$(cd "$WORK/base-$id" && GOCACHE="$WORK/gocache-hash" shinsoku inputs "$GATE" --plan "$C/.shinsoku/plan.json" --shard "$I" --hash || echo none)"
  fi
  pkgs=""
  if natives; then
    pkgs="$(awk -v i="$I" '(NR - 1) % 4 == i' "$P/naive.txt" | tr '\n' ' ')"
  fi
  cd "$C"
  for tool in $(rotate_measured "$r" go gocache vtc); do
    if [ "$tool" = gocache ] && [ -z "${GOTEST_GOCACHE:-}" ]; then continue; fi
    unset GOMODCACHE
    export GOCACHE="$WORK/gocache-$tool"
    rm -rf "$GOCACHE"
    if [ "$tool" = vtc ] && [ -n "${DEPS_GOCACHE:-}" ]; then
      cp -a "$DEPS_GOCACHE" "$GOCACHE"
    fi
    if [ "$tool" = gocache ]; then
      mkdir -p "$GOCACHE"
      cp -a "$GOTEST_GOCACHE/." "$GOCACHE/"
      export GOMODCACHE="$GOTEST_GOMODCACHE"
    fi
    case "$tool" in
      go)
        measure --set "scenario=$scenario" --set "tool=go test" --set "rep=$rep" --set phase=run --set "shard=$I" --set "change=$id" -- \
          sh -c "if [ -n '$pkgs' ]; then go test -json $pkgs; fi > '$OUT/chgk-go-$CORPUS-$rep-$I.json'" || true
        ;;
      gocache)
        measure --set "scenario=$scenario" --set "tool=go test (setup-go cache)" --set "rep=$rep" --set phase=run --set "shard=$I" --set "change=$id" -- \
          sh -c "if [ -n '$pkgs' ]; then go test -json $pkgs; fi > '$OUT/chgk-gocache-$CORPUS-$rep-$I.json'" || true
        ;;
      vtc)
        measure --set "scenario=$scenario" --set tool=vtc --set "rep=$rep" --set phase=run --set "shard=$I" --set "change=$id" -- \
          sh -c "if [ '$hp' != affected ] && [ \"\$(shinsoku inputs $GATE --plan .shinsoku/plan.json --shard $I --hash)\" = '$hp' ]; then echo skipped > '$OUT/chgk-skip-$CORPUS-$rep-$I'; else shinsoku test --shard $I --out .shinsoku/shards/$rep/$I; fi" || true
        if [ "${BUILD:-off}" = on ]; then
          mkdir -p "$OUT/proof"
          proof_built "$rep" "$I" "$id" || exit 1
        fi
        if [ "$hp" = affected ] && ! grep -qs '"Action"' ".shinsoku/shards/$rep/$I/test.json"; then
          echo empty > "$OUT/chgk-skip-$CORPUS-$rep-$I"
        fi
        if [ -f ".shinsoku/shards/$rep/$I/test.json" ]; then
          cp ".shinsoku/shards/$rep/$I/test.json" "$OUT/chgk-vtc-$CORPUS-$rep-$I.json"
        fi
        ;;
    esac
  done
  cd "$WORK"
done
