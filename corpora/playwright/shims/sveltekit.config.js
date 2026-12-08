import upstream from "./playwright.upstream.config.js";

export default {
  ...upstream,
  testDir: "test/playwright",
  globalSetup: "./bench.setup.js",
  workers: Number(process.env.KIT_E2E_WORKERS || 4),
  use: { ...upstream.use, channel: undefined },
  projects: upstream.projects
    .filter((project) => project.use.javaScriptEnabled)
    .map((project) => ({ ...project, name: "chromium" })),
};
