function clamp(value, min, max) {
  return Math.max(min, Math.min(max, value))
}

function numberOrNull(value) {
  var n = Number(value)
  return typeof value === "number" || (typeof value === "string" && value !== "") ? (isFinite(n) ? n : null) : null
}

function phaseRank(phase) {
  if (phase === "waiting") return 5
  if (phase === "error") return 4
  if (phase === "working") return 3
  if (phase === "interrupted") return 2.5
  if (phase === "ready") return 2
  if (phase === "inactive") return 1
  return 0
}

function needsAttention(phase) {
  return phase === "waiting" || phase === "error"
}

function compactAgents(rows) {
  return (rows || []).filter(function(row) {
    return row.phase === "working" || needsAttention(row.phase)
  })
}

function agentProviders(rows) {
  var providers = []
  ;(rows || []).forEach(function(row) {
    if (row && row.phase !== "offline" && row.provider && providers.indexOf(row.provider) < 0)
      providers.push(row.provider)
  })
  return providers.sort()
}

function agentSnapshot(input) {
  var row = input && typeof input === "object" ? input : {}
  var phase = ["working", "waiting", "ready", "error", "interrupted", "inactive", "offline"].indexOf(row.phase) >= 0 ? row.phase : "offline"
  var sessionId = typeof row.sessionId === "string" ? row.sessionId : (typeof row.threadId === "string" ? row.threadId : "")
  var meta = row.metadata && typeof row.metadata === "object" && phase !== "offline" ? row.metadata : {}
  var limits = Array.isArray(meta.limits) ? meta.limits.slice(0, 16).map(quotaInfo) : []
  // Legacy telemetry keeps its explicit window too. Unspecified never means 5h.
  if (row.quota && phase !== "offline") limits.push(quotaInfo(row.quota))
  var fiveHour = limits.find(function(q) { return q.window === "5h" && q.status === "available" }) || { status: "unavailable", window: "5h" }
  return {
    provider: typeof row.provider === "string" ? row.provider : "",
    providerLabel: typeof row.providerLabel === "string" && row.providerLabel ? row.providerLabel : (typeof row.provider === "string" ? row.provider : ""),
    sessionId: sessionId,
    threadId: typeof row.threadId === "string" ? row.threadId : sessionId,
    phase: phase,
    title: typeof row.title === "string" ? row.title.slice(0, 180) : "",
    attention: needsAttention(phase),
    quota: fiveHour,
    limits: limits.filter(function(q) { return q.status === "available" }),
    name: displayText(meta.name, 60), model: displayText(meta.model, 80), project: displayText(meta.project, 100),
    action: displayText(meta.action, 160), tool: displayText(meta.tool, 60), context: displayText(meta.context, 160),
    activity: phase === "working" && ["thinking", "executing"].indexOf(meta.activity) >= 0 ? meta.activity : "",
    source: displayText(row.source, 100), disconnected: displayText(row.disconnected, 40),
    timeline: (Array.isArray(row.timeline) ? row.timeline : []).slice(-12).filter(function(e) {
      return e && typeof e.at === "number" && isFinite(e.at) && e.at >= 0 &&
        ["working", "waiting", "ready", "error", "interrupted", "inactive", "offline"].indexOf(e.phase) >= 0
    }).map(function(e) { return {phase: e.phase, action: displayText(e.action, 160), tool: displayText(e.tool, 60), at: e.at} })
  }
}

function displayText(value, limit) {
  return typeof value === "string" ? value.replace(/[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]/g, " ").slice(0, limit || 180) : ""
}

// Normalize display only; preserve the provider's original quota report.
function remainingQuotaPercent(row) {
  if (!row || row.status === "awaiting" || row.status === "unavailable") return null
  var valid = function(n) { return typeof n === "number" && isFinite(n) && n >= 0 && n <= 100 }
  if (valid(row.remainingPercent)) return row.remainingPercent
  return valid(row.usedPercent) ? 100 - row.usedPercent : null
}

