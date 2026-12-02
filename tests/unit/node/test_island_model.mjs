// Verifies IslandModel agent consolidation, honest quota normalization, compact activity
// clustering/priority policies, bounded layout geometry, and snapshot deduplication.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

// Load IslandModel.js into an isolated VM context matching QML library execution.
const model = vm.createContext({});
vm.runInContext(readFileSync(new URL("../../../src/shell/IslandModel.js", import.meta.url), "utf8"), model);

// Verify explicit session selection vs. automatic attention-first selection.
const agents = model.consolidateAgents([
  { provider: "opencode", providerLabel: "OpenCode", sessionId: "a", phase: "ready", title: "done" },
  { provider: "commandcode", providerLabel: "Command Code", sessionId: "b", phase: "waiting", title: "needs answer" },
  { provider: "antigravity", providerLabel: "Antigravity", sessionId: "c", phase: "working", title: "running tests" },
], "opencode\u0000a");
assert.equal(agents.total, 3);
assert.equal(agents.attentionCount, 1);
assert.equal(agents.primary.provider, "opencode", "explicit selection wins");
assert.equal(model.consolidateAgents([{ provider: "x", providerLabel: "X", sessionId: "1", phase: "working" }, { provider: "y", providerLabel: "Y", sessionId: "2", phase: "waiting" }]).primary.phase, "waiting", "attention outranks work when auto-selecting");

// Verify overviewWindows deduplication by window kind and strict quotaInfo validation.
const quota = model.quotaInfo(undefined);
assert.deepEqual(Array.from(model.overviewWindows([
  {window: "3p-weekly"}, {window: "unknown"}, {window: "3p-5h"},
  {window: "other-5h", observedAt: "2026-11-12T10:00:00Z"}
]), q => q.window), ["other-5h", "3p-weekly"], "overview selects at most one reported window of each kind");
assert.equal(model.overviewWindows([{window: "unknown"}]).length, 0, "unspecified windows are not guessed");
assert.equal(quota.status, "unavailable");
assert.equal(model.quotaInfo({ usedPercent: 42.6, remainingPercent: 57.4, resetAt: "2026-11-09T20:00:00Z", source: "provider" }).status, "available");
assert.equal(model.quotaInfo({ usedPercent: 42.6, source: "provider" }).usedPercent, 43);
assert.equal(model.quotaInfo({}).status, "unavailable", "no fabricated data");

// Verify compact activity clustering overflow, notification priority, detail lookup, and panel width targets.
const cluster = model.clusterActivities({ music: { active: true }, agents: { total: 5, attentionCount: 1 }, timer: { active: true }, maxVisible: 2 });
assert.deepStrictEqual([...cluster.visible], ["agents", "music"]);
assert.deepStrictEqual([...cluster.overflow], ["timer"]);

const clusterWithNotif = model.clusterActivities({ notification: { active: true }, music: { active: true }, agents: { total: 1, attentionCount: 0 }, maxVisible: 2 });
assert.equal(clusterWithNotif.visible.includes("notification"), true);
assert.equal(clusterWithNotif.visible.length, 2);

const detail = model.agentDetail(agents, "opencode", "a");
assert.equal(detail.sessionId, "a");
assert.equal(model.panelTargets("agents", 2).width, 500);

console.log("PASS: agent consolidation, honest quota, compact cluster/overflow, detail/targets");

