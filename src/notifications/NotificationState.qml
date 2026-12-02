import QtQuick
import Quickshell
import Quickshell.Io

// Dynamic Island notification state: maintains the bounded 24-hour history,
// live preview queue, persistent read/acknowledged flags, and daemon history
// reconciliation behind a small intent API and IPC seam.
Item {
  id: state

  // ---- Inputs ----
  property bool enabled: true
  property bool historyEnabled: enabled
  // Pauses the active preview countdown while the hub or a modal blocks previews.
  property bool transientBlocked: false
  // Exact "provider\0sessionId" inspected in Agents detail; never match by app name.
  property string suppressedAgentKey: ""
  // Injected daemon bridge so QML tests can mock history queries and open requests.
  property var ipc: ({
    islandHistory: function() { return { ran: false, output: "" } },
    openFromIsland: function(key) {}
  })
  // Wall-clock hook so offline tests can exercise timing and 24-hour expiry deterministically.
  property var clockNow: function() { return Date.now() }
  property int startupRetryInterval: 1200

  // ---- Public state ----
  property var queue: []
  readonly property int unreadCount: queue.filter(function(n) { return !n.read }).length
  readonly property int urgentCount: queue.filter(function(n) { return n.persistent && !n.acknowledged }).length
  property string filter: "all"
  property bool quiet: false
  property bool transientActive: false
  property string transientKey: ""
  readonly property var activeNotice: queue.find(function(n) { return n.key === transientKey }) || ({})
  readonly property bool transientTimerRunning: transientTimer.running
  property bool readStateReady: false

  // Emitted when a critical or actionable notice activates so the hub can hold it open.
  signal persistentRequested(string key)

  // ---- Internal state ----
  // Tracks deferred read-state writes before disk hydration, deduplicated live
  // previews, waiting lower-priority keys, and pause/resume countdown state.
  QtObject {
    id: internal
    property var readState: ({})
    property bool readStateDirty: false
    property var presentations: []
    property string historyPayload: ""
    property var pendingKeys: []
    property real transientRemaining: 0
    property real transientDeadline: 0
  }

  // ---- Normalization & priority helpers ----
  // Clock helpers, control/bidi character stripping, and priority-tier mapping
  // shared by live ingestion and daemon history reconciliation.
  function nowMs() {
    return typeof clockNow === "function" ? clockNow() : Date.now()
  }

  function nowSeconds() {
    return nowMs() / 1000
  }

  function cleanText(value, limit) {
    return typeof value === "string"
      ? value.replace(/[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]/g, " ").slice(0, limit || 180)
      : ""
  }

  function finiteNumber(value) {
    var n = Number(value)
    return typeof value === "number" || (typeof value === "string" && value !== "")
      ? (isFinite(n) ? n : null)
      : null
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

  function priorityRank(priority) {
    return { critical: 4, action: 3, important: 2, informational: 1, silent: 0 }[priority] || 0
  }

  // Shape a raw daemon or IPC notification object into a bounded canonical row
  // with normalized priority, preview timeout, grouping key, and flags.
  function notificationEvent(row) {
    row = row || {}
    var urgency = typeof row.urgency === "number" ? row.urgency : 1
    var priority = ["silent", "informational", "important", "action", "critical"].indexOf(row.priority) >= 0
      ? row.priority
      : priorityFor(urgency, row.actionRequired === true, row.critical === true)
    return {
      key: cleanText(row.key, 120),
      app: cleanText(row.app, 100),
      summary: cleanText(row.summary || row.message, 500),
      detail: cleanText(row.detail, 1000),
      priority: priority,
      duration: durationForPriority(priority),
      persistent: priority === "critical" || priority === "action",
      silent: priority === "silent",
      groupKey: cleanText(row.groupKey || row.app, 180),
      ts: finiteNumber(row.ts) || nowSeconds(),
      provider: cleanText(row.provider, 40),
      sessionId: cleanText(row.sessionId, 256),
      transient: row.transient === true,
      acknowledged: row.acknowledged === true,
      read: row.read === true,
      count: Math.max(1, Math.min(99, Number(row.count) || 1))
    }
  }

  // Insert or update a single incoming event into the 24-hour, 40-item queue
  // while preserving any prior read or acknowledgement flags for that key.
  function mergeNotificationQueue(current, incoming, maxItems) {
    var next = notificationEvent(incoming)
    if (!next.key) return (current || []).slice()
    var cutoff = nowSeconds() - 86400
    var out = (current || []).filter(function(n) { return n.key !== next.key && n.ts > cutoff })
    var previous = (current || []).find(function(n) { return n.key === next.key })
    if (previous) {
      next.read = previous.read || next.read
      next.acknowledged = previous.acknowledged || next.acknowledged
    }
    out.unshift(next)
    return out.sort(function(a, b) { return b.ts - a.ts }).slice(0, maxItems || 40)
  }

  // Persisted read and acknowledgement survive both a daemon replay and a late
  // load of the read-state file. Reuse object identity when both flags agree.
  function notificationWithReadState(row, readState) {
    var saved = Object.prototype.hasOwnProperty.call(readState, row.key) ? readState[row.key] : null
    var read = row.read || !!(saved && saved.read === true)
    var acknowledged = row.acknowledged || !!(saved && saved.acknowledged === true)
    return read === row.read && acknowledged === row.acknowledged
      ? row
      : Object.assign({}, row, { read: read, acknowledged: acknowledged })
  }

  // Merge a daemon history snapshot with existing live/local rows, keeping
  // grouping counts, local newer updates, and object identity intact where unchanged.
  function reconcileNotificationHistory(current, rows, readState, now) {
    var cutoff = now - 86400
    var byKey = new Map()
    var previous = Object.create(null)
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
      var row = merged[index]
      var older = olderGroups[row.groupKey]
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
      ? current
      : merged
  }

  // ---- History & expiry ----
  // Replace the published queue and clear any active transient banner whose row expired.
  function publishHistory(next) {
    if (next === queue) return
    queue = next
    if (transientActive && !activeNotice.key) dismissActive(false)
  }

  // Arm the expiry timer for the oldest retained notification's 24-hour cutoff.
  function scheduleExpiry() {
    var oldest = queue[queue.length - 1]
    if (!historyEnabled || !oldest) {
      expiryTimer.stop()
      return
    }
    // Local-only rows expire too, including across a notification daemon restart.
    expiryTimer.interval = Math.min(2147483647, Math.max(1, Math.ceil((oldest.ts + 86400) * 1000 - nowMs())))
    expiryTimer.restart()
  }

  // Query the notification daemon for its 24-hour snapshot and DND flag,
  // skipping reconciliation when neither the payload nor expiry cutoff changed.
  function syncHistory() {
    if (!historyEnabled) return
    var now = nowSeconds()
    var oldest = queue[queue.length - 1]
    var reply = ipc && typeof ipc.islandHistory === "function"
      ? ipc.islandHistory()
      : { ran: false, output: "" }
    var rows = []
    var reload = false
    if (reply && reply.ran && reply.output !== internal.historyPayload) {
      try {
        var data = JSON.parse(reply.output)
        if (Array.isArray(data.rows)) {
          rows = data.rows
          quiet = data.quiet === true
          internal.historyPayload = reply.output
          reload = true
        }
      } catch (e) {}
    }
    // Expire local rows even if a restarting daemon replies with no snapshot.
    if (!reload && (!oldest || oldest.ts > now - 86400)) return
    publishHistory(reconcileNotificationHistory(queue, rows, internal.readState, now))
  }

  // ---- Live ingestion & presentation ----
  // Ingest a live notification payload, group rapid bursts from the same source,
  // respect daemon DND and open Agent-detail suppression, and queue or preempt previews.
  function ingest(payload) {
    if (!enabled) return false
    try {
      var p = typeof payload === "string" ? JSON.parse(payload || "{}") : (payload || {})
      var ev = notificationEvent(p)
      if (!ev.key) return false
      var previous = queue.find(function(n) { return n.key === ev.key })
      var presented = internal.presentations.find(function(n) { return n.key === ev.key })
      var grouped = !previous && queue.find(function(n) {
        return ev.groupKey && n.groupKey === ev.groupKey && Math.abs(n.ts - ev.ts) <= 4
      })
      if (grouped) ev.count = Math.min(99, grouped.count + 1)
      else if (previous) ev.count = previous.count
      ev = notificationWithReadState(ev, internal.readState)
      queue = mergeNotificationQueue(queue, ev, 40)
      // The daemon has already applied DND, including its allowed exceptions.
      if (ev.silent) return true
      // Suppress live previews for the session currently open in Agents detail.
      if (suppressedAgentKey && ev.provider && ev.provider + "\0" + ev.sessionId === suppressedAgentKey)
        return true
      // A row can have arrived in history while its live delivery was held.
      // Suppress only a duplicate of a live presentation, not that first preview.
      if (presented && presented.summary === ev.summary && presented.detail === ev.detail)
        return true
      internal.presentations = internal.presentations
        .filter(function(n) { return n.key !== ev.key })
        .concat([ev])
        .slice(-40)
      if (!transientActive || priorityRank(ev.priority) >= priorityRank(activeNotice.priority || "")) {
        if (transientActive && transientKey !== ev.key && (!grouped || grouped.key !== transientKey))
          queueNotice(transientKey)
        activateNotice(ev.key)
      } else {
        queueNotice(ev.key)
      }
      return true
    } catch (e) {
      console.warn("Dynamic Island: invalid notification")
      return false
    }
  }

  // Defer lower-priority or displaced previews until the active banner closes.
  function queueNotice(key) {
    if (internal.pendingKeys.indexOf(key) < 0)
      internal.pendingKeys = internal.pendingKeys.concat([key]).slice(-40)
  }

  // Promote a notice to the active transient slot and arm its countdown timer.
  function activateNotice(key) {
    transientTimer.stop()
    transientKey = key
    internal.transientRemaining = activeNotice.duration || 0
    transientActive = true
    // Emit before resuming the timer so a listener opening the hub blocks immediate countdown.
    if (activeNotice.persistent) persistentRequested(key)
    resumeTransient()
  }

  // End the current transient preview (optionally acknowledging persistent notices)
  // and promote the highest-priority remaining queued preview.
  function dismissActive(acknowledge) {
    if (!transientActive && !transientKey) return false
    if (acknowledge && activeNotice.persistent) updateNotice(transientKey, true, true)
    transientTimer.stop()
    transientActive = false
    transientKey = ""
    var keys = internal.pendingKeys.slice().filter(function(key) {
      return state.queue.some(function(n) { return n.key === key })
    })
    keys.sort(function(a, b) {
      var left = state.queue.find(function(n) { return n.key === a })
      var right = state.queue.find(function(n) { return n.key === b })
      return state.priorityRank(right.priority) - state.priorityRank(left.priority)
    })
    internal.pendingKeys = keys.slice(1)
    if (keys.length) activateNotice(keys[0])
    return true
  }

  // ---- Read state & actions ----
  // Update read/acknowledged flags in the queue and persist to disk.
  function updateNotice(key, read, acknowledged) {
    var found = false
    queue = queue.map(function(n) {
      if (n.key !== key) return n
      found = true
      return Object.assign({}, n, { read: read, acknowledged: acknowledged || n.acknowledged })
    })
    if (found) saveReadState()
    return found
  }

  // Mark a notice read (and acknowledged if persistent), dismissing it if currently active.
  function acknowledgeOrMarkRead(key) {
    var notice = queue.find(function(n) { return n.key === key })
    if (!notice) return false
    var wasActive = transientActive && key === transientKey
    updateNotice(key, true, !!notice.persistent)
    if (wasActive) dismissActive(false)
    return true
  }

  function markRead(key) {
    return updateNotice(key, true, false)
  }

  function markAllRead() {
    queue = queue.map(function(n) { return Object.assign({}, n, { read: true }) })
    saveReadState()
  }

  // Mark a notice read and ask the notification daemon to focus or replay it.
  function open(key) {
    if (!key) return false
    markRead(key)
    if (ipc && typeof ipc.openFromIsland === "function") ipc.openFromIsland(key)
    return true
  }

  function saveReadState(preserveLoaded) {
    // When startup overlaps an acknowledgement, wait for the old file before
    // replacing it so that its other read flags can still be applied.
    if (!readStateReady) {
      internal.readStateDirty = true
      return
    }
    var saved = preserveLoaded ? Object.assign(Object.create(null), internal.readState) : Object.create(null)
    queue.filter(function(n) { return !n.transient }).forEach(function(n) {
      saved[n.key] = { read: n.read, acknowledged: n.acknowledged }
    })
    internal.readState = saved
    internal.readStateDirty = false
    readFile.setText(JSON.stringify(saved))
  }

  // Apply saved read-state flags once FileView completes or fails initial load,
  // then flush any mutations that happened during startup.
  function loadReadState(saved) {
    if (saved && typeof saved === "object" && !Array.isArray(saved))
      internal.readState = saved
    // History and the file can load in either order; apply flags to rows
    // already visible without sending them through preview handling.
    publishHistory(reconcileNotificationHistory(queue, [], internal.readState, nowSeconds()))
    readStateReady = true
    if (internal.readStateDirty) saveReadState(true)
  }

  // ---- Transient preview timing ----
  // Freeze and resume the active preview timer across hub opens or disablement,
  // clamping resumed intervals to 100 ms so expiring banners do not vanish instantly.
  function pauseTransient() {
    if (transientTimer.running) {
      internal.transientRemaining = Math.max(0, internal.transientDeadline - nowMs())
      transientTimer.stop()
    }
  }

  function resumeTransient() {
    if (enabled && transientActive && !transientBlocked && !transientTimer.running) {
      transientTimer.interval = Math.max(100, internal.transientRemaining)
      internal.transientDeadline = nowMs() + transientTimer.interval
      transientTimer.restart()
    }
  }

  // Defer initial sync and react to enablement, queue, and blocking changes.
  Component.onCompleted: {
    if (historyEnabled) {
      Qt.callLater(function() {
        if (state.historyEnabled) {
          state.syncHistory()
          state.scheduleExpiry()
        }
      })
    }
  }

  onHistoryEnabledChanged: {
    if (historyEnabled) {
      Qt.callLater(function() {
        if (state.historyEnabled) {
          state.syncHistory()
          state.scheduleExpiry()
        }
      })
    } else {
      internal.historyPayload = ""
      expiryTimer.stop()
    }
  }

  onQueueChanged: scheduleExpiry()
  onTransientBlockedChanged: {
    if (transientBlocked) pauseTransient()
    else resumeTransient()
  }
  onEnabledChanged: {
    if (!enabled) pauseTransient()
    else resumeTransient()
  }

  Timer {
    id: transientTimer
    onTriggered: state.dismissActive(false)
  }

  // Retry once in case the daemon was still registering when history became enabled.
  Timer {
    id: startupRetry
    interval: state.startupRetryInterval
    running: state.historyEnabled
    onTriggered: state.syncHistory()
  }

  Timer {
    id: expiryTimer
    onTriggered: {
      state.syncHistory()
      // The timer may fire early or wall time may have moved backward.
      state.scheduleExpiry()
    }
  }

  // Persist read and acknowledged flags across reloads without cluttering logs on first run.
  FileView {
    id: readFile
    path: Quickshell.env("HOME") + "/.local/state/omarchy/island-notification-read.json"
    atomicWrites: true
    printErrors: false
    onLoaded: {
      var parsed = null
      try { parsed = JSON.parse(text()) } catch (e) {}
      state.loadReadState(parsed)
    }
    onLoadFailed: state.loadReadState(null)
  }
}
