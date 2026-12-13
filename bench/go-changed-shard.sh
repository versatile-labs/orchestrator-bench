#!/usr/bin/env bash
# Usage: bench/go-changed-shard.sh <corpus> <shard 0..3>
# One CI shard of each change, fresh GOCACHE. The naive split runs every fourth package. vtc skips the
# shard when what it reads hashes the same as on the base (`shinsoku inputs --plan --shard --hash`, the
# key a CI cache of shard results would use), and runs `shinsoku test --shard` otherwise. With an
# affected plan (`plan --affected`), vtc always runs its shard and an empty one starts no go test.
# With DEPS_GOCACHE set (the deps_cache arm), vtc's GOCACHE starts from that restored cache of compiled
# dependencies instead of empty. go test stays cold, and with GOTEST_GOCACHE set a second go test arm
# ("go test (setup-go cache)", and "vtc (restored cache)" from the same copy) starts every repetition from a copy of that restored build cache, which
# holds what a run of go test on the base would have saved for actions/setup-go: compiled packages and
# the results of the tests that passed, and with GOTEST_GOMODCACHE its own module cache, read in place as
# setup-go's restore would leave it. Every repetition copies the build cache again, so none inherits another's.
# shellcheck source=bench/lib.sh
. "$(dirname "$0")/lib.sh"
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
  hp=affected
  if [ ! -f "$P/affected" ]; then
    hp="$(cd "$WORK/base-$id" && GOCACHE="$WORK/gocache-hash" shinsoku inputs "$GATE" --plan "$C/.shinsoku/plan.json" --shard "$I" --hash || echo none)"
  fi
  pkgs=""
  if natives; then
    pkgs="$(awk -v i="$I" '(NR - 1) % 4 == i' "$P/naive.txt" | tr '\n' ' ')"
  fi
  cd "$C"
  for tool in $(rotate_measured "$r" go gocache vtc vtcr); do
    if { [ "$tool" = gocache ] || [ "$tool" = vtcr ]; } && [ -z "${GOTEST_GOCACHE:-}" ]; then continue; fi
    unset GOMODCACHE
    export GOCACHE="$WORK/gocache-$tool"
    rm -rf "$GOCACHE"
    if [ "$tool" = vtc ] && [ -n "${DEPS_GOCACHE:-}" ]; then
      cp -a "$DEPS_GOCACHE" "$GOCACHE"
    fi
    if [ "$tool" = gocache ] || [ "$tool" = vtcr ]; then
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
        if [ "$hp" = affected ] && ! grep -qs '"Action"' ".shinsoku/shards/$rep/$I/test.json"; then
          echo empty > "$OUT/chgk-skip-$CORPUS-$rep-$I"
        fi
        if [ -f ".shinsoku/shards/$rep/$I/test.json" ]; then
          cp ".shinsoku/shards/$rep/$I/test.json" "$OUT/chgk-vtc-$CORPUS-$rep-$I.json"
        fi
        ;;
      vtcr)
        measure --set "scenario=$scenario" --set "tool=vtc (restored cache)" --set "rep=$rep" --set phase=run --set "shard=$I" --set "change=$id" -- \
          sh -c "if [ '$hp' != affected ] && [ \"\$(shinsoku inputs $GATE --plan .shinsoku/plan.json --shard $I --hash)\" = '$hp' ]; then echo skipped > '$OUT/chgk-skipr-$CORPUS-$rep-$I'; else shinsoku test --shard $I --out .shinsoku/shards/$rep/r$I; fi" || true
        if [ "$hp" = affected ] && ! grep -qs '"Action"' ".shinsoku/shards/$rep/r$I/test.json"; then
          echo empty > "$OUT/chgk-skipr-$CORPUS-$rep-$I"
        fi
        if [ -f ".shinsoku/shards/$rep/r$I/test.json" ]; then
          cp ".shinsoku/shards/$rep/r$I/test.json" "$OUT/chgk-vtcr-$CORPUS-$rep-$I.json"
        fi
        ;;
    esac
  done
  cd "$WORK"
done
