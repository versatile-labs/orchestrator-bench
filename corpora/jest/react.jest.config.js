process.env.NODE_ENV ??= "development";
process.env.RELEASE_CHANNEL ??= "stable";
module.exports = require("./scripts/jest/config.source.js");
