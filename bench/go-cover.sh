#!/usr/bin/env bash
# Usage: bench/go-cover.sh <corpus>
# Coverage shards of the CI k=4 scenario, run twice from one vtc build: engine go (go test) and engine vxtest.
# Fresh GOCACHE and user cache before every run; reports wall and peak RSS per shard and proves the same test
# results and the same cover profile on every repetition.
set -euo pipefail
ROOT="${ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
BASE="${RUNNER_TEMP:-/tmp/orchestrator-bench}"
TOOLS="$BASE/tools" WORK="$BASE/work" OUT="$BASE/out" REPS="${REPS:-5}" CORPUS="$1"
ARM="${ARM:-vxtest}"
COVERFLAG="--cover"
[ "${COVER:-on}" = off ] && COVERFLAG=""
mkdir -p "$WORK" "$OUT"
export PATH="$TOOLS:$PATH"
C="$WORK/corpus"
"$ROOT/bin/corpus" go "$CORPUS" "$C" "$TOOLS" > /dev/null
cd "$C"
go mod download
GOCACHE="$WORK/gocache-cal" shinsoku run ci --ui stream || true
shinsoku plan ci --shards 4 --out .shinsoku/plan.json
if [ "${PROFILE:-off}" = on ]; then
  for engine in go $ARM; do
    for i in 0 1 2 3; do
      export GOCACHE="$WORK/gocache-prof-$engine-$i" XDG_CACHE_HOME="$WORK/xdg-prof-$engine-$i"
      rm -rf "$GOCACHE" "$XDG_CACHE_HOME"
      d="$OUT/profile/$engine/$i"
      mkdir -p "$XDG_CACHE_HOME" "$d/pprof"
      env VXTEST_PHASES="$d/phases.tsv" VTC_PPROF="$d/pprof" VTC_TRACE="$d/trace.jsonl" \
        $([ "$engine" = default ] || echo "SHINSOKU_ENGINE=$engine") \
        strace -f -q -ttt -v -s 256 --seccomp-bpf -e trace=execve,wait4 -e signal=none -o "$d/strace.txt" \
        shinsoku test --shard "$i" $COVERFLAG --out "$d/shard" > "$d/stdout.txt" 2> "$d/stderr.txt" || true
      "$ROOT/bin/spawns-cpu" "$d/strace.txt" "$d/shard/test.json" > "$d/procs.txt" || true
      for p in "$d"/pprof/cpu-*.pprof; do
        [ -s "$p" ] && go tool pprof -top -nodecount=25 "$p" > "${p%.pprof}.top.txt" 2> /dev/null || true
      done
      { echo "#### profile $engine shard $i"; echo '```'; head -60 "$d/procs.txt"; echo '```'; } >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
    done
  done
fi
if [ "${PHASES:-off}" = on ]; then
  for rep in 1 2 3; do
    export GOCACHE="$WORK/gocache-ph-$rep" XDG_CACHE_HOME="$WORK/xdg-ph-$rep"
    rm -rf "$GOCACHE" "$XDG_CACHE_HOME"
    mkdir -p "$XDG_CACHE_HOME" "$OUT/phases"
    VXTEST_PHASES="$OUT/phases/phases-$rep.tsv" SHINSOKU_ENGINE=vxtest shinsoku test --shard 0 $COVERFLAG --out "$OUT/phases/shard-$rep" > /dev/null 2>&1 || true
    VXTEST_PHASES= SHINSOKU_ENGINE=go shinsoku test --shard 0 $COVERFLAG --out "$OUT/phases/goshard-$rep" > /dev/null 2>&1 || true
  done
