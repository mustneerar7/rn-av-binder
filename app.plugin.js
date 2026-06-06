const { withPlugins } = require("@expo/config-plugins");

/**
 * Expo Config Plugin for rn-av-binder.
 * Pass-through: native linking is handled automatically by Expo Modules autolinking.
 * Exists to satisfy app.json `plugins` array and allow future native config modifications.
 */
module.exports = (config) => withPlugins(config, []);
