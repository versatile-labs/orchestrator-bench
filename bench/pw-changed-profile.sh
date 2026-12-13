#!/usr/bin/env bash
# Usage: bench/pw-changed-profile.sh
# Diagnostic, not a benchmark: one job plans the change, then for each shard runs `playwright --only-changed --shard`
# and vtc's shard with npx, node and git wrapped so every process they start logs its user, system and wall time.
# shellcheck source=bench/pw-changed-setup.sh
. "$(dirname "$0")/pw-changed-setup.sh"
RAW="$OUT/raw-playwright-changed-profile-$CORPUS.jsonl"
pw_env
git -c advice.detachedHead=false checkout -q "$BASE_REV"
shinsoku playwright plan e2e --shards "$K"
for ((i = 0; i < K; i++)); do
  shinsoku playwright test --shard "$i" --out ".shinsoku/calibrate/$i" || true
done
shinsoku playwright times merge .shinsoku/calibrate/* --out .shinsoku/playwright-times.json
rm -rf .shinsoku/calibrate .shinsoku/playwright-plan.json test-results
git -c advice.detachedHead=false checkout -q "$COMMIT"
shinsoku playwright plan e2e --shards "$K" --since "$BASE_REV"
mkdir -p .shinsoku
jq '{mode: .plan.Mode, reporters: .plan.Reporters, args: .plan.Args}' .shinsoku/playwright-plan.json || true

SHIM="$BASE/shim"
mkdir -p "$SHIM"
for real in npx node git; do
  cat > "$SHIM/$real" <<SH
#!/bin/sh
D="\$(dirname "\$0")"
P="\$(printf '%s' "\$PATH" | sed "s|\$D:||")"
R="\$(PATH="\$P" command -v $real)"
exec /usr/bin/time -f "SHIM tag=\${SHIM_TAG:-} depth=\${SHIM_DEPTH:-0} user=%U sys=%S wall=%e rss=%MKB cmd=$real \$*" -a -o "$OUT/shim.log" env SHIM_DEPTH=\$(( \${SHIM_DEPTH:-0} + 1 )) "\$R" "\$@"
SH
  chmod +x "$SHIM/$real"
done
which time /usr/bin/time

RAW="$OUT/raw-profile.jsonl"
for ((r = 1; r <= 3; r++)); do
  for ((i = 0; i < K; i++)); do
    PATH="$SHIM:$PATH" SHIM_TAG="native-$r-$i" measure --set tool=native --set "rep=$r" --set "shard=$i" --       env PLAYWRIGHT_JSON_OUTPUT_FILE="$OUT/n-$r-$i.json" npx playwright test --reporter=json "--only-changed=$BASE_REV" "--shard=$((i + 1))/$K" > /dev/null || true
    PATH="$SHIM:$PATH" SHIM_TAG="vtc-$r-$i" measure --set tool=vtc --set "rep=$r" --set "shard=$i" -- \
      shinsoku playwright test --shard "$i" --out ".shinsoku/playwright/r$r/$i" > /dev/null || true
    cp ".shinsoku/playwright/r$r/$i/report.json" "$OUT/v-$r-$i.json" || true
    cp ".shinsoku/playwright/r$r/$i/list.txt" "$OUT/v-$r-$i.list" || true
  done
done
cp .shinsoku/playwright-plan.json "$OUT/plan.json"
grep -E "^TOTAL|depth=0" "$OUT/shim.log" | head -0
jq -c '{tool, rep, shard, wall_s, cpu_s, rss_mb}' "$OUT/raw-profile.jsonl" 2> /dev/null || cat "$OUT/raw-profile.jsonl"
for f in "$OUT"/n-1-*.json "$OUT"/v-1-*.json; do
  echo "$(basename "$f") tests=$(jq '[.. | objects | select(has("results"))] | length' "$f") workers=$(jq '[.. | objects | select(has("workerIndex")) | .workerIndex] | unique | length' "$f") dur=$(jq '[.. | objects | select(has("duration") and has("workerIndex")) | .duration] | add' "$f")"
done

RAW="$OUT/raw-variants.jsonl"
declare -A V=(
  [base]="--reporter=json,junit,line"
  [json]="--reporter=json"
  [json-w1]="--reporter=json --workers=1"
  [base-w1]="--reporter=json,junit,line --workers=1"
)
for ((r = 1; r <= 5; r++)); do
  for name in "${!V[@]}"; do
    for ((i = 0; i < K; i++)); do
      # shellcheck disable=SC2086
      measure --set tool=variant --set "variant=$name" --set "rep=$r" --set "shard=$i" -- \
        env PLAYWRIGHT_JSON_OUTPUT_FILE="$OUT/x.json" PLAYWRIGHT_JUNIT_OUTPUT_FILE="$OUT/x.xml" npx playwright test --test-list "$OUT/v-1-$i.list" ${V[$name]} > /dev/null || true
    done
  done
done
jq -s -r 'group_by(.variant)[] | "\(.[0].variant) cpu=\(map(.cpu_s)|add/ (length/4)) wall=\(map(.wall_s)|add/(length/4))"' "$OUT/raw-variants.jsonl"
jq -s -r 'group_by(.variant, .shard)[] | "\(.[0].variant) shard=\(.[0].shard) cpu=\(map(.cpu_s)|add/length) wall=\(map(.wall_s)|add/length)"' "$OUT/raw-variants.jsonl"
