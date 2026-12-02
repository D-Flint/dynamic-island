// Verifies that idle agent sessions yield the compact island back to the clock
// (or higher-priority music/timers) while remaining inspectable and preserving follower selection.
import assert from "node:assert/strict";
import { createRequire } from "node:module";
const model = createRequire(import.meta.url)("../../../src/shell/IslandModel.js");

// Synthetic agent session and compactLayout helper matching shell indicator width rules.
const session = (phase, provider = "codex") => ({provider, sessionId: provider, phase});
function layout(agents, extra = {}) {
  const providers = model.agentProviders(model.compactAgents(agents.agents));
  return model.compactLayout({
    agents, agentIndicatorWidth: providers.length * 38,
    contentWidths: {clock: 150, agents: 200, music: 220},
    recency: {agents: 100}, ...extra,
  });
}

// Keep the same open session and follower through successive turn transitions.
for (const phase of ["inactive", "working", "ready", "working", "waiting", "ready", "error", "interrupted", "offline"]) {
  const agents = model.consolidateAgents([session(phase)], "codex\0codex");
  const active = ["working", "waiting", "error"].includes(phase);
  assert.equal(agents.primary.phase, phase, "following retains the real lifecycle");
  assert.equal(agents.total, phase === "offline" ? 0 : 1, "idle sessions remain inspectable");
  assert.deepEqual(layout(agents).visible, [active ? "agents" : "clock"], phase);
  assert.deepEqual(layout(agents, {preferredCategory: "agents"}).visible, [active ? "agents" : "clock"], "preference cannot keep idle agents compact");
  assert.deepEqual(model.compactAgents(agents.agents).map(row => row.phase), active ? [phase] : []);
  if (!active) {
    assert.equal(layout(agents).width, 150, "idle providers leave a plain clock without extra icon space");
    assert.deepEqual(layout(agents).available, []);
    assert.deepEqual(layout(agents, {music: {active: true}}).visible, ["music"]);
    assert.deepEqual(layout(agents, {timer: {active: true}}).visible, ["timer"]);
  }
}

// Multiple idle sessions return compact view to clock, while another working provider still surfaces unless preempted.
const idle = model.consolidateAgents([session("ready"), session("inactive", "opencode")]);
assert.equal(idle.total, 2);
assert.deepEqual(layout(idle).visible, ["clock"], "multiple open idle providers return to clock");
const mixed = model.consolidateAgents([session("ready"), session("working", "opencode")], "codex\0codex");
assert.equal(mixed.total, 2);
assert.deepEqual(layout(mixed).visible, ["agents"], "another working session still surfaces while following idle Codex");
assert.deepEqual(model.agentProviders(model.compactAgents(mixed.agents)), ["opencode"]);
assert.deepEqual(layout(mixed, {notification: {active: true}}).visible, ["notification"]);
assert.deepEqual(layout(mixed, {event: {active: true}}).visible, ["event"]);
console.log("PASS: open idle sessions return to clock, lifecycle/resume, follow/preference, clean provider indicators and activity priority");
