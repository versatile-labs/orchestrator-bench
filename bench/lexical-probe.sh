#!/usr/bin/env bash
# Usage: bench/lexical-probe.sh
# Data for a finer Playwright selection on Lexical: one full chromium run at the base commit with a collector that also writes,
# per page, the zero-count ranges V8 reports for every script, and each distinct script source once; then the playground
# build of each commit of the replayed history and the patches between them. Unmeasured; nothing here is a benchmark.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
W="${RUNNER_TEMP:-/tmp}/probe"
OUT="$W/out"
R="$W/lexical"
mkdir -p "$OUT/raw" "$OUT/builds" "$OUT/patches"
"$ROOT/bin/rw-fetch" lexical "$R" > /dev/null
# shellcheck source=/dev/null
. "$ROOT/corpora/realworld/corpora.env"
git -C "$R" config advice.detachedHead false
goto() { git -C "$R" checkout -q -f --detach "$1"; }
prep() { (cd "$R" && corepack enable && pnpm install --frozen-lockfile > /dev/null && pnpm run prepare-ci > /dev/null); }
keep() {
  local name="$1" dir
  dir="$(find "$R/packages/lexical-playground" -maxdepth 1 -type d -name build | head -n 1)"
  if [ -n "$dir" ]; then tar -C "$dir" -czf "$OUT/builds/$name.tgz" .; else echo "no build dir at $name" >> "$OUT/notes.txt"; fi
}
patch_collector() {
  local src="$1" dst="$2"
  python3 - "$src" "$dst" <<'PY'
import sys
s = open(sys.argv[1]).read()
old = "    write({ spec: st.spec, partial: st.partial, scripts });"
new = """    const deep = [];
    for (const e of real) {
      const h = require('crypto').createHash('sha1').update(e.source || '').digest('hex');
      const f = path.join(dir, 'src', h + '.js.gz');
      if (!fs.existsSync(f)) {
        fs.mkdirSync(path.join(dir, 'src'), { recursive: true });
        fs.writeFileSync(f, require('zlib').gzipSync(e.source || ''));
      }
      const dead = [];
      for (const fn of e.functions || []) for (const r of fn.ranges || []) if (r.count === 0) dead.push([r.startOffset, r.endOffset]);
      deep.push({ url: e.url, hash: h, length: (e.source || '').length, dead });
    }
    write({ spec: st.spec, partial: st.partial, scripts, deep });"""
assert old in s
open(sys.argv[2], 'w').write(s.replace(old, new, 1))
PY
}
P="$(. "$ROOT/corpora/realworld/corpora.env"; echo "$LEXICAL_P")"
goto "$P"
(cd "$R" && corepack enable && pnpm install --frozen-lockfile > /dev/null && pnpm exec playwright install --with-deps chromium > /dev/null)
(cd "$R" && pnpm run prepare-ci > /dev/null)
keep P
patch_collector "$ROOT/vtc/internal/split/playwright/cover/collect.cjs" "$W/collect-deep.cjs"
export CI=true E2E_PORT=4000 E2E_BROWSER=chromium
export SHINSOKU_PW_COVERAGE="$OUT/raw" SHINSOKU_PW_ORIGINS="http://localhost:4000"
export NODE_OPTIONS="--require=$W/collect-deep.cjs"
(cd "$R" && npx playwright test --project chromium --reporter=json > "$OUT/report.json" 2> "$OUT/stderr.txt") || true
unset NODE_OPTIONS SHINSOKU_PW_COVERAGE SHINSOKU_PW_ORIGINS
prev="$P"
for key in LEXICAL_E1 LEXICAL_E2 LEXICAL_E3; do
  sha="${!key}"
  goto "$sha"
  git -C "$R" diff --patch "$prev" "$sha" > "$OUT/patches/${prev:0:8}_${sha:0:8}.patch"
  prep
  keep "${sha:0:8}"
  prev="$sha"
done
goto "$LEXICAL_PRB"
prep
keep "${LEXICAL_PRB:0:8}"
goto "$LEXICAL_PRH"
git -C "$R" diff --patch "$LEXICAL_PRB" "$LEXICAL_PRH" > "$OUT/patches/${LEXICAL_PRB:0:8}_${LEXICAL_PRH:0:8}.patch"
prep
keep "${LEXICAL_PRH:0:8}"
ls -la "$OUT" "$OUT/builds" | head -40
