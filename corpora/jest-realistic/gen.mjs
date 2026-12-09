import { mkdirSync, writeFileSync } from "node:fs";

const files = Number(process.env.FILES ?? 60);
const steps = [20, 100, 1000, 2000];
const unitWeights = [70, 27, 3, 0];
const slowWeights = [20, 30, 35, 15];

let state = Number(process.env.SEED ?? 7) >>> 0;
const next = () => {
  state = (state + 0x6d2b79f5) >>> 0;
  let t = state;
  t = Math.imul(t ^ (t >>> 15), t | 1);
  t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
};
const pick = (weights) => {
  let roll = Math.floor(next() * 100);
  for (const [j, w] of weights.entries()) {
    if (roll < w) return steps[j];
    roll -= w;
  }
  return steps[0];
};

mkdirSync("tests", { recursive: true });
writeFileSync(
  "tests/work.js",
  `const { createHash } = require("node:crypto");

/** Spends ms: the first half hashing on the CPU, the second half waiting on a timer. */
module.exports = async function work(ms) {
  const end = Date.now() + ms / 2;
  let digest = String(ms);
  while (Date.now() < end) digest = createHash("sha256").update(digest).digest("hex");
  await new Promise((resolve) => setTimeout(resolve, ms / 2));
  return digest;
};
`,
);
for (let f = 0; f < files; f++) {
  const slow = next() < 0.15;
  const count = 2 + Math.floor(next() * 9);
  const name = `m${String(f).padStart(3, "0")}`;
  const cases = Array.from({ length: count }, (_, k) => {
    const ms = pick(slow ? slowWeights : unitWeights);
    return `  test("case ${k} (${ms} ms)", async () => {\n    expect((await work(${ms})).length).toBe(64);\n  });\n`;
  });
  writeFileSync(`tests/${name}.test.js`, `const work = require("./work");\n\ndescribe("${name}", () => {\n${cases.join("\n")}});\n`);
}