// Verify recency, preferredCategory, userOrdered, and attention precedence across compact layout widths.
const policyInput = { music: { active: true }, agents: {total: 5, activeCount: 1, attentionCount: 0}, timer: {active: true} };
const getKinds = (s) => [...model.clusterActivities(s).visible];
assert.deepEqual(getKinds({...policyInput, recency: {music: 10, agents: 20, timer: 30}}), ["timer", "agents"]);
assert.deepEqual(getKinds({...policyInput, preferredCategory: "music", recency: {agents: 20, timer: 30}}), ["music", "timer"]);
assert.deepEqual(getKinds({...policyInput, userOrdered: true, categoryOrder: ["agents", "music", "timer"], recency: {timer: 100}}), ["agents", "music"]);
assert.deepEqual(getKinds({...policyInput, preferredCategory: "music", agents: {total: 5, attentionCount: 1}}), ["agents", "music"]);
// Verify bounded compact width/positions across viewport sizes and horizontal edge placement.
for (const availableWidth of [140, 200, 320, 360, 500, 629, 630, 700, 1080, 2560]) {
  const layout = model.compactLayout({...policyInput, availableWidth});
  assert(layout.width <= Math.min(700, availableWidth), `cluster exceeds ${availableWidth}`);
  assert.equal(layout.visible.length, 1);
  assert.equal(layout.visible.length + layout.overflow.length, 3);
  for (const [kind, width] of Object.entries(layout.widths)) {
    assert(width > 0);
    assert(layout.positions[kind] + width <= layout.width);
  }
  assert(!layout.widths.bell && !layout.widths.configuration);
}
const two = model.compactLayout({music: {active: true}, agents: {total: 5, activeCount: 1}, availableWidth: 700});
assert.deepEqual([...two.visible], ["music"]);
assert.equal(two.overflow.length, 1);
assert.equal(two.widths.music, 220);
assert.deepEqual([...model.compactLayout({availableWidth: 700}).visible], ["clock"]);
assert.deepEqual([...model.compactLayout({notification: {active: true}, music: {active: true}, availableWidth: 700}).visible], ["notification"]);
assert.equal(model.placedX("left", 1080, 700), 8);
assert.equal(model.placedX("right", 1080, 700), 372);
assert.equal(model.placedX("center", 1080, 700), 190);
console.log("PASS: attention/preference/recency/order policy, bounded layout, narrow overflow and placement");

// Verify duplicate/offline snapshots do not inflate live totals, missing selections stay distinct,
// and literal/unattributed quota fields are never coerced or fabricated.
const honest = model.consolidateAgents([
  { provider: "x", sessionId: "alive", phase: "working", metadata: {action: "Running tests", activity: "executing", limits: [
    {window: "weekly", usedPercent: 75, source: "Provider weekly"},
    {usedPercent: 11, source: "Unspecified provider window"}
  ]}},
  { provider: "x", sessionId: "expired", phase: "offline", metadata: {action: "Old action", limits: [{window: "5h", usedPercent: 50, source: "Expired"}]}},
  { provider: "x", sessionId: "alive", phase: "working" }, // duplicate observer
  {phase: "working"},
], "x\0expired");
assert.equal(honest.total, 1, "disconnected and duplicate snapshots never inflate live count");
assert.equal(honest.disconnectedCount, 1);
assert.equal(honest.primary.sessionId, "expired", "explicit selection survives disconnect");
assert.equal(honest.primary.action, "");
assert.equal(honest.primary.quota.status, "unavailable");
assert.equal(honest.agents[0].quota.status, "unavailable", "weekly and unspecified windows are never 5-hour data");
assert.equal(honest.agents[0].limits[1].window, "unknown");
const missing = model.agentDetail(honest, "x", "deleted");
assert.equal(missing.sessionId, "deleted"); assert.equal(missing.phase, "offline"); assert.equal(missing.missing, true);
assert.equal(model.consolidateAgents(honest.agents, "x\0deleted").primary.sessionId, "deleted");
assert.equal(model.agentSnapshot({provider: "x", sessionId: "1", phase: "invented"}).phase, "offline");
for (const invalid of [NaN, Infinity, -1, 101, true, "50"]) {
  assert.equal(model.quotaInfo({source: "Provider", window: "5h", usedPercent: invalid}).status, "unavailable");
}
assert.equal(model.quotaInfo({usedPercent: 50, window: "5h"}).status, "unavailable", "source is required");
assert.equal(model.quotaInfo({source: "Provider", resetAt: "tomorrow"}).status, "unavailable");
const reported = model.agentSnapshot({provider: "x", sessionId: "1", phase: "working", metadata: {
  action: "<img src='https://invalid'>", model: "Reported model", tool: "tests", activity: "thinking",
  limits: [{source: "Provider", window: "5h", usedPercent: 21, remainingPercent: 72}]
}});
assert.equal(reported.action, "<img src='https://invalid'>", "literal text is preserved for PlainText sinks");
assert.equal(reported.quota.remainingPercent, 72, "never derive one quota value from another");
assert.equal(reported.activity, "thinking");
console.log("PASS: live-only counts, deduplication, exact disconnected/missing selection, opt-in context and separate attributed windows");
