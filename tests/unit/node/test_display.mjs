import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const model = vm.createContext({});
vm.runInContext(readFileSync(new URL("../../../src/display/DisplayModel.js", import.meta.url), "utf8"), model);
const laptop = { name: "eDP-2" };
const external = { name: "DP-3" };
const screens = [laptop, external];

assert.equal(model.screenFor(screens, "follow", "DP-3"), external);
assert.equal(model.screenFor(screens, "follow", "eDP-2"), laptop);
assert.equal(model.screenFor(screens, "DP-3", "eDP-2"), external);
assert.equal(model.screenFor([laptop], "DP-3", "eDP-2"), laptop);
assert.equal(model.screenFor(screens, "DP-3", "eDP-2"), external);
assert.equal(model.screenFor(screens, "missing", "DP-3"), external);
assert.equal(model.screenFor(screens, "follow", "missing"), laptop);
assert.equal(model.screenFor([], "DP-3", "DP-3"), null);
for (const input of ["", "{", "null", "[]", "4", '"DP-3"', '{"style":false,"display":{}}']) {
  const preferences = model.preferences(input);
  assert.equal(preferences.style, "island");
  assert.equal(preferences.display, "follow");
}
assert.equal(model.preferences('{"style":"notch"}').display, "follow");
assert.equal(model.preferences('{"display":"DP-3"}').display, "DP-3");
assert.equal(model.preferences('{"display":"disconnected"}').display, "disconnected");
assert.equal(model.preferences('{"futureSetting":true}').futureSetting, true);
for (const value of ["", "a\n", "\x00", "x".repeat(129), [], null]) {
  assert.equal(model.validDisplay(value), false);
}
assert.equal(model.validDisplay('<img src="https://example.invalid">'), true);
console.log("PASS: focus changes, fixed display, disconnect/reconnect, no displays, legacy and malformed preferences");
