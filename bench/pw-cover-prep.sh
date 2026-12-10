#!/usr/bin/env bash
# Usage: bench/pw-cover-prep.sh <dest>
# Builds the playwright-coverage case at <dest> from corpora/playwright.
# The app is split into ES modules served on their own: save.js loads on the first click of Save and
# search.js on the first input in the search box, so a spec loads some of them and never the others.
# History: base, then four warm commits (spec, save.js, search.js, spec) that only earn trust in shadow
# runs, then one branch per measured change, each one commit on the last warm commit:
#   s-spec    edits tests/todo-basic.spec.ts
#   s-save    edits app/save.js, loaded by the specs that click Save (behaviour kept)
#   s-search  breaks app/search.js, so the specs that type in the search box must fail
#   s-html    edits app/index.html, a file no loaded script names, so every test must run
# Prints BASE, WARM (the last warm commit) and the branch names, one KEY=value per line.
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

sed '/<script>/,/<\/script>/d' "$dest/app/index.html" > "$dest/app/index.tmp"
sed -i 's#</body>#    <script type="module" src="/app/main.js"></script>\n  </body>#' "$dest/app/index.tmp"
mv "$dest/app/index.tmp" "$dest/app/index.html"

cat > "$dest/app/main.js" << 'JS'
const delay = Number(new URLSearchParams(location.search).get("delay") ?? 0);
const items = [];
let filter = "all";
const list = document.getElementById("list");
const render = () => {
  const query = document.getElementById("search").value.toLowerCase();
  list.replaceChildren();
  for (const item of items) {
    const visible =
      (filter === "all" || (filter === "done") === item.done) && item.text.toLowerCase().includes(query);
    const li = document.createElement("li");
    li.className = (item.done ? "done" : "") + (visible ? "" : " hidden");
    const box = document.createElement("input");
    box.type = "checkbox";
    box.checked = item.done;
    box.setAttribute("aria-label", "toggle " + item.text);
    box.addEventListener("change", () => {
      item.done = box.checked;
      render();
    });
    const span = document.createElement("span");
    span.textContent = item.text;
    li.append(box, span);
    list.append(li);
  }
  document.getElementById("count").textContent = items.filter((i) => !i.done).length + " open";
};
document.getElementById("new").addEventListener("keydown", (event) => {
  if (event.key !== "Enter" || !event.target.value.trim()) return;
  items.push({ text: event.target.value.trim(), done: false });
  event.target.value = "";
  render();
});
document.getElementById("search").addEventListener("input", async () => {
  const { onSearch } = await import("/app/search.js");
  onSearch(render);
});
for (const button of document.querySelectorAll("[data-filter]")) {
  button.addEventListener("click", () => {
    filter = button.dataset.filter;
    for (const b of document.querySelectorAll("[data-filter]")) b.setAttribute("aria-pressed", String(b === button));
    render();
  });
}
document.getElementById("save").addEventListener("click", async () => {
  const { save } = await import("/app/save.js");
  save(items, delay);
});
JS
cat > "$dest/app/search.js" << 'JS'
export const onSearch = (render) => render();
JS
cat > "$dest/app/save.js" << 'JS'
export const save = (items, delay) => {
  const status = document.getElementById("status");
  status.textContent = "saving";
  setTimeout(() => {
    status.textContent = "saved " + items.length;
  }, delay);
};
JS
cat > "$dest/server.mjs" << 'JS'
import { createServer } from "node:http";
import { readFileSync } from "node:fs";

const port = Number(process.env.PORT ?? 4173);

createServer((req, res) => {
  const path = new URL(req.url, "http://localhost").pathname;
  if (path === "/health") {
    res.writeHead(200, { "content-type": "text/plain" });
    res.end("ok");
    return;
  }
  if (/^\/app\/[a-z]+\.js$/.test(path)) {
    res.writeHead(200, { "content-type": "text/javascript" });
    res.end(readFileSync(new URL("." + path, import.meta.url)));
    return;
  }
  res.writeHead(200, { "content-type": "text/html; charset=utf-8" });
  res.end(readFileSync(new URL("./app/index.html", import.meta.url)));
}).listen(port, "127.0.0.1");
JS
cat > "$dest/shinsoku.yml" << 'YML'
version: 1
gates:
  check:
    trust: {agreements: 2}
    steps:
      - id: e2e
        run: npx playwright test
        select: playwright-coverage
        split: {by: playwright, shards: 1, args: []}
YML

g() { git -C "$dest" "$@"; }
g init -q -b main
g add -A
g commit -q -m "bench base"
echo "BASE=$(g rev-parse HEAD)"
printf 'export const warm1 = 1;\n' >> "$dest/tests/todo-basic.spec.ts"
g commit -q -am "warm 1: a spec"
printf 'export const warm2 = 1;\n' >> "$dest/app/save.js"
g commit -q -am "warm 2: save.js"
printf 'export const warm3 = 1;\n' >> "$dest/app/search.js"
g commit -q -am "warm 3: search.js"
printf 'export const warm4 = 1;\n' >> "$dest/tests/profile.spec.ts"
g commit -q -am "warm 4: a spec"
echo "WARM=$(g rev-parse HEAD)"
g branch s-spec
g branch s-save
g branch s-search
g branch s-html
g checkout -q s-spec
printf 'export const benchEdit = 1;\n' >> "$dest/tests/todo-basic.spec.ts"
g commit -q -am "change: a spec"
g checkout -q s-save
printf 'export const benchEdit = 1;\n' >> "$dest/app/save.js"
g commit -q -am "change: save.js"
g checkout -q s-search
printf 'export const onSearch = () => {};\n' > "$dest/app/search.js"
g commit -q -am "change: search.js stops filtering"
g checkout -q s-html
sed -i 's#<title>Tasks</title>#<title>Tasks list</title>#' "$dest/app/index.html"
g commit -q -am "change: index.html"
g checkout -q main
echo "SCENARIOS=s-spec s-save s-search s-html"
