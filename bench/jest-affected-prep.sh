#!/usr/bin/env bash
# Usage: bench/jest-affected-prep.sh <src|fixture|fail> <dest>
# Builds one jest-affected case at <dest> from the realistic Jest corpus and prints the base commit.
# The base is a workspace of Nx projects: the 60 test files spread over packages/t1..t5 (file k in t<k mod 5 + 1>),
# the shared timer in packages/work and packages/pricing/pricing.js, imported by m001 (t2), m002 (t3) and m006 (t2).
# t1 holds the fixture fixtures/rates.js, imported by m000 and m005. src edits pricing.js (three test files in
# t2 and t3), fixture edits rates.js (two in t1), fail adds a failing test file to t4. One Jest config covers the
# workspace. Every case has the same base; fixed dates give fixed hashes.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
id="$1" dest="$2"
export GIT_AUTHOR_DATE="2026-01-01T00:00:00Z" GIT_COMMITTER_DATE="2026-01-01T00:00:00Z"
export GIT_AUTHOR_NAME=bench GIT_AUTHOR_EMAIL=bench@example.invalid
export GIT_COMMITTER_NAME=bench GIT_COMMITTER_EMAIL=bench@example.invalid
rm -rf "$dest"
"$here/bin/corpus" jest realistic "$dest" > /dev/null
cd "$dest"
printf 'node_modules/\n.shinsoku/\n.nx/\n.nsx/\n.nsx-plan/\n.nxplain/\n.jest-cache/\n' > .gitignore
cat > jest.config.js << 'EOF'
module.exports = {
  testEnvironment: "node",
  testMatch: ["<rootDir>/packages/**/*.test.js"],
  testTimeout: 30000,
  cacheDirectory: "<rootDir>/.jest-cache",
};
EOF
cat > nx.json << 'EOF'
{
  "namedInputs": { "default": ["{projectRoot}/**/*"] },
  "useDaemonProcess": false
}
EOF
mkdir -p packages/work packages/pricing packages/t1/fixtures packages/t2 packages/t3 packages/t4 packages/t5
mv tests/work.js packages/work/work.js
printf 'module.exports = { factor: 2 };\n' > packages/pricing/pricing.js
printf 'module.exports = { rates: [1, 2, 3] };\n' > packages/t1/fixtures/rates.js
printf '{ "name": "work", "projectType": "library" }\n' > packages/work/project.json
printf '{ "name": "pricing", "projectType": "library" }\n' > packages/pricing/project.json
for f in tests/m*.test.js; do
  k="$(basename "$f" .test.js)"
  k="$((10#${k#m}))"
  t="t$((k % 5 + 1))"
  sed 's#require("./work")#require("../work/work")#' "$f" > "packages/$t/$(basename "$f")"
  rm "$f"
done
rmdir tests
for f in t2/m001 t3/m002 t2/m006; do
  sed -i '1i const pricing = require("../pricing/pricing");' "packages/$f.test.js"
  printf '\ntest("pricing factor", () => {\n  expect(pricing.factor).toBeGreaterThan(0);\n});\n' >> "packages/$f.test.js"
done
for f in t1/m000 t1/m005; do
  sed -i '1i const fixture = require("./fixtures/rates");' "packages/$f.test.js"
  printf '\ntest("fixture rates", () => {\n  expect(fixture.rates.length).toBeGreaterThan(0);\n});\n' >> "packages/$f.test.js"
done
for t in t1 t2 t3 t4 t5; do
  deps='"work"'
  case "$t" in t2 | t3) deps='"work", "pricing"' ;; esac
  cat > "packages/$t/project.json" << EOF
{
  "name": "$t",
  "projectType": "application",
  "implicitDependencies": [$deps],
  "targets": {
    "test": {
      "command": "bash \"\$BENCH_ROOT/bench/nsx-jest-target.sh\" test {projectRoot}",
      "cache": true,
      "inputs": ["default", "^default"],
      "outputs": ["{projectRoot}/.nsx"]
    },
    "nsx-plan": {
      "command": "bash \"\$BENCH_ROOT/bench/nsx-jest-target.sh\" plan {projectRoot}",
      "cache": true,
      "inputs": ["default", "^default"],
      "outputs": ["{projectRoot}/.nsx-plan"]
    },
    "plain": {
      "command": "mkdir -p {projectRoot}/.nxplain && npx jest --json --outputFile={projectRoot}/.nxplain/report.json {projectRoot}/",
      "cache": true,
      "inputs": ["default", "^default"],
      "outputs": ["{projectRoot}/.nxplain"]
    },
    "nsx-shard": {
      "command": "bash \"\$BENCH_ROOT/bench/nsx-jest-target.sh\" shard {projectRoot}",
      "cache": true,
      "inputs": ["default", "^default", { "env": "SHARD" }],
      "outputs": ["{projectRoot}/.nsx"]
    }
  }
}
EOF
done
git add -A
git commit -q -m "bench base"
base="$(git rev-parse HEAD)"
case "$id" in
  src)
    sed -i 's/factor: 2/factor: 3/' packages/pricing/pricing.js
    git commit -q -am "edit packages/pricing/pricing.js"
    ;;
  fixture)
    sed -i 's/\[1, 2, 3\]/[1, 2, 3, 4]/' packages/t1/fixtures/rates.js
    git commit -q -am "edit packages/t1/fixtures/rates.js"
    ;;
  fail)
    printf 'test("injected by orchestrator-bench", () => {\n  expect(1).toBe(2);\n});\n' > packages/t4/zz_injected.test.js
    git add -A
    git commit -q -m "inject a failing test file"
    ;;
  *)
    echo "unknown change $id" >&2
    exit 2
    ;;
esac
echo "$base"
