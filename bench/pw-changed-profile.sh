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

for ((r = 1; r <= 3; r++)); do
  for ((i = 0; i < K; i++)); do
    cp .shinsoku/playwright-plan.json .shinsoku/plan.keep
    PATH="$SHIM:$PATH" SHIM_TAG="native-$r-$i" /usr/bin/time -f "TOTAL native shard=$i user=%U sys=%S wall=%e" -a -o "$OUT/shim.log" \
      env PLAYWRIGHT_JSON_OUTPUT_FILE="$OUT/n-$r-$i.json" npx playwright test --reporter=json "--only-changed=$BASE_REV" "--shard=$((i + 1))/$K" > /dev/null || true
    PATH="$SHIM:$PATH" SHIM_TAG="vtc-$r-$i" /usr/bin/time -f "TOTAL vtc shard=$i user=%U sys=%S wall=%e" -a -o "$OUT/shim.log" \
      shinsoku playwright test --shard "$i" --out ".shinsoku/playwright/r$r/$i" > /dev/null || true
  done
done
cat "$OUT/shim.log"
