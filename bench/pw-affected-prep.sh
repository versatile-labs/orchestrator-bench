#!/usr/bin/env bash
# Usage: bench/pw-affected-prep.sh <src|fixture|fail> <dest>
# Builds one playwright-affected case at <dest> from corpora/playwright and prints the base commit. The base is a
# workspace of Nx projects: the ten spec files two by two in tests/p1..p5, the shared helpers in tests/shared and
# tests/lib/stamp.ts, imported by p2/import, p3/profile and p3/reports. p5 holds the fixture fixtures/items.ts,
# imported by todo-basic and todo-filters. src edits stamp.ts (three spec files in p2 and p3), fixture edits
# items.ts (two in p5), fail adds a failing spec file to p4. One Playwright config covers the workspace. Every case
# has the same base; fixed dates give fixed hashes. Dependencies are not copied here.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
id="$1" dest="$2"
export GIT_AUTHOR_DATE="2026-01-01T00:00:00Z" GIT_COMMITTER_DATE="2026-01-01T00:00:00Z"
export GIT_AUTHOR_NAME=bench GIT_AUTHOR_EMAIL=bench@example.invalid
export GIT_COMMITTER_NAME=bench GIT_COMMITTER_EMAIL=bench@example.invalid
rm -rf "$dest"
mkdir -p "$dest"
(cd "$here/corpora/playwright" && git ls-files -z | xargs -0 cp --parents -t "$dest")
cd "$dest"
printf 'node_modules/\n.shinsoku/\ntest-results/\nplaywright-report/\nblob-report/\n.nx/\n.nsx/\n.nsx-plan/\n.nxplain/\n' > .gitignore
cat > nx.json << 'EOF'
{
  "namedInputs": { "default": ["{projectRoot}/**/*"] },
  "parallel": 1,
  "useDaemonProcess": false
}
EOF
mkdir -p tests/shared tests/lib tests/p1 tests/p2 tests/p3 tests/p4 tests/p5/fixtures
mv tests/helpers.ts tests/shared/helpers.ts
printf 'export const stamp = 1;\n' > tests/lib/stamp.ts
printf 'export const items = ["alpha", "beta", "gamma"];\n' > tests/p5/fixtures/items.ts
printf '{ "name": "shared", "projectType": "library" }\n' > tests/shared/project.json
printf '{ "name": "lib", "projectType": "library" }\n' > tests/lib/project.json
place() {
  local project="$1" spec
  shift
  for spec in "$@"; do
    sed 's#from "./helpers"#from "../shared/helpers"#' "tests/$spec.spec.ts" > "tests/$project/$spec.spec.ts"
    rm "tests/$spec.spec.ts"
  done
}
place p1 a11y checkout
place p2 import misc
place p3 profile reports
place p4 search settings
place p5 todo-basic todo-filters
for spec in p2/import p3/profile p3/reports; do
  sed -i '1i import { stamp } from "../lib/stamp";' "tests/$spec.spec.ts"
  printf '\ntest("stamp is set", () => {\n  if (stamp < 1) throw new Error("no stamp");\n});\n' >> "tests/$spec.spec.ts"
done
for spec in p5/todo-basic p5/todo-filters; do
  sed -i '1i import { items } from "./fixtures/items";' "tests/$spec.spec.ts"
  printf '\ntest("fixture items", () => {\n  if (items.length === 0) throw new Error("no items");\n});\n' >> "tests/$spec.spec.ts"
done
for p in p1 p2 p3 p4 p5; do
  deps='"shared"'
  case "$p" in p2 | p3) deps='"shared", "lib"' ;; esac
  cat > "tests/$p/project.json" << EOF
{
  "name": "$p",
  "projectType": "application",
  "implicitDependencies": [$deps],
  "targets": {
    "test": {
      "command": "bash \"\$BENCH_ROOT/bench/nsx-pw-target.sh\" test {projectRoot}",
      "cache": true,
      "inputs": ["default", "^default"],
      "outputs": ["{projectRoot}/.nsx"]
    },
    "nsx-plan": {
      "command": "bash \"\$BENCH_ROOT/bench/nsx-pw-target.sh\" plan {projectRoot}",
      "cache": true,
      "inputs": ["default", "^default"],
      "outputs": ["{projectRoot}/.nsx-plan"]
    },
    "plain": {
      "command": "PLAYWRIGHT_JSON_OUTPUT_FILE={projectRoot}/.nxplain/report.json npx playwright test {projectRoot}/ --project=chromium --reporter=json",
      "cache": true,
      "inputs": ["default", "^default"],
      "outputs": ["{projectRoot}/.nxplain"]
    },
    "nsx-shard": {
      "command": "bash \"\$BENCH_ROOT/bench/nsx-pw-target.sh\" shard {projectRoot}",
      "cache": true,
      "inputs": ["default", "^default", { "env": "SHARD" }],
      "outputs": ["{projectRoot}/.nsx"]
    }
  }
}
EOF
done
git init -q -b main
git add -A
git commit -q -m "bench base"
base="$(git rev-parse HEAD)"
case "$id" in
  src)
    sed -i 's/stamp = 1/stamp = 2/' tests/lib/stamp.ts
    git commit -q -am "edit tests/lib/stamp.ts"
    ;;
  fixture)
    sed -i 's/"gamma"\]/"gamma", "delta"]/' tests/p5/fixtures/items.ts
    git commit -q -am "edit tests/p5/fixtures/items.ts"
    ;;
  fail)
    printf 'import { test } from "@playwright/test";\n\ntest("injected by orchestrator-bench", () => {\n  throw new Error("injected failure");\n});\n' > tests/p4/zz-injected.spec.ts
    git add -A
    git commit -q -m "inject a failing spec file"
    ;;
  *)
    echo "unknown change $id" >&2
    exit 2
    ;;
esac
echo "$base"
