// Verifies IslandModel agent consolidation, shared provider capacity windows,
// quota observation ordering, expiry status, session disambiguation, and compact width.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
// Load IslandModel.js into an isolated VM context (matching QML .pragma library scope).
const m = vm.createContext({});
vm.runInContext(readFileSync(new URL('../../../src/shell/IslandModel.js', import.meta.url), 'utf8'), m);
// Synthetic quota report and agent session builders for consolidation tests.
const now = Date.parse('2026-11-11T12:00:00Z');
const report = (used, observedAt, extra = {}) => ({window:'5h', source:'Provider reading', usedPercent:used, observedAt, ...extra});
const agent = (id, limits, phase='working', provider='codex', name='') => ({provider, providerLabel:provider, sessionId:id, phase, metadata:{name, limits}});
// Verify shared capacity picks the newest observation and keeps explicit primary selection separate from inspection.
let rows = [agent('a', [report(12,'2026-11-11T10:00:00Z')]), agent('b', [report(42,'2026-11-11T11:00:00Z', {source:'New reading', resetAt:'2026-11-11T13:00:00Z'})]), agent('c', [report(99,'2026-11-11T11:30:00Z')], 'offline'), agent('d',[report(20,'2026-11-11T09:00:00Z')], 'ready','opencode')];
let c=m.consolidateAgents(rows,'codex\0a',now);
assert.equal(c.capacities.length,2); assert.equal(c.total,3);
assert.equal(c.capacities[0].sessionCount,2);
assert.equal(c.capacities[0].windows[0].usedPercent,42);
assert.equal(c.capacities[0].windows[0].source,'New reading');
assert.equal(c.capacities[0].windows[0].resetAt,'2026-11-11T13:00:00Z');
assert.equal(c.primary.sessionId,'a');
assert.equal(m.agentDetail(c,'codex','b').sessionId,'b');
assert.equal(c.primary.sessionId,'a','inspection cannot change following');
assert.equal(m.consolidateAgents(rows.slice(1),'codex\0a',now).primary.missing,true);
// Verify expired reset windows transition to awaiting and drop from compact capacity.
let expired=m.consolidateAgents(rows,'',Date.parse('2026-11-11T13:00:00Z'));
assert.equal(expired.capacities[0].windows[0].status,'awaiting');
assert.equal(m.compactCapacity(expired.capacities,'codex'),null);
// Verify deterministic tie-breaking on legacy reports without observedAt and preference for timestamped reports.
let legacy=[agent('z',[report(3,'')]),agent('a',[report(8,'')])];
assert.equal(m.consolidateAgents(legacy,'',now).capacities[0].windows[0].usedPercent,8);
assert.equal(JSON.stringify(m.consolidateAgents(legacy,'',now).capacities),JSON.stringify(m.consolidateAgents(legacy.reverse(),'',now).capacities));
legacy.push(agent('t',[report(4,'2026-11-11T08:00:00Z')]));
assert.equal(m.consolidateAgents(legacy,'',now).capacities[0].windows[0].usedPercent,4);
// Verify window sorting order and that remainingPercent/allowance never fabricate usedPercent.
const windows=[{window:'monthly',source:'P',remainingAllowance:'10 requests'}, {window:'weekly',source:'P',remainingPercent:12},report(null,'', {resetAt:'2026-11-11T14:00:00Z'}),{source:'P',usedPercent:14}];
c=m.consolidateAgents([agent('1',windows)],'',now);
assert.deepEqual(Array.from(c.capacities[0].windows,q=>q.window),['5h','weekly','monthly','unknown']);
assert.equal(c.capacities[0].windows[1].usedPercent,null,'remaining is not reported usage');
assert.equal(c.capacities[0].windows[2].usedPercent,null,'allowance never invents a meter');
// Reject invalid usage numbers and non-UTC/malformed observation timestamps.
for(const bad of [true,'42',-1,101,NaN,Infinity,{},null]) assert.equal(m.quotaInfo(report(bad,'')).status,'unavailable');
assert.equal(m.quotaInfo(report(10,'not a time')).observedAt,'');
assert.equal(m.quotaInfo(report(10,'2026-11-11T12:00:00')).observedAt,'');
// Verify phase priority sorting, duplicate session label disambiguation, and empty state.
c=m.consolidateAgents(['inactive','ready','interrupted','working','error','waiting'].map(p=>agent(p,[],p)), '',now);
assert.deepEqual(Array.from(c.agents,r=>r.phase),['waiting','error','working','interrupted','ready','inactive']);
const names=[agent('first-12345678',[],'ready','codex','Same'), agent('second-87654321',[],'ready','codex','Same')];
c=m.consolidateAgents(names,'',now);
assert.equal(m.sessionLabel(c.agents[0],c.agents),'Same · 12345678');
assert.equal(m.consolidateAgents([], '',now).capacities.length,0);

// Verify compact layout falls back to clock when idle and reserves one indicator width for active agents.
assert.equal(m.compactLayout({agents:{total:0,activeCount:0,hasSelection:true},availableWidth:360}).visible[0],'clock');
assert.equal(m.compactLayout({agents:{total:2,activeCount:1},agentIndicatorWidth:160,contentWidths:{agents:200}}).width,200,'Agents has one primary work indicator');

console.log('PASS: shared capacity, observation ordering, expiry, honest values, identity, state order and compact layout');