function observationTime(value) {
  return typeof value === "string" && /T.*(Z|[+-]\d\d:\d\d)$/.test(value) && isFinite(Date.parse(value)) ? value.slice(0, 40) : ""
}

function quotaInfo(value) {
  // Hard requirement: never fabricate quota/rate-limit data.
  if (!value || typeof value !== "object") return { status: "unavailable" }
  var used = typeof value.usedPercent === "number" ? numberOrNull(value.usedPercent) : null
  var remaining = typeof value.remainingPercent === "number" ? numberOrNull(value.remainingPercent) : null
  if (used !== null && (used < 0 || used > 100)) used = null
  if (remaining !== null && (remaining < 0 || remaining > 100)) remaining = null
  var resetAt = typeof value.resetAt === "string" && /T.*(Z|[+-]\d\d:\d\d)$/.test(value.resetAt) && isFinite(Date.parse(value.resetAt)) ? value.resetAt.slice(0, 40) : ""
  var source = displayText(value.source, 80)
  var allowance = displayText(value.remainingAllowance, 60)
  var window = displayText(value.window, 40) || "unknown"
  if (!source) return {status: "unavailable", window: window}
  if (used === null && remaining === null && !resetAt && !allowance) return { status: "unavailable", source: source, window: window }
  return {
    status: "available",
    usedPercent: used === null ? null : clamp(Math.round(used), 0, 100),
    remainingPercent: remaining === null ? null : clamp(Math.round(remaining), 0, 100),
    resetAt: resetAt,
    window: window, remainingAllowance: allowance,
    source: source, observedAt: observationTime(value.observedAt)
  }
}

// Capacity is shared by provider (one account per desktop). Select whole reports,
// never merge values or use lifecycle/heartbeat timestamps as quota observations.
function selectProviderCapacity(rows) {
  var groups = Object.create(null)
  ;(rows || []).filter(function(r) { return r.phase !== "offline" }).forEach(function(row) {
    var group = groups[row.provider] || (groups[row.provider] = {provider: row.provider, providerLabel: row.providerLabel, sessionCount: 0, reports: Object.create(null)})
    group.sessionCount++
    row.limits.forEach(function(q) {
      var old = group.reports[q.window]
      var time = q.observedAt ? Date.parse(q.observedAt) : -1
      var oldTime = old && old.observedAt ? Date.parse(old.observedAt) : -1
      var key = row.sessionId + "\0" + q.source + "\0" + JSON.stringify(q)
      if (!old || time > oldTime || time === oldTime && key < old.selectionKey)
        group.reports[q.window] = Object.assign({}, q, {selectionKey: key})
    })
  })
  return Object.keys(groups).sort().map(function(provider) {
    var group = groups[provider]
    var windows = Object.keys(group.reports).sort(function(a, b) {
      var rank = function(w) { return w === "5h" ? 0 : w === "weekly" ? 1 : w === "unknown" ? 3 : 2 }
      return rank(a) - rank(b) || (a < b ? -1 : a > b ? 1 : 0)
    }).map(function(w) {
      var q = Object.assign({}, group.reports[w])
      delete q.selectionKey
      return q
    })
    return {provider: provider, providerLabel: group.providerLabel, sessionCount: group.sessionCount, windows: windows}
  })
}

// Only quota availability needs wall time. Keep the selected report and its
// observations intact when a reset invalidates the displayed values.
function projectProviderCapacity(capacities, now) {
  var projected = null
  capacities.forEach(function(provider, providerIndex) {
    var windows = null
    provider.windows.forEach(function(report, reportIndex) {
      if (report.resetAt && Date.parse(report.resetAt) <= now) {
        if (!windows) windows = provider.windows.slice()
        windows[reportIndex] = Object.assign({}, report, {status: "awaiting"})
      }
    })
    if (windows) {
      if (!projected) projected = capacities.slice()
      projected[providerIndex] = Object.assign({}, provider, {windows: windows})
    }
  })
  return projected || capacities
}

