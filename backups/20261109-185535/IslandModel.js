function clamp(value, min, max) {
  return Math.max(min, Math.min(max, value))
}

function numberOrNull(value) {
  var n = Number(value)
  return typeof value === "number" || (typeof value === "string" && value !== "") ? (isFinite(n) ? n : null) : null
}

function phaseRank(phase) {
  if (phase === "waiting") return 5
  if (phase === "working") return 4
  if (phase === "error" || phase === "interrupted") return 3
  if (phase === "ready") return 2
  if (phase === "inactive") return 1
  return 0
}

function needsAttention(phase) {
  return phase === "waiting" || phase === "error"
}

function agentSnapshot(input) {
  var row = input && typeof input === "object" ? input : {}
  var phase = typeof row.phase === "string" ? row.phase : "offline"
  var sessionId = typeof row.sessionId === "string" ? row.sessionId : (typeof row.threadId === "string" ? row.threadId : "")
  return {
    provider: typeof row.provider === "string" ? row.provider : "",
    providerLabel: typeof row.providerLabel === "string" && row.providerLabel ? row.providerLabel : (typeof row.provider === "string" ? row.provider : ""),
    sessionId: sessionId,
    threadId: typeof row.threadId === "string" ? row.threadId : sessionId,
    phase: phase,
    title: typeof row.title === "string" ? row.title.slice(0, 180) : "",
    attention: needsAttention(phase),
    quota: quotaInfo(row.quota)
  }
}

function quotaInfo(value) {
  // Hard requirement: never fabricate quota/rate-limit data.
  if (!value || typeof value !== "object") return { status: "unavailable" }
  var used = numberOrNull(value.usedPercent)
  var remaining = numberOrNull(value.remainingPercent)
  var resetAt = typeof value.resetAt === "string" ? value.resetAt : ""
  var source = typeof value.source === "string" ? value.source : ""
  if (used === null && remaining === null && !resetAt) return { status: "unavailable", source: source }
  return {
    status: "available",
    usedPercent: used === null ? null : clamp(Math.round(used), 0, 100),
    remainingPercent: remaining === null ? null : clamp(Math.round(remaining), 0, 100),
    resetAt: resetAt,
    window: typeof value.window === "string" ? value.window : "5h",
    source: source
  }
}

function consolidateAgents(snapshots, selectedKey) {
  var rows = []
  for (var i = 0; i < (snapshots || []).length; i++) rows.push(agentSnapshot(snapshots[i]))
  rows.sort(function(a, b) {
    var ar = phaseRank(a.phase), br = phaseRank(b.phase)
    if (ar !== br) return br - ar
    if (a.providerLabel !== b.providerLabel) return a.providerLabel < b.providerLabel ? -1 : 1
    return a.sessionId < b.sessionId ? -1 : a.sessionId > b.sessionId ? 1 : 0
  })
  var attention = rows.filter(function(r) { return r.attention && r.phase !== "offline" })
  var active = rows.filter(function(r) { return r.phase === "working" || r.phase === "waiting" })
  var primary = null
  for (var j = 0; j < rows.length; j++) {
    if (selectedKey && rows[j].provider + "\0" + rows[j].sessionId === selectedKey) { primary = rows[j]; break }
  }
  if (!primary) primary = attention[0] || active[0] || rows.find(function(r) { return r.phase !== "offline" }) || rows[0] || null
  return {
    total: rows.length,
    activeCount: active.length,
    attentionCount: attention.length,
    agents: rows,
    primary: primary,
    summary: primary ? {
      providerLabel: primary.providerLabel,
      phase: primary.phase,
      title: primary.title,
      attentionCount: attention.length,
      total: rows.length,
      quota: primary.quota
    } : null
  }
}

function priorityFor(urgency, actionable, critical) {
  if (critical) return "critical"
  if (actionable) return "action"
  if (urgency === 2) return "important"
  if (urgency === 0) return "silent"
  return "informational"
}

function durationForPriority(priority) {
  if (priority === "critical" || priority === "action") return 0
  if (priority === "important") return 4000
  if (priority === "informational") return 3000
  return 0
}

function notificationEvent(row) {
  var urgency = row && typeof row.urgency === "number" ? row.urgency : 1
  var hasActions = !!(row && (row.actions && row.actions.length || row.execActions && row.execActions !== "[]" && row.execActions !== ""))
  var explicitAction = row && row.actionRequired === true
  var priority = priorityFor(urgency, explicitAction || (urgency === 2 && hasActions), row && row.critical === true)
  return {
    key: row && row.key ? String(row.key) : "",
    app: row && row.app ? String(row.app) : "",
    summary: row && row.summary ? String(row.summary) : "",
    priority: priority,
    duration: durationForPriority(priority),
    persistent: priority === "critical" || priority === "action",
    silent: priority === "silent",
    groupKey: row && (row.groupKey || row.app) ? String(row.groupKey || row.app) : ""
  }
}

