#!/usr/bin/env bash
# Usage: bench/pw-change-prep.sh <dest>
# Builds the playwright-changed case at <dest> from corpora/playwright and prints the base commit.
# The base adds tests/stamp.ts, imported by import.spec.ts and profile.spec.ts; the change edits
# stamp.ts and todo-basic.spec.ts, so it reaches three spec files. Fixed dates give fixed hashes.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
dest="$1"
export GIT_AUTHOR_DATE="2026-01-01T00:00:00Z" GIT_COMMITTER_DATE="2026-01-01T00:00:00Z"
export GIT_AUTHOR_NAME=bench GIT_AUTHOR_EMAIL=bench@example.invalid
export GIT_COMMITTER_NAME=bench GIT_COMMITTER_EMAIL=bench@example.invalid
rm -rf "$dest"
mkdir -p "$dest"
(cd "$here/corpora/playwright" && git ls-files -z | xargs -0 cp --parents -t "$dest")
printf 'node_modules/\n.shinsoku/\ntest-results/\nplaywright-report/\n' > "$dest/.gitignore"
printf 'export const stamp = 1;\n' > "$dest/tests/stamp.ts"
sed -i '1i import "./stamp";' "$dest/tests/import.spec.ts" "$dest/tests/profile.spec.ts"
git init -q -b main "$dest"
git -C "$dest" add -A
git -C "$dest" commit -q -m "bench base"
base="$(git -C "$dest" rev-parse HEAD)"
printf 'export const stamp = 2;\n' > "$dest/tests/stamp.ts"
printf 'export const benchEdit = 1;\n' >> "$dest/tests/todo-basic.spec.ts"
git -C "$dest" commit -q -am "edit stamp.ts and todo-basic.spec.ts"
cp -a "$here/corpora/playwright/node_modules" "$dest/node_modules"
echo "$base"