function providerCapacity(rows, now) {
  return projectProviderCapacity(selectProviderCapacity(rows), now)
}

function compactCapacity(capacities, provider) {
  var group = (capacities || []).find(function(p) { return p.provider === provider })
  return group ? group.windows.find(function(q) { return q.status === "available" && q.window !== "unknown" }) || null : null
}

// Keep the overview concise even when a provider reports named quota buckets.
function overviewWindows(windows) {
  return ["5h", "weekly"].map(function(kind) {
    var candidates = (windows || []).filter(function(q) {
      return q.window === kind || q.window.endsWith("-" + kind)
    })
    candidates.sort(function(a, b) {
      var aTime = a.observedAt ? Date.parse(a.observedAt) : -1
      var bTime = b.observedAt ? Date.parse(b.observedAt) : -1
      return bTime - aTime || (a.window === kind ? -1 : b.window === kind ? 1 : a.window.localeCompare(b.window))
    })
    return candidates[0]
  }).filter(function(q) { return !!q })
}

function sessionLabel(row, rows) {
  if (!row) return ""
  var duplicate = row.name && (rows || []).filter(function(r) { return r.name === row.name }).length > 1
  return (row.name || row.providerLabel) + (!row.name || duplicate ? " · " + displayText(row.sessionId.slice(-8), 8) : "")
}

