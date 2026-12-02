// Verifies agentProviders active filtering/sorting and compact layout width reservation
// when agent status indicators accompany another compact activity such as music.
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const model = require('../../../src/shell/IslandModel.js');
// Build a mixed-phase agent cluster to test active provider filtering and alphabetical sorting.
const cluster = model.consolidateAgents([
  {provider: 'codex', sessionId: '1', phase: 'ready'},
  {provider: 'codex', sessionId: '2', phase: 'working'},
  {provider: 'antigravity', sessionId: '3', phase: 'waiting'},
  {provider: 'opencode', sessionId: '4', phase: 'offline'}
]);
// Verify active provider list excludes ready/offline and compactLayout reserves indicator width within availableWidth.
assert.deepEqual(model.agentProviders(cluster.agents), ['antigravity', 'codex']);
assert.deepEqual(model.agentProviders([]), []);
assert.equal(model.compactLayout({music: {active: true}, contentWidths: {music: 100}, agentIndicatorWidth: 40}).width, 140);
assert.equal(model.compactLayout({music: {active: true}, contentWidths: {music: 300}, agentIndicatorWidth: 40, availableWidth: 320}).width, 320);
console.log('Agent indicators: passed');
