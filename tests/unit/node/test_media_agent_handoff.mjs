// Verifies compact layout handoff between active media playback and agent sessions,
// ensuring music stays visible with agent indicator width unless attention, preference, or timers preempt.
import assert from "node:assert/strict";
import { createRequire } from "node:module";
const model = createRequire(import.meta.url)("../../../src/shell/IslandModel.js");

// Reproduce playback -> work -> completion with newer Agents recency each time.
for (const phase of ["working", "ready", "inactive", "interrupted", "offline"]) {
  const agents = model.consolidateAgents([{provider: "codex", sessionId: "test", phase}]);
  const layout = model.compactLayout({
    music: {active: true}, agents,
    recency: {music: 10, agents: 100},
    agentIndicatorWidth: phase === "working" ? 54 : 0,
    musicAgentIndicatorWidth: phase === "working" ? 54 : 0,
    contentWidths: {music: 300}, availableWidth: 360,
  });
  assert.deepEqual(layout.visible, ["music"], phase);
  assert.deepEqual(layout.overflow, phase === "working" ? ["agents"] : []);
  assert.equal(layout.width, phase === "working" ? 354 : 300);
}
// Verify attention, explicit preference, paused playback, notifications, events, and timer recency overrides.
const playback = {music: {active: true}, agents: {total: 1, activeCount: 1}, recency: {music: 10, agents: 100}};
assert.deepEqual(model.compactLayout({...playback, agents: {total: 1, attentionCount: 1}}).visible, ["agents"], "attention still takes priority");
assert.deepEqual(model.compactLayout({...playback, preferredCategory: "agents"}).visible, ["agents"], "explicit preference still applies");
assert.deepEqual(model.compactLayout({...playback, music: {active: false}}).visible, ["agents"], "paused playback yields to agents");
assert.deepEqual(model.compactLayout({...playback, notification: {active: true}}).visible, ["notification"]);
assert.deepEqual(model.compactLayout({...playback, event: {active: true}}).visible, ["event"]);
assert.deepEqual(model.compactLayout({...playback, timer: {active: true}, recency: {music: 10, agents: 100, timer: 20}}).visible, ["timer"], "timer recency is preserved");
console.log("PASS: music/agent work and completion handoff, indicator width, attention, preferences and event priority");