function collectAgents(snapshots, selectedKey) {
  var all = [], keys = []
  for (var i = 0; i < Math.min((snapshots || []).length, 129); i++) {
    var clean = agentSnapshot(snapshots[i]), key = clean.provider + "\0" + clean.sessionId
    if (!clean.provider || !clean.sessionId || keys.indexOf(key) >= 0) continue
    keys.push(key); all.push(clean)
  }
  var rows = all.filter(function(r) { return r.phase !== "offline" })
  rows.sort(function(a, b) {
    var ar = phaseRank(a.phase), br = phaseRank(b.phase)
    if (ar !== br) return br - ar
    if (a.providerLabel !== b.providerLabel) return a.providerLabel < b.providerLabel ? -1 : 1
    return a.sessionId < b.sessionId ? -1 : a.sessionId > b.sessionId ? 1 : 0
  })
  var attention = rows.filter(function(r) { return r.attention && r.phase !== "offline" })
  var active = rows.filter(function(r) { return r.phase === "working" || r.phase === "waiting" })
  var primary = null
  for (var j = 0; j < all.length; j++) {
    if (selectedKey && all[j].provider + "\0" + all[j].sessionId === selectedKey) { primary = all[j]; break }
  }
  if (!primary && selectedKey) primary = missingAgent(selectedKey.split("\0")[0], selectedKey.split("\0")[1])
  if (!primary) primary = attention[0] || active[0] || rows[0] || null
  return {
    total: rows.length,
    activeCount: active.length,
    attentionCount: attention.length,
    agents: rows,
    allAgents: all,
    capacities: selectProviderCapacity(rows),
    disconnectedCount: all.length - rows.length,
    selected: selectedKey ? primary : null,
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

function projectAgentCapacity(cluster, now) {
  var capacities = projectProviderCapacity(cluster.capacities, now)
  return capacities === cluster.capacities ? cluster : Object.assign({}, cluster, {capacities: capacities})
}

function consolidateAgents(snapshots, selectedKey, now) {
  return projectAgentCapacity(collectAgents(snapshots, selectedKey), typeof now === "number" ? now : Date.now())
}

// The shell uses the latest elapsed reset as a scalar QML dependency. Ordinary
// clock ticks leave it unchanged, while clock jumps can cross it either way.
function agentProjection(snapshots, selectedKey) {
  var cluster = collectAgents(snapshots, selectedKey)
  var resets = new Set()
  cluster.capacities.forEach(function(provider) {
    provider.windows.forEach(function(report) {
      if (report.resetAt) resets.add(Date.parse(report.resetAt))
    })
  })
  var deadlines = Array.from(resets).sort(function(a, b) { return a - b })
  return {
    cutoffAt: function(now) {
      var start = 0, end = deadlines.length
      while (start < end) {
        var middle = Math.floor((start + end) / 2)
        if (deadlines[middle] <= now) start = middle + 1
        else end = middle
      }
      return start ? deadlines[start - 1] : -Infinity
    },
    clusterAt: function(cutoff) { return projectAgentCapacity(cluster, cutoff) }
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
  if (priority === "critical" || priority === "action") return 8000
  if (priority === "important") return 4000
  if (priority === "informational") return 3000
  return 0
}

function notificationEvent(row) {
  row = row || {}
  var urgency = typeof row.urgency === "number" ? row.urgency : 1
  var priority = ["silent", "informational", "important", "action", "critical"].indexOf(row.priority) >= 0
    ? row.priority : priorityFor(urgency, row.actionRequired === true, row.critical === true)
  return {
    key: displayText(row.key, 120), app: displayText(row.app, 100),
    summary: displayText(row.summary || row.message, 500), detail: displayText(row.detail, 1000),
    priority: priority, duration: durationForPriority(priority),
    persistent: priority === "critical" || priority === "action", silent: priority === "silent",
    groupKey: displayText(row.groupKey || row.app, 180),
    ts: numberOrNull(row.ts) || Date.now() / 1000,
    provider: displayText(row.provider, 40), sessionId: displayText(row.sessionId, 256),
    transient: row.transient === true, acknowledged: row.acknowledged === true,
    read: row.read === true, count: Math.max(1, Math.min(99, Number(row.count) || 1))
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
  // An open or explicitly followed idle session is still inspectable in the
  // panel, but only live work or attention takes over the compact clock.
  if (state.agents && (state.agents.activeCount > 0 || state.agents.attentionCount > 0)) kinds.push("agents")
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
  // Music carries working-agent indicators inline. Session changes, including
  // completion, must not replace playback just because Agents became recent.
  var recency = Object.assign({}, state.recency)
  if (state.music && state.music.active) recency.agents = -1
  var cluster = clusterActivities(Object.assign({}, state, {maxVisible: 1, userOrdered: false, recency: recency}))
  var kind = state.event && state.event.active ? "event" : cluster.visible[0] || "clock"
  var budget = clamp(numberOrNull(state.availableWidth) || 700, 140, 700)
  // Timed lines size the pill to their measured width, bounded by the display.
  if (kind === "music" && state.music.fitContent)
    budget = Math.max(1, numberOrNull(state.screenWidth) || budget)
  var desired = state.contentWidths || {music: 220, agents: 240, notification: 260, clock: 150, timer: 200}
  var indicatorWidth = kind === "music" && typeof state.musicAgentIndicatorWidth === "number" ? state.musicAgentIndicatorWidth : state.agentIndicatorWidth
  var width = Math.min(budget, Math.max(44, Number(desired[kind]) || (kind === "event" ? 180 : 44)) + (kind === "agents" ? 0 : (Number(indicatorWidth) || 0)))
  var widths = {}, positions = {}
  widths[kind] = width; positions[kind] = 0
  return {visible: [kind], overflow: cluster.overflow, available: cluster.available,
    widths: widths, positions: positions, width: width, budget: budget, narrow: budget < 530}
}

function placedX(placement, surfaceWidth, contentWidth) {
  var margin = 8
  if (placement === "left") return margin
  if (placement === "right") return Math.max(margin, surfaceWidth - contentWidth - margin)
  return Math.max(margin, (surfaceWidth - contentWidth) / 2)
}

function agentDetail(cluster, provider, sessionId) {
  var rows = cluster ? (cluster.allAgents || cluster.agents || []) : []
  for (var i = 0; i < rows.length; i++) {
    if (rows[i].provider === provider && rows[i].sessionId === sessionId) return rows[i]
  }
  if (cluster && cluster.selected && cluster.selected.provider === provider && cluster.selected.sessionId === sessionId) return cluster.selected
  return provider && sessionId ? missingAgent(provider, sessionId) : null
}

function missingAgent(provider, sessionId) {
  var row = agentSnapshot({provider: provider, providerLabel: provider, sessionId: sessionId, phase: "offline"})
  row.missing = true
  return row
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
  var next = notificationEvent(incoming)
  if (!next.key) return (current || []).slice()
  var out = (current || []).filter(function(n) { return n.key !== next.key && n.ts > Date.now() / 1000 - 86400 })
  var previous = (current || []).find(function(n) { return n.key === next.key })
  if (previous) { next.read = previous.read; next.acknowledged = previous.acknowledged }
  out.unshift(next)
  return out.sort(function(a, b) { return b.ts - a.ts }).slice(0, maxItems || 40)
}

// Persisted read and acknowledgement survive both a daemon replay and a late
// load of the read-state file. Reuse object identity when both flags agree.
function notificationWithReadState(row, readState) {
  var saved = Object.prototype.hasOwnProperty.call(readState, row.key) ? readState[row.key] : null
  var read = row.read || !!(saved && saved.read === true)
  var acknowledged = row.acknowledged || !!(saved && saved.acknowledged === true)
  return read === row.read && acknowledged === row.acknowledged ? row
    : Object.assign({}, row, {read: read, acknowledged: acknowledged})
}

function reconcileNotificationHistory(current, rows, readState, now) {
  var cutoff = now - 86400
  var byKey = new Map(), previous = Object.create(null)
  // Local-only events and transient previews have no row in daemon history.
  current.forEach(function(row) {
    if (row.ts <= cutoff) return
    byKey.set(row.key, row)
    previous[row.key] = row
  })
  var seen = Object.create(null)
  rows.forEach(function(raw) {
    var row = notificationEvent(raw)
    if (!row.key || row.ts <= cutoff || seen[row.key]) return
    seen[row.key] = true
    var old = previous[row.key]
    if (old) {
      // The daemon can have a stored copy of an older local update. Keep its
      // authoritative text for equal timestamps and leave live grouping intact.
      if (old.ts > row.ts) return
      row.count = old.count
      row.read = old.read || row.read
      row.acknowledged = old.acknowledged || row.acknowledged
    }
    byKey.set(row.key, row)
  })
  var merged = Array.from(byKey.values()).sort(function(a, b) { return b.ts - a.ts })
  // Give newly restored rows the same grouping window as live arrivals.
  var olderGroups = Object.create(null)
  for (var index = merged.length - 1; index >= 0; index--) {
    var row = merged[index], older = olderGroups[row.groupKey]
    if (!previous[row.key] && older && row.ts - older.ts <= 4)
      row.count = Math.min(99, older.count + 1)
    if (row.groupKey) olderGroups[row.groupKey] = row
  }
  merged = merged.slice(0, 40).map(function(row) {
    var next = notificationWithReadState(row, readState)
    var old = previous[row.key]
    return old && Object.keys(next).every(function(key) { return old[key] === next[key] }) ? old : next
  })
  return current.length === merged.length && current.every(function(row, index) { return row === merged[index] })
    ? current : merged
}

if (typeof module !== "undefined") {
  module.exports = {
    agentSnapshot: agentSnapshot,
    consolidateAgents: consolidateAgents,
    agentProjection: agentProjection,
    compactAgents: compactAgents,
    agentProviders: agentProviders,
    quotaInfo: quotaInfo,
    remainingQuotaPercent: remainingQuotaPercent,
    providerCapacity: providerCapacity,
    compactCapacity: compactCapacity,
    overviewWindows: overviewWindows,
    sessionLabel: sessionLabel,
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
    mergeNotificationQueue: mergeNotificationQueue,
    reconcileNotificationHistory: reconcileNotificationHistory,
    notificationWithReadState: notificationWithReadState
  }
}
