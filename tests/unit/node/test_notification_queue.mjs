import assert from "node:assert/strict";
import { createRequire } from "node:module";

const model = createRequire(import.meta.url)("../../../src/shell/IslandModel.js");
const now = Date.now() / 1000;

const severity = ["silent", "informational", "important", "action", "critical"];
for (let i = 0; i < severity.length; i++) {
  const notice = model.notificationEvent({key: String(i), priority: severity[i]});
  assert.equal(notice.silent, severity[i] === "silent");
  assert.equal(notice.persistent, severity[i] === "action" || severity[i] === "critical");
  assert.equal(notice.duration, [0, 3000, 4000, 8000, 8000][i]);
}
const sanitized = model.notificationEvent({key: "k\u202eX", summary: "a\n" + "x".repeat(600), count: 10000});
assert.equal(sanitized.key, "k X");
assert.equal(sanitized.summary.length, 500);
assert(!sanitized.summary.includes("\n"));
assert.equal(sanitized.count, 99);

let queue = [];
for (let i = 0; i < 45; i++) {
  queue = model.mergeNotificationQueue(queue, {key: `notice-${i}`, summary: `Notice ${i}`, ts: now + i}, 40);
}
assert.equal(queue.length, 40);
assert.equal(queue[0].key, "notice-44");
assert.equal(queue.at(-1).key, "notice-5");
assert(queue.every((item, index) => index === 0 || queue[index - 1].ts >= item.ts));

queue[0].read = true;
queue[0].acknowledged = true;
queue = model.mergeNotificationQueue(queue, {key: "notice-44", summary: "Replacement", critical: true, ts: now + 50}, 40);
assert.equal(queue.filter(item => item.key === "notice-44").length, 1);
assert.equal(queue[0].summary, "Replacement");
assert.equal(queue[0].priority, "critical");
assert.equal(queue[0].read, true);
assert.equal(queue[0].acknowledged, true);

const stale = model.notificationEvent({key: "old", ts: now - 86401});
const fresh = model.mergeNotificationQueue([stale], {key: "new", ts: now}, 40);
assert.deepEqual(fresh.map(item => item.key), ["new"]);
assert.deepEqual(model.mergeNotificationQueue(fresh, {summary: "missing key"}, 40), fresh);

const grouped = model.groupNotifications([
  {key: "a", app: "Build", groupKey: "build", summary: "One", ts: now, urgency: 1},
  {key: "b", app: "Build", groupKey: "build", summary: "Two", ts: now + 3, critical: true},
  {key: "c", app: "Build", groupKey: "build", summary: "Later", ts: now + 10, urgency: 1},
  {key: "d", app: "Other", groupKey: "other", summary: "Silent", ts: now, urgency: 0}
], 4);
assert.equal(grouped.length, 2);
assert.equal(grouped[0].count, 2);
assert.equal(grouped[0].priority, "critical");
assert.deepEqual(grouped[0].keys, ["a", "b"]);
assert.equal(grouped[1].count, 1);

// A restore batches a daemon burst once and never republishes identical rows.
const daemonRows = [
  {key: "latest", summary: "New history", app: "Build", ts: now - 1},
  {key: "latest", summary: "Stale duplicate", app: "Build", ts: now - 2},
  {key: "older", summary: "Previous history", app: "Build", ts: now - 3},
  {key: "expired", summary: "Expired history", ts: now - 86400},
];
const localPreview = model.notificationEvent({key: "local", summary: "Local preview", ts: now, transient: true});
const restored = model.reconcileNotificationHistory([localPreview], daemonRows, {}, now);
assert.deepEqual(restored.map(item => item.key), ["local", "latest", "older"]);
assert.equal(restored[0], localPreview);
assert.equal(restored[1].summary, "New history");
assert.equal(restored[1].count, 2);
assert.equal(model.reconcileNotificationHistory(restored, daemonRows, {}, now), restored);

// A file read after startup hydration preserves current rows and applies only
// the persisted flags. The next daemon replay must keep those flags and count.
const afterRead = model.reconcileNotificationHistory(restored, [], {latest: {read: true, acknowledged: true}}, now);
assert.equal(afterRead[0], localPreview);
assert.equal(afterRead[1].read, true);
assert.equal(afterRead[1].acknowledged, true);
assert.equal(model.reconcileNotificationHistory(afterRead, daemonRows, {}, now), afterRead);
const localNewer = model.mergeNotificationQueue(afterRead, {key: "latest", summary: "Newer live update", ts: now + 1, count: 2});
assert.equal(model.reconcileNotificationHistory(localNewer, daemonRows, {}, now), localNewer);
assert.deepEqual(model.reconcileNotificationHistory(afterRead, [], {}, now + 86400), []);

console.log("PASS: notification queue bounds, grouping, batched replay, read state and retention");