fi
rows="$OUT/cover-rows.tsv"
: > "$rows"
status=0
for ((r = 1; r <= REPS; r++)); do
  if ((r % 2)); then order="go $ARM"; else order="$ARM go"; fi
  for engine in $order; do
    export GOCACHE="$WORK/gocache-$r-$engine" XDG_CACHE_HOME="$WORK/xdg-$r-$engine"
    if [ "${KEEP_ENGINE_CACHE:-off}" = on ]; then XDG_CACHE_HOME="$WORK/xdg-$engine"; fi
    if [ "${KEEP_GOCACHE:-off}" = on ]; then GOCACHE="$WORK/gocache-$engine"; else rm -rf "$GOCACHE"; fi
    [ "${KEEP_ENGINE_CACHE:-off}" = on ] || rm -rf "$XDG_CACHE_HOME"
    mkdir -p "$XDG_CACHE_HOME"
    for i in 0 1 2 3; do
      dir="$OUT/$engine/r$r/$i"
      [ "${KEEP_GOCACHE:-off}" = on ] && GOCACHE="$WORK/gocache-$engine-$i"
      [ "${KEEP_ENGINE_CACHE:-off}" = on ] && XDG_CACHE_HOME="$WORK/xdg-$engine-$i" && mkdir -p "$XDG_CACHE_HOME"
      ENGINE_SET=1
      [ "$engine" = default ] && ENGINE_SET=
      start=$(date +%s.%N)
      env ${ENGINE_SET:+SHINSOKU_ENGINE=$engine} /usr/bin/time -f "%M" -o "$WORK/rss" shinsoku test --shard "$i" $COVERFLAG --out "$dir" > "$WORK/log-$engine-$r-$i.txt" 2>&1 || true
      end=$(date +%s.%N)
      printf '%s\t%s\t%s\t%s\t%s\n' "$engine" "$r" "$i" "$(echo "$end - $start" | bc -l)" "$(tail -n1 "$WORK/rss")" >> "$rows"
    done
  done
  ref=("$OUT"/go/r"$r"/*/test.json)
  got=("$OUT"/$ARM/r"$r"/*/test.json)
  if "$ROOT/bin/parity" go --ref "${ref[@]}" --got "${got[@]}"; then verdict=SAME; else verdict=DIFF; status=1; fi
  if [ -z "$COVERFLAG" ]; then
    cover=none
  elif diff <(cat "$OUT"/go/r"$r"/*/cover.out | grep -v '^mode:' | sort) <(cat "$OUT"/$ARM/r"$r"/*/cover.out | grep -v '^mode:' | sort) > "$WORK/coverdiff-$r.txt"; then cover=SAME; else cover=DIFF; status=1; head -20 "$WORK/coverdiff-$r.txt"; fi
  for engine in go $ARM; do
    echo "rep $r: $engine slowest shard $(awk -F'\t' -v e="$engine" -v r="$r" '$1==e && $2==r && $4>m {m=$4} END {print m}' "$rows") s"
  done
  echo "rep $r: tests $verdict, cover profile $cover"
  vx=0
  [ -d "$WORK/xdg-$r-$ARM/shinsoku/vxtest" ] && vx=$(find "$WORK/xdg-$r-$ARM/shinsoku/vxtest" -type f | wc -l)
  [ "${KEEP_ENGINE_CACHE:-off}" = on ] && vx=$(find "$WORK"/xdg-"$ARM"-*/shinsoku/vxtest -type f | wc -l)
  gx=0
  [ -d "$WORK/xdg-$r-go/shinsoku/vxtest" ] && gx=$(find "$WORK/xdg-$r-go/shinsoku/vxtest" -type f | wc -l)
  fb=$({ grep -l "running go test" "$OUT"/$ARM/r"$r"/*/test.log 2> /dev/null || true; } | wc -l)
  echo "rep $r: shards of the vxtest run that fell back to go test: $fb of 4"
  if [ "$fb" -ne 0 ]; then status=1; fi
  echo "rep $r: vxtest cache files after the vxtest run $vx, after the go run $gx"
  if [ "$ARM" = vxtest ] && [ "$vx" -eq 0 ]; then status=1; fi
  if [ "$ARM" = default ] && [ "${KEEP_ENGINE_CACHE:-off}" != on ] && [ "$vx" -ne 0 ]; then echo "rep $r: the default arm filled the engine cache"; status=1; fi
  if [ "$gx" -ne 0 ]; then status=1; fi
done
{
  echo "### $CORPUS, coverage shards, n=$REPS"
  echo
  echo "| engine | median wall of the slowest shard (s) | median sum of 4 shards (s) | median peak RSS of a shard (MB) |"
  echo "|---|---|---|---|"
  for engine in go $ARM; do
    slow=$(awk -F'\t' -v e="$engine" '$1==e {k=$2; if ($4 > m[k]) m[k]=$4} END {for (k in m) print m[k]}' "$rows" | sort -n | awk '{a[NR]=$1} END {print a[int((NR+1)/2)]}')
    sum=$(awk -F'\t' -v e="$engine" '$1==e {s[$2]+=$4} END {for (k in s) print s[k]}' "$rows" | sort -n | awk '{a[NR]=$1} END {print a[int((NR+1)/2)]}')
    rss=$(awk -F'\t' -v e="$engine" '$1==e {print $5}' "$rows" | sort -n | awk '{a[NR]=$1} END {print a[int((NR+1)/2)] / 1024}')
    echo "| $engine | $slow | $sum | $rss |"
  done
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/stdout}"
exit "$status"
