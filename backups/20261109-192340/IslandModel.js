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

// Category policy is independent of the selected expanded view. Heartbeats must
// not change recency; the caller records only meaningful activity transitions.
function layoutPreferences(input) {
  var p = input && typeof input === "object" ? input : {}
  var order = []
  ;(Array.isArray(p.categoryOrder) ? p.categoryOrder : []).forEach(function(k) {
    if (["music", "agents", "timer"].indexOf(k) >= 0 && order.indexOf(k) < 0) order.push(k)
  })
  ;["music", "agents", "timer"].forEach(function(k) { if (order.indexOf(k) < 0) order.push(k) })
  return {
    placement: ["left", "center", "right"].indexOf(p.placement) >= 0 ? p.placement : "center",
    preferredCategory: ["music", "agents", "timer"].indexOf(p.preferredCategory) >= 0 ? p.preferredCategory : "auto",
    categoryOrder: order,
    userOrdered: p.userOrdered === true,
    reduceMotion: p.reduceMotion === true,
    shortcut: typeof p.shortcut === "string" && /^(off|(?:SUPER \+ )(?:ALT|CTRL) \+ [A-Z])$/.test(p.shortcut) ? p.shortcut : "SUPER + ALT + I"
  }
}

function reorderCategory(order, kind, delta) {
  var next = layoutPreferences({categoryOrder: order}).categoryOrder
  var i = next.indexOf(kind)
  if (i < 0 || (delta !== -1 && delta !== 1)) return next
  var j = clamp(i + delta, 0, next.length - 1)
  next.splice(i, 1); next.splice(j, 0, kind)
  return next
}

function clusterActivities(input) {
  var state = input && typeof input === "object" ? input : {}
  var prefs = layoutPreferences(state)
  var recent = state.recency || {}
  var kinds = []
  if (state.notification && state.notification.active) kinds.push("notification")
  if (state.music && state.music.active) kinds.push("music")
  if (state.agents && state.agents.total > 0) kinds.push("agents")
  if (state.timer && state.timer.active) kinds.push("timer")
  kinds.sort(function(a, b) {
    function urgency(k) {
      if (k === "notification") return 2
      if (k === "agents" && state.agents.attentionCount > 0) return 1
      return 0
    }
    var d = urgency(b) - urgency(a)
    if (d) return d
    if (a === prefs.preferredCategory) return -1
    if (b === prefs.preferredCategory) return 1
    if (!prefs.userOrdered && (recent[a] || 0) !== (recent[b] || 0)) return (recent[b] || 0) - (recent[a] || 0)
    return prefs.categoryOrder.indexOf(a) - prefs.categoryOrder.indexOf(b)
  })
  var max = clamp(typeof state.maxVisible === "number" ? state.maxVisible : 2, 1, 2)
  var visible = kinds.slice(0, max)
  if (prefs.userOrdered) visible.sort(function(a, b) { return prefs.categoryOrder.indexOf(a) - prefs.categoryOrder.indexOf(b) })
  return {visible: visible, overflow: kinds.slice(max), available: kinds}
}

function compactLayout(input) {
  var state = input || {}
  // Bell and configuration always remain reachable, even with no activity.
  var budget = clamp(numberOrNull(state.availableWidth) || 700, 140, 700)
  var policy = Object.assign({}, state, {maxVisible: budget < 630 ? 1 : 2})
  var cluster = clusterActivities(policy)
  var kinds = cluster.visible.slice()
  var overflow = cluster.overflow.slice()
  var widths = {}, positions = {}, x = 0
  var utilityWidth = 36
  var utilityCount = 2 + (overflow.length ? 1 : 0)
  var slots = Math.max(1, kinds.length)
  var room = budget - utilityWidth * utilityCount - 6 * (slots + utilityCount - 1)
  if (!kinds.length) kinds.push("clock")
  var desired = kinds.map(function(k) { return k === "music" ? 280 : k === "agents" ? 320 : k === "notification" ? 340 : k === "clock" ? 140 : 260 })
  var total = desired.reduce(function(a, b) { return a + b }, 0)
  kinds.forEach(function(k, i) {
    widths[k] = Math.max(1, Math.floor(desired[i] * Math.min(1, room / total)))
    positions[k] = x; x += widths[k] + 6
  })
  if (overflow.length) { positions.overflow = x; widths.overflow = utilityWidth; x += utilityWidth + 6 }
  ;["bell", "configuration"].forEach(function(k) { positions[k] = x; widths[k] = utilityWidth; x += utilityWidth + 6 })
  return {visible: kinds, overflow: overflow, available: cluster.available, widths: widths, positions: positions, width: x - 6, budget: budget, narrow: budget < 630}
}

function placedX(placement, surfaceWidth, contentWidth) {
  var margin = 8
  if (placement === "left") return margin
  if (placement === "right") return Math.max(margin, surfaceWidth - contentWidth - margin)
  return Math.max(margin, (surfaceWidth - contentWidth) / 2)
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
    compactLayout: compactLayout,
    layoutPreferences: layoutPreferences,
    reorderCategory: reorderCategory,
    placedX: placedX,
    priorityFor: priorityFor,
    agentDetail: agentDetail,
    panelTargets: panelTargets,
    mergeNotificationQueue: mergeNotificationQueue
  }
}