function groupNotifications(events, windowSeconds) {
  var windowMs = (windowSeconds || 4) * 1000
  var groups = []
  var byKey = {}
  for (var i = 0; i < (events || []).length; i++) {
    var event = notificationEvent(events[i])
    if (event.silent) continue
    var ts = numberOrNull(events[i].ts)
    var g = byKey[event.groupKey]
    if (g && ts !== null && g._lastTs !== null && Math.abs(ts - g._lastTs) * 1000 <= windowMs) {
      g.count++
      g.keys.push(event.key)
      g.priority = priorityRank(event.priority) > priorityRank(g.priority) ? event.priority : g.priority
      g.summary = g.count + " updates from " + (event.app || "apps")
      g._lastTs = ts
    } else {
      g = { groupKey: event.groupKey, app: event.app, summary: event.summary, priority: event.priority, count: 1, keys: [event.key], _lastTs: ts }
      groups.push(g)
      byKey[event.groupKey] = g
    }
  }
  return groups.map(function(g) { return { groupKey: g.groupKey, app: g.app, summary: g.summary, priority: g.priority, count: g.count, keys: g.keys } })
}

function priorityRank(priority) {
  return { critical: 4, action: 3, important: 2, informational: 1, silent: 0 }[priority] || 0
}

function clusterActivities(input) {
  var state = input && typeof input === "object" ? input : {}
  var pills = []
  var overflow = []
  if (state.notification && state.notification.active) pills.push({ kind: "notification", weight: 120, transient: true })
  if (state.music && state.music.active) pills.push({ kind: "music", weight: 100 })
  if (state.agents && state.agents.total > 0) pills.push({ kind: "agents", weight: 90 + (state.agents.attentionCount || 0) * 2 })
  if (state.timer && state.timer.active) pills.push({ kind: "timer", weight: 60 })
  var max = typeof state.maxVisible === "number" ? state.maxVisible : 2
  // Transient notification can temporarily take a slot but must not evict persistent
  // activity identity permanently; keep top persistent activities plus notification.
  pills.sort(function(a, b) { return b.weight - a.weight })
  var visible = pills.slice(0, max)
  for (var i = 0; i < pills.length; i++) {
    if (visible.indexOf(pills[i]) < 0) overflow.push(pills[i].kind)
  }
  return { visible: visible.map(function(p) { return p.kind }), overflow: overflow }
}

function agentDetail(cluster, provider, sessionId) {
  var rows = cluster && cluster.agents ? cluster.agents : []
  for (var i = 0; i < rows.length; i++) {
    if (rows[i].provider === provider && rows[i].sessionId === sessionId) return rows[i]
  }
  return cluster && cluster.primary ? cluster.primary : null
}

function panelTargets(category, pinnedCount) {
  // Design targets from spec; callers clamp to screen.
  var count = pinnedCount > 1 ? 2 : 1
  if (category === "music") return { width: 450, height: 420, count: count }
  if (category === "agents") return { width: 500, height: 440, count: count }
  if (category === "notifications") return { width: 400, height: 420, count: 1 }
  return { width: 420, height: 360, count: 1 }
}

function mergeNotificationQueue(current, incoming, maxItems) {
  var out = (current || []).slice()
  var next = notificationEvent(incoming)
  if (next.silent) return out
  for (var i = 0; i < out.length; i++) {
    if (out[i].key && out[i].key === next.key) {
      out[i] = Object.assign({}, out[i], next, { read: out[i].read })
      return out.slice(0, maxItems || 40)
    }
  }
  out.unshift(Object.assign({ read: false, ts: numberOrNull(incoming && incoming.ts) }, next))
  return out.slice(0, maxItems || 40)
}

if (typeof module !== "undefined") {
  module.exports = {
    agentSnapshot: agentSnapshot,
    consolidateAgents: consolidateAgents,
    quotaInfo: quotaInfo,
    notificationEvent: notificationEvent,
    groupNotifications: groupNotifications,
    clusterActivities: clusterActivities,
    priorityFor: priorityFor,
    agentDetail: agentDetail,
    panelTargets: panelTargets,
    mergeNotificationQueue: mergeNotificationQueue
  }
}
