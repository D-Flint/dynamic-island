// Verifies OsdModel.js state normalization for on-screen display progress,
// value clamping, malformed duration/max fallbacks, and icon mapping.
import assert from "node:assert/strict";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const model = require("../../../src/shell/OsdModel.js");

// Verify normal progress formatting, [0, max] clamping, and malformed numeric fallbacks.
const volume = model.stateForShow("volume-high", "", "62", "100", "", "1400");
assert.equal(volume.message, "62%");
assert.equal(volume.value, 62);
assert.equal(volume.duration, 1400);
assert.equal(model.stateForShow("brightness", "", "200", "100", "", "1").message, "100%");
assert.equal(model.stateForShow("brightness", "", "-3", "100", "", "1").value, 0);
assert.equal(model.stateForShow("", "Status text", "50", "100", "", "bad").hasProgress, false);
assert.equal(model.stateForShow("", "", "bad", "100", "", "bad").duration, 1200);
const malformedMax = model.stateForShow("volume", "", "50", "invalid", "", "1200");
assert.equal(malformedMax.maxValue, 100, "invalid maximum falls back to 100");
assert.equal(malformedMax.message, "50%");
assert.equal(model.stateForShow("", "", "50", "0", "", "1").maxValue, 1);
// Verify mapped glyph icons and passthrough for custom icon names.
assert.equal(model.iconFor("volume-muted"), "");
assert.equal(model.iconFor("custom-icon"), "custom-icon");
console.log("PASS: OSD progress, bounds, malformed values, message and icons");
