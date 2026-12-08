#!/usr/bin/env bash
# Usage: bench/pw-cache-shard.sh <shard from 0>
# One CI shard of playwright-cache. An unmeasured `--cache` run fills a result store private to this job (the
# first CI run of the commit); each measured vtc run then replays from it. With BENCH_TOOLS=all, Playwright's
# own --shard and vtc without the cache run the same shard, rotated each repetition.
# shellcheck source=bench/pw-changed-setup.sh
. "$(dirname "$0")/pw-changed-setup.sh"
SCEN=ci-k4-warm-cache
I="$1"
RAW="$OUT/raw-playwright-cache-shard-$CORPUS-$I.jsonl"
P="$WORK/plan/plan-cache-$CORPUS"
export XDG_CACHE_HOME="$WORK/user-cache"
rm -rf "$XDG_CACHE_HOME"
mkdir -p .shinsoku "$XDG_CACHE_HOME"
cp "$P/vtc-plan.json" .shinsoku/playwright-plan.json
pw_env
shinsoku playwright test --shard "$I" --cache --out ".shinsoku/playwright/fill/$I" | tee "$OUT/cache-fill-$CORPUS-$I.txt" || true
for ((r = 1; r <= REPS; r++)); do
  for tool in $(rotate_measured "$r" native vtc vtc-nocache); do
    case "$tool" in
      native)
        measure --set "scenario=$SCEN" --set "tool=playwright --shard" --set "rep=$r" --set phase=run --set "shard=$I" -- \
          env PLAYWRIGHT_JSON_OUTPUT_FILE="$OUT/native-warm-$CORPUS-$r-$I.json" npx playwright test --reporter=json "--shard=$((I + 1))/$K" > /dev/null || true
        ;;
      vtc)
        measure --set "scenario=$SCEN" --set tool=vtc --set "rep=$r" --set phase=run --set "shard=$I" -- \
          sh -c "shinsoku playwright test --shard $I --cache --out .shinsoku/playwright/r$r/$I > '$OUT/cache-rep-$CORPUS-$r-$I.txt'" || true
        cp ".shinsoku/playwright/r$r/$I/report.json" "$OUT/vtc-warm-$CORPUS-$r-$I.json" || true
        ;;
      vtc-nocache)
        measure --set "scenario=$SCEN" --set "tool=vtc (no cache)" --set "rep=$r" --set phase=run --set "shard=$I" -- \
          shinsoku playwright test --shard "$I" --out ".shinsoku/playwright/n$r/$I" || true
        cp ".shinsoku/playwright/n$r/$I/report.json" "$OUT/nocache-warm-$CORPUS-$r-$I.json" || true
        ;;
    esac
  done
done
