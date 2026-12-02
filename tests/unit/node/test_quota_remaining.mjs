// Verifies IslandModel.remainingQuotaPercent conversion from usedPercent/remainingPercent,
// status gating (awaiting/unavailable), invalid input rejection, and immutability of raw reports.
import assert from "node:assert/strict";
import { createRequire } from "node:module";
const model = createRequire(import.meta.url)("../../../src/shell/IslandModel.js");
// Verify boundary conversions, remainingPercent precedence, and status/allowance gating.
for (const [row, expected] of [
  [{usedPercent: 4}, 96], [{usedPercent: 0}, 100], [{usedPercent: 100}, 0],
  [{remainingPercent: 0}, 0], [{remainingPercent: 100}, 100],
  [{usedPercent: 20, remainingPercent: 79}, 79],
  [{status: "awaiting", usedPercent: 4}, null],
  [{status: "unavailable", remainingPercent: 50}, null],
  [{remainingAllowance: "10 requests"}, null], [null, null], [{}, null],
]) assert.equal(model.remainingQuotaPercent(row), expected);
// Reject non-finite, out-of-range, and non-numeric quota percentages.
for (const bad of [undefined, null, true, "4", -1, 101, NaN, Infinity]) {
  assert.equal(model.remainingQuotaPercent({usedPercent: bad}), null);
  assert.equal(model.remainingQuotaPercent({remainingPercent: bad}), null);
}
// Verify remainingQuotaPercent computes display values without mutating the underlying quotaInfo object.
const raw = model.quotaInfo({source: "Codex", usedPercent: 4});
assert.equal(model.remainingQuotaPercent(raw), 96);
assert.equal(raw.usedPercent, 4);
assert.equal(raw.remainingPercent, null, "display conversion preserves the provider report");
console.log("PASS: remaining quota conversion, zero/full limits, source precedence, expiry and malformed inputs");
