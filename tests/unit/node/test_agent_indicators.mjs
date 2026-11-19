import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const model = require('../../../src/shell/IslandModel.js');
const cluster = model.consolidateAgents([
  {provider: 'codex', sessionId: '1', phase: 'ready'},
  {provider: 'codex', sessionId: '2', phase: 'working'},
  {provider: 'antigravity', sessionId: '3', phase: 'waiting'},
  {provider: 'opencode', sessionId: '4', phase: 'offline'}
]);
assert.deepEqual(model.agentProviders(cluster.agents), ['antigravity', 'codex']);
assert.deepEqual(model.agentProviders([]), []);
assert.equal(model.compactLayout({music: {active: true}, contentWidths: {music: 100}, agentIndicatorWidth: 40}).width, 140);
assert.equal(model.compactLayout({music: {active: true}, contentWidths: {music: 300}, agentIndicatorWidth: 40, availableWidth: 320}).width, 320);
console.log('Agent indicators: passed');
