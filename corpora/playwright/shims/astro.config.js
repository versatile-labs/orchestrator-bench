import upstream from "./playwright.upstream.config.js";

export default {
  ...upstream,
  projects: upstream.projects.map((project) => ({
    ...project,
    name: "chromium",
    use: { ...project.use, channel: undefined },
  })),
};
