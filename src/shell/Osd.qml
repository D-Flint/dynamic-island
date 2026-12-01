import QtQuick
import QtQuick.Controls as Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import "OsdModel.js" as Model
import "DisplayModel.js" as Displays
import "IslandModel.js" as Island
import "MusicModel.js" as Music
import "bar-state" as BarState

Item {
  id: root

  Component.onCompleted: BarState.IslandBarState.islandWindow = window
  Component.onDestruction: {
    if (BarState.IslandBarState.islandWindow === window)
      BarState.IslandBarState.islandWindow = null
  }

  // ---- Legacy event/OSD state (preserved) ----
  property bool opened: false
  readonly property bool pinned: musicPin.shown || agentsPin.shown
  property var pinnedPanels: ({})
  function panelSettings(kind) { return pinnedPanels[kind] || {} }
  function updatePinnedPanel(kind, changes) {
    if (kind !== "music" && kind !== "agents") return false
    var next = Object.assign({}, pinnedPanels)
    next[kind] = Object.assign({}, panelSettings(kind), changes)
    pinnedPanels = next
    if (preferencesReady) savePreferences()
    return true
  }
  function pinCategory(kind) {
    if (kind !== "agents") return false
    var focusPinned = keyboardMode
    updatePinnedPanel(kind, {enabled: true, display: window.screen ? window.screen.name : ""})
    close()
    if (focusPinned) agentsPin.focusPanel()
    return true
  }
  function unpinCategory(kind) {
    if (!updatePinnedPanel(kind, {enabled: false})) return false
    return openCategory(kind)
  }
  property string icon: ""
  property string message: ""
  property string detail: ""
  property real progress: -1
  property int duration: 2200
  property string eventKind: "status"
  property string appName: ""
  property string notificationKey: ""
  property real eventRemaining: 0
  property real eventDeadline: 0
  readonly property bool notification: eventKind === "notification"
  property string barClockLabel: ""
  readonly property string clockText: barClockLabel || now.toLocaleString(Qt.locale(Commons.I18n.formatLocale), "ddd d MMM HH:mm")
  property var shell: null

  // ---- Local timer (independent of hub visibility and notification expiry) ----
  property alias timerState: activityTimer
  readonly property string timerLocale: Commons.I18n.formatLocale
  property bool timerSetupOpen: false
  TimerState {
    id: activityTimer
    hub: root
    onActiveChanged: if (active) root.noteActivity("timer")
  }
  function openTimerSetup(preview) {
    if (activityTimer.active) return openCategory("timer", preview)
    if (!expandedAny) captureOrigin("configuration")
    timerSetupOpen = true; displayChooserOpen = false; notificationCenterOpen = false
    overflowOpen = false; focusHub(preview); return true
  }

  // ---- Theme ----
  readonly property color accent: "#cacaca"
  readonly property color success: "#cacaca"
  readonly property color warning: "#cccccc"
  readonly property color danger: "#969696"
  readonly property color ink: "#f6f6f6"
  readonly property color mutedInk: "#a2a2a2"
  readonly property color quietInk: "#a2a2a2"
  readonly property color hairline: "#22dfdfdf"
  readonly property color surfaceGlass: "#a6101010"
  readonly property color liveAccent: notification ? accent : (progress >= 0 ? accent : "#b1b1b1")

  // ---- Media ----
  readonly property var players: Mpris.players.values
  readonly property var player: {
    for (var i = 0; i < players.length; i++) if (players[i].isPlaying) return players[i]
    return players.length ? players[0] : null
  }
  readonly property bool hasMedia: !!player && !!(player.trackTitle || player.trackArtist)
  readonly property bool playing: !!player && player.isPlaying
  property var audioLevels: [0, 0, 0, 0, 0]
  Process {
    id: audioMonitor
    command: ["python3", "-u", decodeURIComponent(Qt.resolvedUrl("AudioLevels.py").toString().replace(/^file:\/\//, ""))]
    running: root.playing && root.motionEnabled && musicPill.visible && !root.expandedAny && root.islandEnabled
    stdout: SplitParser { onRead: function(line) { try { var values = JSON.parse(line); if (Array.isArray(values) && values.length === 5) root.audioLevels = values } catch (e) {} } }
    onExited: root.audioLevels = [0, 0, 0, 0, 0]
  }
  property real mediaPosition: hasMedia && player.positionSupported ? Math.max(0, player.position) : -1
  property real mediaLength: hasMedia && player.lengthSupported ? Math.max(0, player.length) : -1
  readonly property bool hasMediaProgress: mediaLength > 0 && mediaPosition >= 0
  property var lyricLines: []
  property string lyricStatus: "unavailable"
  property string lyricLine: ""
  property int lyricIndex: -1
  readonly property string compactLyric: Music.compactLyric(lyricLines, lyricIndex)
  property bool lyricsVisible: true
  function tr(key) { return strings.t(key) }
  readonly property string lyricKey: hasMedia ? JSON.stringify({title: player.trackTitle, artist: player.trackArtist, duration: player.lengthSupported ? Math.round(player.length) : 0}) : ""
  onLyricKeyChanged: {
    lyricLines = []; lyricLine = ""; lyricIndex = -1; lyricStatus = hasMedia ? "loading" : "unavailable"
    lyricLookup.running = false
    lyricDebounce.restart()
  }
  function updateLyric() {
    if (!player || !player.positionSupported || !lyricLines.length) { lyricLine = ""; lyricIndex = -1; return }
    var lyric = Music.lyricAt(lyricLines, player.position)
    lyricLine = lyric.text
    lyricIndex = lyric.index
  }
  function refreshMedia() {
    mediaPosition = player && player.positionSupported ? Math.max(0, player.position) : -1
    mediaLength = player && player.lengthSupported ? Math.max(0, player.length) : -1
    updateLyric()
  }
  onPlayerChanged: refreshMedia()
  function formatTime(seconds) {
    if (seconds < 0 || isNaN(seconds)) return ""
    var total = Math.floor(seconds)
    var minutes = Math.floor(total / 60)
    var secs = total % 60
    return minutes + ":" + (secs < 10 ? "0" : "") + secs
  }
  function assign(target, src) {
    var out = target || {}
    if (!src) return out
    for (var k in src) out[k] = src[k]
    return out
  }
  Timer {
    id: lyricDebounce; interval: 350
    onTriggered: {
      if (!root.lyricKey) return
      lyricLookup.command = ["python3", decodeURIComponent(Qt.resolvedUrl("Lyrics.py").toString().replace(/^file:\/\//, "")), root.lyricKey]
      lyricLookup.running = true
    }
  }
  Process {
    id: lyricLookup
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var result = JSON.parse(text)
          if (result.key !== root.lyricKey) return
          root.lyricLines = result.lines
          root.lyricStatus = result.status
          root.updateLyric()
        } catch (e) { root.lyricStatus = "unavailable" }
      }
    }
  }
  Timer {
    interval: 50
    running: root.hasMedia && root.playing
    repeat: true
    onTriggered: {
      root.refreshMedia()
    }
  }
  Connections {
    target: root.player
    function onPositionChanged() {
      root.refreshMedia()
    }
    function onLengthChanged() { root.refreshMedia() }
    function onIsPlayingChanged() { root.updateLyric() }
  }

  // ---- Agents ----
  property var codex: ({threadId: "", providerLabel: "Codex", phase: "offline", title: ""})
  property var agentSnapshots: []
  property string selectedAgentKey: ""
  property string agentsView: "list"
  // Inspection never changes the compact follower. Explicit identities survive loss.
  property string followedAgentKey: ""
  property string agentFollowMode: "inherit"
  // Reuse the wall clock for countdown labels, but publish a new cluster only
  // for telemetry, following, or a change in which reset deadlines have elapsed.
  readonly property double capacityNow: now.getTime()
  readonly property string effectiveFollowedAgentKey: agentFollowMode === "manual" ? followedAgentKey : agentFollowMode === "auto" ? "" : (codex.selectionMode === "manual" ? codex.provider + "\0" + codex.sessionId : "")
  readonly property string effectiveAgentKey: selectedAgentKey
  readonly property var agentProjection: Island.agentProjection(agentSnapshots.length ? agentSnapshots : [codex], effectiveFollowedAgentKey)
  readonly property double agentCapacityCutoff: agentProjection.cutoffAt(capacityNow)
  readonly property var agentCluster: agentProjection.clusterAt(agentCapacityCutoff)
  function followAgent(provider, session) {
    if (typeof provider !== "string" || typeof session !== "string" || !provider || !session || provider.length > 40 || session.length > 256) return false
    followedAgentKey = provider + "\0" + session; agentFollowMode = "manual"; return true
  }
  function followAutomatically() { followedAgentKey = ""; agentFollowMode = "auto" }
  readonly property var agentProviders: Island.agentProviders(Island.compactAgents(agentCluster.agents))
  readonly property var musicAgentProviders: Island.agentProviders(agentCluster.agents.filter(function(a) { return a.phase === "working" }))
  readonly property int agentIndicatorWidth: agentProviders.length ? Math.min(agentProviders.length, 3) * 38 + Math.max(0, Math.min(agentProviders.length, 3) - 1) * 8 + (agentProviders.length > 3 ? 26 : 0) + 16 : 0
  readonly property int musicIndicatorWidth: musicAgentProviders.length ? Math.min(musicAgentProviders.length, 3) * 38 + Math.max(0, Math.min(musicAgentProviders.length, 3) - 1) * 8 + (musicAgentProviders.length > 3 ? 26 : 0) + 16 : 0
  readonly property bool hasAgents: agentCluster.total > 0 || !!effectiveFollowedAgentKey || !!selectedAgentKey
  readonly property var primaryAgent: agentCluster.primary || Island.agentSnapshot(codex)
  readonly property var compactAgentRows: Island.compactAgents(agentCluster.agents)
  function compactFiveHour(agent) {
    var capacity = agentCluster.capacities.find(function(p) { return p.provider === agent.provider })
    var quota = capacity ? Island.overviewWindows(capacity.windows).find(function(q) { return q.window === "5h" || q.window.endsWith("-5h") }) : null
    if (!quota || quota.status !== "available") return ""
    var value = Island.remainingQuotaPercent(quota)
    return value === null ? "" : Commons.I18n.formatNumber(value) + "%"
  }
  readonly property real compactQuotaWidth: compactAgentRows.slice(0, 3).reduce(function(total, agent) { return total + (root.compactFiveHour(agent) ? quotaMeasure.advanceWidth + 8 : 0) }, 0)
  TextMetrics { id: quotaMeasure; font.family: Style.font.family; font.pixelSize: 11; text: "100%" }
  readonly property bool followingCodex: !!primaryAgent.sessionId || !!primaryAgent.threadId
  readonly property string codexLabel: strings.t("agent." + ((primaryAgent.phase) || "offline"))
  readonly property string compactAgentIdentity: agentCluster.total > 1
    ? strings.t("agentsCompactCount").arg(Commons.I18n.formatNumber(agentCluster.total))
    : (primaryAgent.providerLabel || strings.t("agents")) + (primaryAgent.name ? " / " + primaryAgent.name : "")
  readonly property string compactSessionLabel: compactAgentIdentity + " · " + codexLabel
  readonly property var compactQuota: Island.compactCapacity(agentCluster.capacities, primaryAgent.provider)
  readonly property string compactUsageText: Island.remainingQuotaPercent(compactQuota) !== null
    ? primaryAgent.providerLabel + " · " + (compactQuota.window === "weekly" ? strings.t("quotaWeekly") : compactQuota.window) + " " + strings.t("quotaRemaining").arg(Commons.I18n.formatNumber(Island.remainingQuotaPercent(compactQuota))) : ""
  readonly property string compactAgentText: compactSessionLabel + (compactUsageText ? " · " + compactUsageText : "") + (agentCluster.attentionCount ? " · " + strings.t("agentAttention").arg(agentCluster.attentionCount) : "")
  readonly property color phaseAccent: {
    if (!followingCodex) return mutedInk
    var phase = primaryAgent.phase || "offline"
    if (phase === "working") return accent
    if (phase === "waiting") return warning
    if (phase === "ready") return success
    if (phase === "interrupted" || phase === "error") return danger
    return mutedInk
  }
  function selectAgent(provider, session) {
    if (typeof provider !== "string" || typeof session !== "string" || !provider || !session || provider.length > 40 || session.length > 256) return false
    selectedAgentKey = provider + "\0" + session; agentsView = "detail"
    if (agentsPin.shown) agentsPin.focusDetail()
    else { panelScroll.contentY = 0; Qt.callLater(function() { agentsPanel.focusDetail() }) }
    return true
  }
  // Wait for saved preferences so a disabled island never starts the poller.
  readonly property bool agentMonitorEnabled: preferencesReady && islandEnabled
  onAgentMonitorEnabledChanged: {
    codexRestart.stop()
    codexStatus.running = agentMonitorEnabled
  }
  Process {
    id: codexStatus
    command: ["python3", "-u", decodeURIComponent(Qt.resolvedUrl("AgentStatus.py").toString().replace(/^file:\/\//, "")), "follow", "--snapshots"]
    stdout: SplitParser {
      onRead: function(line) {
        try {
          var status = JSON.parse(line)
          if (typeof status.threadId === "string" && typeof status.phase === "string") {
            root.codex = status
            root.agentSnapshots = status.snapshots || [status]
          }
        } catch (e) {}
      }
    }
    onExited: {
      root.codex = {provider: root.codex.provider, sessionId: root.codex.sessionId, threadId: root.codex.threadId, providerLabel: root.codex.providerLabel, phase: "offline", title: root.codex.title, disconnected: "source-unavailable", selectionMode: root.codex.selectionMode}
      root.agentSnapshots = [root.codex]
      if (root.agentMonitorEnabled) codexRestart.restart()
    }
  }
  Timer { id: codexRestart; interval: 5000; onTriggered: if (root.agentMonitorEnabled) codexStatus.running = true }

  // ---- Daemon-admitted notifications; bounded history and priority queue ----
  property var notificationQueue: []
  readonly property int unreadCount: notificationQueue.filter(function(n) { return !n.read }).length
  readonly property int urgentCount: notificationQueue.filter(function(n) { return n.persistent && !n.acknowledged }).length
  property var notificationReadState: ({})
  property bool notificationReadStateReady: false
  property bool notificationReadStateDirty: false
  property var notificationPresentations: []
  property string notificationHistoryPayload: ""
  readonly property bool notificationHistoryEnabled: preferencesReady && islandEnabled
  onNotificationHistoryEnabledChanged: {
    if (notificationHistoryEnabled) Qt.callLater(function() {
      root.syncNotificationHistory()
      root.scheduleNotificationExpiry()
    })
    else {
      notificationHistoryPayload = ""
      notificationExpiry.stop()
    }
  }
  property string notificationFilter: "all"
  property bool notificationQuiet: false
  property bool notificationCenterOpen: false
  property bool transientNotificationActive: false
  property string transientNotificationKey: ""
  property var pendingNotificationKeys: []
  readonly property var activeNotice: notificationQueue.find(function(n) { return n.key === transientNotificationKey }) || ({})
  readonly property string transientNotificationApp: activeNotice.app || ""
  readonly property string transientNotificationSummary: activeNotice.count > 1 ? strings.t("notificationGroup").arg(activeNotice.count).arg(activeNotice.app || strings.t("notification")) : activeNotice.summary || ""
  readonly property string transientNotificationPriority: activeNotice.priority || ""
  property real transientRemaining: 0
  property real transientDeadline: 0
  function publishNotificationHistory(next) {
    if (next === notificationQueue) return
    notificationQueue = next
    if (transientNotificationActive && !activeNotice.key) finishNotice(false)
  }
  onNotificationQueueChanged: scheduleNotificationExpiry()
  function scheduleNotificationExpiry() {
    var oldest = notificationQueue[notificationQueue.length - 1]
    if (!notificationHistoryEnabled || !oldest) { notificationExpiry.stop(); return }
    // Local-only rows expire too, including across a notification daemon restart.
    notificationExpiry.interval = Math.min(2147483647, Math.max(1, Math.ceil((oldest.ts + 86400) * 1000 - Date.now())))
    notificationExpiry.restart()
  }
  function syncNotificationHistory() {
    if (!notificationHistoryEnabled) return
    var now = Date.now() / 1000
    var oldest = notificationQueue[notificationQueue.length - 1]
    var reply = IpcRegistry.call("notifications", "islandHistory", [])
    var rows = [], reload = false
    if (reply.ran && reply.output !== notificationHistoryPayload) {
      try {
        var data = JSON.parse(reply.output)
        if (Array.isArray(data.rows)) {
          rows = data.rows
          notificationQuiet = data.quiet === true
          notificationHistoryPayload = reply.output
          reload = true
        }
      } catch (e) {}
    }
    // Expire local rows even if a restarting daemon replies with no snapshot.
    if (!reload && (!oldest || oldest.ts > now - 86400)) return
    publishNotificationHistory(Island.reconcileNotificationHistory(notificationQueue, rows, notificationReadState, now))
  }
  function ingestNotification(payload) {
    if (!islandEnabled) return
    try {
      var p = typeof payload === "string" ? JSON.parse(payload || "{}") : (payload || {})
      var ev = Island.notificationEvent(p)
      if (!ev.key) return
      var previous = notificationQueue.find(function(n) { return n.key === ev.key })
      var presented = notificationPresentations.find(function(n) { return n.key === ev.key })
      var grouped = !previous && notificationQueue.find(function(n) { return ev.groupKey && n.groupKey === ev.groupKey && Math.abs(n.ts - ev.ts) <= 4 })
      if (grouped) ev.count = grouped.count + 1
      else if (previous) ev.count = previous.count
      ev = Island.notificationWithReadState(ev, notificationReadState)
      notificationQueue = Island.mergeNotificationQueue(notificationQueue, ev, 40)
      // The daemon has already applied DND, including its allowed exceptions.
      if (ev.silent) return
      // Exact integration identity only; never guess from an app name/title.
      if (expandedAny && expandedCategory === "agents" && agentsView === "detail" &&
          ev.provider && ev.provider + "\0" + ev.sessionId === effectiveAgentKey) return
      // A row can have arrived in history while its live delivery was held.
      // Suppress only a duplicate of a live presentation, not that first preview.
      if (presented && presented.summary === ev.summary && presented.detail === ev.detail) return
      notificationPresentations = notificationPresentations.filter(function(n) { return n.key !== ev.key }).concat([ev]).slice(-40)
      if (!transientNotificationActive || Island.priorityRank(ev.priority) >= Island.priorityRank(transientNotificationPriority)) {
        if (transientNotificationActive && transientNotificationKey !== ev.key &&
            (!grouped || grouped.key !== transientNotificationKey)) queueNotice(transientNotificationKey)
        activateNotice(ev.key)
      } else queueNotice(ev.key)
    } catch (e) { console.warn("Dynamic Island: invalid notification") }
  }
  function queueNotice(key) {
    if (pendingNotificationKeys.indexOf(key) < 0) pendingNotificationKeys = pendingNotificationKeys.concat([key]).slice(-40)
  }
  function activateNotice(key) {
    transientTimer.stop(); transientNotificationKey = key
    transientRemaining = activeNotice.duration || 0
    transientNotificationActive = true
    if (activeNotice.persistent && !expandedAny) {
      captureOrigin("notification"); notificationCenterOpen = true; focusHub(false)
    }
    resumeTransient()
  }
  function finishNotice(acknowledge) {
    if (acknowledge && activeNotice.persistent) updateNotice(transientNotificationKey, true, true)
    transientTimer.stop(); transientNotificationActive = false; transientNotificationKey = ""
    var keys = pendingNotificationKeys.slice().filter(function(key) { return root.notificationQueue.some(function(n) { return n.key === key }) })
    keys.sort(function(a, b) {
      var left = root.notificationQueue.find(function(n) { return n.key === a })
      var right = root.notificationQueue.find(function(n) { return n.key === b })
      return Island.priorityRank(right.priority) - Island.priorityRank(left.priority)
    })
    pendingNotificationKeys = keys.slice(1)
    if (keys.length) activateNotice(keys[0])
  }
  function updateNotice(key, read, acknowledged) {
    notificationQueue = notificationQueue.map(function(n) {
      return n.key === key ? Object.assign({}, n, {read: read, acknowledged: acknowledged || n.acknowledged}) : n
    })
    saveNotificationReadState()
  }
  function saveNotificationReadState(preserveLoaded) {
    // When startup overlaps an acknowledgement, wait for the old file before
    // replacing it so that its other read flags can still be applied.
    if (!notificationReadStateReady) { notificationReadStateDirty = true; return }
    var state = preserveLoaded ? Object.assign(Object.create(null), notificationReadState) : Object.create(null)
    notificationQueue.filter(function(n) { return !n.transient }).forEach(function(n) { state[n.key] = {read: n.read, acknowledged: n.acknowledged} })
    notificationReadState = state
    notificationReadStateDirty = false
    notificationReadFile.setText(JSON.stringify(state))
  }
  function loadNotificationReadState(state) {
    if (state && typeof state === "object" && !Array.isArray(state)) notificationReadState = state
    // History and the file can load in either order; apply flags to rows
    // already visible without sending them through preview handling.
    publishNotificationHistory(Island.reconcileNotificationHistory(notificationQueue, [], notificationReadState, Date.now() / 1000))
    notificationReadStateReady = true
    if (notificationReadStateDirty) saveNotificationReadState(true)
  }
  function markAllNotificationsRead() {
    notificationQueue = notificationQueue.map(function(n) { return Object.assign({}, n, {read: true}) })
    saveNotificationReadState()
  }
  function markNotificationRead(key) { updateNotice(key, true, false) }
  function openNotificationFromHistory(key) {
    markNotificationRead(key)
    IpcRegistry.call("notifications", "openFromIsland", [key])
  }
  function notificationColor(priority) { return priority === "critical" ? danger : priority === "action" || priority === "important" ? warning : mutedInk }
  Timer { id: transientTimer; onTriggered: root.finishNotice(false) }
  function pauseTransient() { if (transientTimer.running) { transientRemaining = Math.max(0, transientDeadline - Date.now()); transientTimer.stop() } }
  function resumeTransient() {
    if (islandEnabled && transientNotificationActive && !expandedAny && !clusterHovered && !transientTimer.running) {
      transientTimer.interval = Math.max(100, transientRemaining)
      transientDeadline = Date.now() + transientTimer.interval
      transientTimer.restart()
    }
  }
  FileView {
    id: notificationReadFile
    path: Quickshell.env("HOME") + "/.local/state/omarchy/island-notification-read.json"
    atomicWrites: true; printErrors: false
    onLoaded: {
      var state = null
      try { state = JSON.parse(text()) } catch (e) {}
      root.loadNotificationReadState(state)
    }
    onLoadFailed: root.loadNotificationReadState(null)
  }
  // Retry once in case the daemon was still registering when preferences loaded.
  Timer { interval: 1200; running: root.notificationHistoryEnabled; onTriggered: root.syncNotificationHistory() }
  Timer {
    id: notificationExpiry
    onTriggered: {
      root.syncNotificationHistory()
      // The timer may fire early or wall time may have moved backward.
      root.scheduleNotificationExpiry()
    }
  }

  // ---- UI state ----
  property date now: new Date()
  property bool hovered: false
  property bool clusterHovered: false
  readonly property bool hoverPreview: hubTransitions.isPreview
  property bool barPanelHandoff: false
  function openBarPanel(target) {
    if (displayClient.holding) return
    if (["omarchy.clock", "omarchy.elsewhen", "omarchy.weather"].indexOf(target) < 0) return
    // Release the overlay's input mask and focus before opening a native panel.
    // Keep a stationary pointer from immediately reopening the hover preview.
    barPanelHandoff = true
    barPanelCooldown.restart()
    withoutPanelMotion(close)
    Qt.callLater(function() {
      // Shell routing selects the live widget on the clicked/focused output;
      // calling a widget IPC target directly always picks its first instance.
      IpcRegistry.call("shell", "toggle", [target === "omarchy.clock" ? "d-flint.island-clock" : target, ""])
      if (!clusterHover.hovered && !panelHover.hovered) barPanelHandoff = false
    })
  }
  Timer { id: barPanelCooldown; interval: 400; onTriggered: root.barPanelHandoff = false }
  HubTransitions {
    id: hubTransitions
    previewAllowed: !root.expandedAny && root.clusterHovered && root.islandEnabled && !root.barPanelHandoff && !root.draggedPill
    closeProtected: displayClient.holding && root.islandEnabled
    // Hiding the compact item during expansion is not a pointer departure.
    pointerInside: clusterHover.hovered || panelHover.hovered || (root.expandedAny && musicView.scrubbing)
    onPreviewRequested: function(category) { root.previewCategory(category) }
    onPointerOccupied: {
      root.clusterHovered = true
      root.hovered = true
    }
    onPointerDeparted: {
      root.hovered = false; root.clusterHovered = false
      root.barPanelHandoff = false
    }
    onCloseRequested: root.close()
  }
  property bool keyboardMode: false
  readonly property bool panelOpen: hubTransitions.isFocused
  property bool displayChooserOpen: false
  property string appearance: "island"
  property bool islandEnabled: true
  readonly property bool notch: appearance === "notch"
  property bool preferencesReady: false
  property var savedPreferences: ({})
  property string displayChoice: "follow"
  property string activeTab: "activity"
  property string expandedCategory: "agents"
  readonly property bool expandedAny: hubTransitions.isOpen || displayChooserOpen || notificationCenterOpen
  readonly property var battery: UPower.displayDevice
  readonly property int compactPillHeight: Math.max(1, Style.bar.sizeHorizontal)
  readonly property int inset: 12

  property string placement: "center"
  property string preferredCategory: "auto"
  property var categoryOrder: ["music", "agents", "timer"]
  property bool userOrdered: false
  property bool reduceMotion: false
  property int compactWidthLimit: 700
  property string shortcut: "SUPER + ALT + I"
  property string shortcutResult: ""
  readonly property bool shortcutUpdating: shortcutProcess.running
  property var activityRecency: ({})
  property bool overflowOpen: false
  property string surfaceOrigin: "agents"
  property real openingX: 0
  property real openingWidth: 280
  property real openingPointerX: 0
  function captureOrigin(kind) {
    surfaceOrigin = kind
    openingX = cluster.x + (clusterModel.positions[kind] || 0)
    openingWidth = clusterModel.widths[kind] || 280
  }
  function chooseDefaultCategory() {
    if ((preferredCategory === "music" && hasMedia) || (preferredCategory === "agents" && hasAgents) || (preferredCategory === "timer" && activityTimer.active)) expandedCategory = preferredCategory
    else if (expandedCategory === "timer" && !activityTimer.active) expandedCategory = hasMedia ? "music" : "agents"
  }
  property bool focusPrimed: false
  readonly property bool motionEnabled: !Style.reduceMotion && !reduceMotion
  property bool instantPanelChange: false
  property bool instantCompactChange: false
  readonly property bool panelMotionEnabled: motionEnabled && !instantPanelChange
  readonly property bool compactMotionEnabled: motionEnabled && !instantCompactChange
  property Item draggedPill: null
  function restorePanelMotion() { instantPanelChange = false }
  function restoreCompactMotion() { instantCompactChange = false }
  function withoutPanelMotion(change) {
    instantPanelChange = true
    try { change() } finally { Qt.callLater(restorePanelMotion) }
  }
  function withoutCompactMotion(change) {
    instantCompactChange = true
    try { change() } finally { Qt.callLater(restoreCompactMotion) }
  }
  // Responsive deceleration (220ms OutCubic) for compact pill width/position changes while honoring Style.duration(...) scaling.
  component CompactGeometryAnimation: NumberAnimation {
    duration: Style.duration(220)
    easing.type: Easing.OutCubic
  }
  function moveCompactGeometry(animation, endpoint, animated) {
    animation.stop()
    const current = animation.target[animation.property]
    if (!animated || current === endpoint) { animation.target[animation.property] = endpoint; return }
    animation.from = current
    animation.to = endpoint
    animation.start()
  }
  readonly property string requestedView: displayClient.holding ? "displays" : displayChooserOpen ? "configuration" : notificationCenterOpen ? "notifications" : overflowOpen ? "overflow" : timerSetupOpen ? "timer" : expandedCategory
  property string contentView: "agents"
  property bool closingPanel: false
  readonly property string agentActivitySignature: agentSnapshots.map(function(a) { return a.provider + a.sessionId + a.phase }).join("|")
  property string previousAgentActivitySignature: ""
  function noteActivity(kind) {
    var next = Object.assign({}, activityRecency); next[kind] = Date.now(); activityRecency = next
  }
  onPlayingChanged: if (playing) noteActivity("music")
  onAgentActivitySignatureChanged: {
    if (previousAgentActivitySignature || !playing) noteActivity("agents")
    previousAgentActivitySignature = agentActivitySignature
  }
  readonly property var clusterModel: Island.compactLayout({
    event: { active: opened }, notification: { active: transientNotificationActive },
    music: { active: playing, fitContent: !!compactLyric.trim() }, agents: agentCluster, agentIndicatorWidth: agentIndicatorWidth, musicAgentIndicatorWidth: musicIndicatorWidth,
    timer: { active: activityTimer.active }, contentWidths: { clock: clockCompactText.implicitWidth + 24, notification: notifText.implicitWidth + 44, music: musicTitle.implicitWidth + 104 + (musicAgentProviders.length ? 9 : 0), agents: 24 + Math.min(compactAgentRows.length, 3) * 44 + compactQuotaWidth + Math.max(0, Math.min(compactAgentRows.length, 3) - 1) * 17 + (compactAgentRows.length > 3 ? 26 : 0), timer: timerMeasure.advanceWidth + 76 }, availableWidth: Math.min(compactWidthLimit, window.width - 16),
    screenWidth: window.width - 16, placement: placement, preferredCategory: preferredCategory, categoryOrder: categoryOrder,
    userOrdered: userOrdered, recency: activityRecency
  })
  TextMetrics { id: timerMeasure; font.family: Style.font.family; font.pixelSize: 11; font.weight: Font.DemiBold; text: activityTimer.displayTime }
  readonly property var clusterKinds: clusterModel.visible
  readonly property bool showBell: true
  function moveCategory(kind, delta) {
    categoryOrder = Island.reorderCategory(categoryOrder, kind, delta); userOrdered = true; savePreferences()
  }
  function setLayout(payload) {
    try {
      var p = typeof payload === "string" ? JSON.parse(payload) : payload
      var clean = Island.layoutPreferences(Object.assign({placement: placement, preferredCategory: preferredCategory,
        categoryOrder: categoryOrder, userOrdered: userOrdered, reduceMotion: reduceMotion, shortcut: shortcut}, p))
      placement = clean.placement; preferredCategory = clean.preferredCategory; categoryOrder = clean.categoryOrder
      userOrdered = clean.userOrdered; reduceMotion = clean.reduceMotion
      if (typeof p.compactWidth === "number") compactWidthLimit = Math.round(Math.max(320, Math.min(700, p.compactWidth)))
      savePreferences(); return true
    } catch (e) { return false }
  }
  function revealFocus(item) {
    if (musicPin.revealFocus(item) || agentsPin.revealFocus(item)) return
    Qt.callLater(function() {
      if (!root.expandedAny || !item.activeFocus) return
      var point = item.mapToItem(panelContent, 0, 0)
      if (point.y < panelScroll.contentY) panelScroll.contentY = Math.max(0, point.y - 4)
      else if (point.y + item.height > panelScroll.contentY + panelScroll.height)
        panelScroll.contentY = Math.max(0, Math.min(panelScroll.contentHeight - panelScroll.height, point.y + item.height - panelScroll.height + 4))
    })
  }
  function moveCategoryTab(from, delta) {
    if (Commons.I18n.rightToLeft) delta = -delta
    var index = (categoryTabs.model.indexOf(from) + categoryTabs.count + delta) % categoryTabs.count
    withoutPanelMotion(() => activateCategoryTab(categoryTabs.model[index], true))
  }
  function activateCategoryTab(name, restoreFocus) {
    // Browsing tabs inside a hover preview keeps its pointer-leave dismissal.
    openCategory(name, hoverPreview)
    // A placeholder activity tab can disappear when Audio opens. Resolve the
    // focused delegate by name after the repeater has applied the new model.
    if (restoreFocus) Qt.callLater(function() {
      const tab = categoryTabs.itemAt(categoryTabs.model.indexOf(name))
      if (tab) tab.forceActiveFocus()
    })
  }
  function openOverflow() { if (!expandedAny) captureOrigin("overflow"); timerSetupOpen = false; overflowOpen = true; notificationCenterOpen = false; displayChooserOpen = false; focusHub(false) }
  function bell(preview) {
    if (notificationCenterOpen) { close(); return }
    if (!expandedAny) captureOrigin("bell")
    syncNotificationHistory()
    timerSetupOpen = false
    notificationCenterOpen = true; displayChooserOpen = false; overflowOpen = false; focusHub(preview)
  }
  onRequestedViewChanged: if (expandedAny && !closingPanel && contentView !== requestedView) {
    contentView = requestedView
    panelScroll.resetScroll()
    panelScroll.revealPage()
  }
  onExpandedAnyChanged: {
    if (expandedAny) {
      pauseTransient()
      contentView = requestedView
      panelScroll.resetScroll()
    } else {
      focusGrab.active = false
      resumeTransient()
    }
    panelScroll.settlePage()
    panelScroll.updateVisibility(true)
  }
  onPanelMotionEnabledChanged: if (!panelMotionEnabled) {
    panelScroll.settlePage()
    panelScroll.updateVisibility(false)
  }
  function focusHub(keepPreview) { hubTransitions.focus(keepPreview) }
  onPanelOpenChanged: {
    if (panelOpen) {
      focusPrimed = false; focusPrime.restart()
      Qt.callLater(function() { if (root.panelOpen) panel.forceActiveFocus() })
    } else { focusPrime.stop(); grabArm.stop(); focusGrab.active = false }
  }
  Timer { id: focusPrime; interval: 120; onTriggered: { root.focusPrimed = true; grabArm.restart() } }
  Timer { id: grabArm; interval: 30; onTriggered: if (root.panelOpen) focusGrab.active = true }
  Process {
    id: shortcutProcess
    stdout: StdioCollector { onStreamFinished: {
      try { var result = JSON.parse(text); root.shortcutResult = result.message
        if (result.ok) { root.shortcut = result.shortcut; root.savePreferences() }
      } catch (e) { root.shortcutResult = strings.t("shortcutFailed") }
    } }
  }
  function setShortcut(value) {
    if (shortcutProcess.running || (!islandEnabled && value === "off")) return
    shortcutProcess.command = ["python3", decodeURIComponent(Qt.resolvedUrl("ConfigureShortcut.py").toString().replace(/^file:\/\//, "")), value]
    shortcutProcess.running = true
  }
  readonly property bool mediaWithCodex: hasMedia && playing && followingCodex

  DisplayClient {
    id: displayClient
    watching: root.expandedAny && root.contentView === "displays"
    onConfirmingChanged: if (confirming && root.islandEnabled) {
      // Keep hover-opened previews dismissible once confirmation ends;
      // closeProtected holds the hub open through pointer and output changes.
      root.openCategory("displays", root.hoverPreview)
    }
    // Re-arm outside-click dismissal if the compositor cleared the grab during
    // a display reload while closeProtected kept the panel open.
    onHoldingChanged: if (!holding && root.panelOpen && !focusGrab.active) grabArm.restart()
  }

  readonly property var connectedScreens: Quickshell.screens
  readonly property var selectedScreen: Displays.screenFor(connectedScreens, displayChoice,
    Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "")
  readonly property bool displayMissing: displayChoice !== "follow" &&
    !connectedScreens.some(function(screen) { return screen.name === root.displayChoice })
  readonly property string displayLabel: displayChoice === "follow" ? strings.t("followDisplay") :
    displayMissing ? strings.t("displayDisconnected").arg(displayChoice) : displayChoice
  readonly property var displayOptions: {
    var options = [{name: "follow", label: strings.t("followDisplay")}]
    for (var i = 0; i < connectedScreens.length; i++)
      options.push({name: connectedScreens[i].name, label: connectedScreens[i].name})
    return options
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }
  Process { id: timezonePicker; command: ["omarchy-menu-timezone"] }

  // ---- Preferences ----
  function setStyle(name) {
    if ((name !== "island" && name !== "notch") || !preferencesReady) return false
    appearance = name; savePreferences(); return true
  }
  function savePreferences() {
    var saved = {}; for (var k in savedPreferences) saved[k] = savedPreferences[k]
    saved.style = appearance; saved.display = displayChoice; saved.lyricsVisible = lyricsVisible
    saved.islandEnabled = islandEnabled
    saved.placement = placement; saved.preferredCategory = preferredCategory; saved.categoryOrder = categoryOrder
    saved.userOrdered = userOrdered; saved.reduceMotion = reduceMotion; saved.compactWidth = compactWidthLimit; saved.shortcut = shortcut
    saved.pinnedPanels = pinnedPanels
    savedPreferences = saved
    preferences.setText(JSON.stringify(saved) + "\n")
  }
  function setDisplay(name) {
    if (!preferencesReady || (name !== "follow" && !connectedScreens.some(function(screen) { return screen.name === name }))) return false
    displayChoice = name; savePreferences(); close(); return true
  }
  FileView {
    id: preferences
    path: Quickshell.env("HOME") + "/.local/state/omarchy/island.json"
    atomicWrites: true; printErrors: false; watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      var saved = Displays.preferences(text())
      root.savedPreferences = saved
      root.pinnedPanels = saved.pinnedPanels && typeof saved.pinnedPanels === "object" && !Array.isArray(saved.pinnedPanels) ? saved.pinnedPanels : {}
      root.appearance = saved.style
      root.islandEnabled = saved.islandEnabled !== false
      root.displayChoice = saved.display
      root.lyricsVisible = saved.lyricsVisible !== false
      var layout = Island.layoutPreferences(saved)
      root.placement = layout.placement; root.preferredCategory = layout.preferredCategory
      root.categoryOrder = layout.categoryOrder; root.userOrdered = layout.userOrdered
      root.reduceMotion = layout.reduceMotion; root.shortcut = layout.shortcut
      root.compactWidthLimit = typeof saved.compactWidth === "number" ? Math.round(Math.max(320, Math.min(700, saved.compactWidth))) : 700
      root.preferencesReady = true
    }
    onLoadFailed: root.preferencesReady = true
  }

  // ---- Legacy API / events ----
  function open(payloadJson) {
    if (!islandEnabled) return
    try {
      var p = JSON.parse(payloadJson || "{}")
      if (p.kind === "notification") { ingestNotification(p); return }
      var s = Model.stateForShow(p.icon || "", String(p.message || ""),
        p.value === undefined ? "" : String(p.value), String(p.max || "100"),
        p.progressText || "", String(p.duration === undefined ? "2200" : p.duration), Commons.I18n.formatNumber)
      icon = s.icon; message = s.message.slice(0, 500)
      detail = String(p.detail || "").slice(0, 1000)
      eventKind = p.kind === "notification" ? "notification" : "status"
      appName = String(p.app || "").slice(0, 200)
      notificationKey = String(p.key || "").slice(0, 120)
      progress = s.hasProgress ? s.value / s.maxValue : -1
      duration = notification ? Math.max(s.duration, Math.min(16000, 6000 + (message + " " + detail).split(/\s+/).length * 240)) : s.duration
      hideTimer.stop(); eventRemaining = duration
      opened = true
      if (notification) ingestNotification({ key: notificationKey, app: appName, summary: message, detail: detail, urgency: 1, ts: Date.now() / 1000 })
      resumeEvent()
    } catch (e) { console.warn("Dynamic Island: invalid payload") }
  }
  function close() {
    // A compositor focus grab can clear while the island migrates off a
    // disabled output. Keep the confirmation reachable on the fallback.
    if (hubTransitions.closeProtected) return
    if (expandedAny) {
      panel.prepareCollapse()
      if (transientNotificationActive && activeNotice.persistent) finishNotice(false)
    }
    closingPanel = true
    keyboardMode = false; opened = false; hovered = false
    hubTransitions.close()
    displayChooserOpen = false; notificationCenterOpen = false; overflowOpen = false; timerSetupOpen = false; activeTab = "activity"
    closingPanel = false
    if (!agentsPin.shown) agentsView = "list"
    hideTimer.stop(); resumeTransient()
  }
  function openCategory(name, preview) {
    if (name === "notifications") { if (!notificationCenterOpen) bell(preview); return true }
    if (name !== "music" && name !== "agents" && name !== "timer" && name !== "hardware" && name !== "audio" && name !== "displays") return false
    if (name === "timer" && !activityTimer.active) return false
    const wasExpanded = expandedAny
    if (name === "agents" && agentsPin.shown) { if (wasExpanded || preview !== true) agentsPin.focusPanel(); return true }
    if (!wasExpanded) captureOrigin(name)
    expandedCategory = name; timerSetupOpen = false; notificationCenterOpen = false; displayChooserOpen = false; overflowOpen = false
    if (preview === true && !wasExpanded) hubTransitions.showPreview()
    else focusHub(preview)
    noteActivity(name); return true
  }
  function selectTab(name, preview) {
    if (name !== "activity" && name !== "configuration") return false
    if (!expandedAny) captureOrigin("configuration")
    timerSetupOpen = false
    if (name === "activity") chooseDefaultCategory()
    activeTab = name; displayChooserOpen = name === "configuration"; notificationCenterOpen = false; overflowOpen = false; focusHub(preview); return true
  }
  function toggleDisplays() {
    selectTab(displayChooserOpen ? "activity" : "configuration")
    if (keyboardMode) Qt.callLater(function() { panel.forceActiveFocus() })
  }
  function pauseEvent() {
    if (hideTimer.running) { eventRemaining = Math.max(0, eventDeadline - Date.now()); hideTimer.stop() }
    pauseTransient()
  }
  function resumeEvent() {
    if (opened && duration > 0 && !hovered && !displayChooserOpen && !notificationCenterOpen) {
      hideTimer.interval = Math.max(1200, eventRemaining); eventDeadline = Date.now() + hideTimer.interval; hideTimer.restart()
    }
    resumeTransient()
  }
  function openNotification() { if (notificationKey) IpcRegistry.call("notifications", "openFromIsland", [notificationKey]); close() }
  onHoveredChanged: { if (hovered) pauseEvent(); else resumeEvent() }
  onClusterHoveredChanged: { if (clusterHovered) pauseTransient(); else resumeTransient() }
  onNotificationCenterOpenChanged: { if (notificationCenterOpen) pauseEvent(); else resumeEvent() }
  onDisplayChooserOpenChanged: { if (displayChooserOpen) pauseEvent(); else resumeEvent() }
  Timer { id: hideTimer; onTriggered: { root.opened = false } }
  Timer { interval: 1000; running: true; repeat: true; onTriggered: root.now = new Date() }
  function previewCategory(category) {
    openingPointerX = cluster.x + clusterHover.point.position.x
    if (category === "clock" || category === "event") { captureOrigin(category); chooseDefaultCategory(); hubTransitions.showPreview(); return }
    if (category === "notification") { captureOrigin("notification"); hubTransitions.showPreview(); notificationCenterOpen = true; return }
    if (category !== "music" && category !== "agents" && category !== "timer") return
    // A hover preview never focuses a separately pinned window.
    if (panelSettings(category).enabled !== true) openCategory(category, true)
  }

  Connections {
    target: UPower
    function onOnBatteryChanged() {
      root.open(JSON.stringify({icon: UPower.onBattery ? "󰁹" : "󰂄",
        message: strings.t(UPower.onBattery ? "battery" : "charging"),
        detail: root.battery && root.battery.isPresent ? Commons.I18n.formatNumber(Math.round(root.battery.percentage * 100)) + "%" : ""}))
    }
  }

  ShellIpc {
    target: "osd"
    function show(payloadJson: string): string { root.open(payloadJson); return "ok" }
    function close(): string { root.close(); return "ok" }
    function state(): string { return root.opened ? "open" : "closed" }
    function ping(): string { return "ok" }
  }
  ShellIpc {
    target: "island"
    function clockHostState(): string { return JSON.stringify({enabled: root.islandEnabled, width: cluster.implicitWidth, screen: window.screen ? window.screen.name : ""}) }
    function clockLabel(label: string): string { root.barClockLabel = label.slice(0, 100); return "ok" }
    function setNotificationQuiet(value: string): string { root.notificationQuiet = value === "on"; return "ok" }
    function refreshNotificationHistory(): string { root.syncNotificationHistory(); return "ok" }
    function expand(): string {
      if (!root.islandEnabled) { root.islandEnabled = true; root.savePreferences() }
      if (!root.expandedAny) root.captureOrigin(root.islandEnabled ? root.expandedCategory : "configuration")
      root.focusHub(false)
      return "ok"
    }
    function keyboard(): string {
      if (root.islandEnabled) {
        root.islandEnabled = false
        root.savePreferences()
        root.close()
      } else {
        root.islandEnabled = true
        root.savePreferences()
      }
      return "ok"
    }
    function collapse(): string { root.close(); return "ok" }
    function setLayout(payload: string): string { return root.setLayout(payload) ? "ok" : "invalid layout" }
    function setShortcut(value: string): string { root.setShortcut(value); return "pending" }
    function setStyle(name: string): string { return root.setStyle(name) ? "ok" : "invalid style or preferences not ready" }
    function toggleStyle(): string { return root.setStyle(root.notch ? "island" : "notch") ? root.appearance : "preferences not ready" }
    function setDisplay(name: string): string { return root.setDisplay(name) ? "ok" : "display unavailable or preferences not ready" }
    function toggleDisplays(): string { root.toggleDisplays(); return "ok" }
    function selectTab(name: string): string { return root.selectTab(name) ? "ok" : "invalid tab" }
    function openCategory(name: string): string { return root.openCategory(name) ? "ok" : "invalid category" }
    function timerSetup(): string { root.openTimerSetup(); return "ok" }
    function pinCategory(name: string): string { return root.pinCategory(name) ? "ok" : "invalid category" }
    function unpinCategory(name: string): string { return root.unpinCategory(name) ? "ok" : "invalid category" }
    function selectAgent(provider: string, session: string): string { return root.selectAgent(provider, session) ? "ok" : "invalid identity" }
    function agentList(): string { root.agentsView = "list"; return "ok" }
    function clearAgentInspection(): string { root.selectedAgentKey = ""; root.agentsView = "list"; return "ok" }
    function followAgent(): string { root.followAutomatically(); return "ok" }
    function followSession(provider: string, session: string): string { return root.followAgent(provider, session) ? "ok" : "invalid identity" }
    function ingestNotification(payloadJson: string): string { root.ingestNotification(payloadJson); return "ok" }
    function bell(): string { root.bell(); return "ok" }
    function overflow(): string { root.openOverflow(); return "ok" }
    function markNotificationsRead(): string { root.markAllNotificationsRead(); return "ok" }
    function state(): string {
      return JSON.stringify({expanded: root.expandedAny, event: root.opened, media: root.hasMedia,
        playing: root.playing, title: root.player ? root.player.trackTitle : "",
        message: root.message, width: root.expandedAny ? panel.width : cluster.width, height: root.expandedAny ? panel.height : cluster.height,
        targetWidth: panel.expandedWidth, targetHeight: root.expandedAny ? panel.expandedHeight : cluster.height,
        morph: panel.morph, motionEnabled: root.motionEnabled, reduceMotion: root.reduceMotion || Style.reduceMotion,
        panelX: panel.x, panelY: panel.y, clusterX: cluster.x, clusterY: cluster.y,
        clusterWidth: cluster.width, clusterBudget: root.clusterModel.budget, narrow: root.clusterModel.narrow,
        compactPositions: root.clusterModel.positions, compactWidths: root.clusterModel.widths, musicAgentProviders: root.musicAgentProviders,
        compactMediaTitle: {width: musicTitle.width, naturalWidth: musicTitle.implicitWidth, overflow: musicTitle.overflow, scrolling: musicTitle.scrolling, offset: musicTitle.offset},
        placement: root.placement, preferredCategory: root.preferredCategory, categoryOrder: root.categoryOrder,
        userOrdered: root.userOrdered, compactWidthLimit: root.compactWidthLimit, shortcut: root.shortcut,
        overflowKinds: root.clusterModel.overflow, overflowOpen: root.overflowOpen, contentView: root.contentView,
        focusGrab: focusGrab.active, categoryTabs: categoryTabs.model, headerTargets: headerTabs.navigationTargets(),
        compactHeight: root.compactPillHeight, surfaceWidth: window.width, surfaceHeight: window.height, style: root.appearance,
        cardY: panel.y, topRadius: root.notch ? 0 : 18, codex: root.codex, session: root.codex, agents: root.agentCluster,
        screenName: window.screen ? window.screen.name : "",
        display: root.displayChoice, displayMissing: root.displayMissing,
        displays: root.connectedScreens.map(function(screen) { return screen.name }),
        displayChooserOpen: root.displayChooserOpen, activeTab: root.activeTab,
        lyricsVisible: root.lyricsVisible, lyricIndex: root.lyricIndex, musicPanelHeight: musicView.implicitHeight, canSeek: !!root.player && root.player.canSeek, shuffleSupported: !!root.player && root.player.shuffleSupported, repeatSupported: !!root.player && root.player.loopSupported, lyricsStatus: root.lyricStatus, lyricCount: root.lyricLines.length, lyricActive: !!root.lyricLine,
        position: root.player && root.player.positionSupported ? root.player.position : -1,
        hardware: hardwarePanel.navigationTargets(),
        audio: {presetCount: audioPresetView.presets.length, activePreset: audioPresetView.activePreset,
          operation: audioPresetView.operation, message: audioPresetView.messageKey},
        displayLayout: displayClient.status, displayConfirmationFocused: displaysPanel.confirmationHasFocus,
        // Keep in sync with the installer check for the active plugin payload.
        uiRevision: 44, clock: root.clockText, islandEnabled: root.islandEnabled, pinned: root.pinned, pinnedPanels: root.pinnedPanels, pinnedGeometry: {music: musicPin.geometry, agents: agentsPin.geometry}, hovered: root.hovered || root.clusterHovered, keyboardMode: root.keyboardMode,
        timer: {phase: activityTimer.phase, active: activityTimer.active, remainingSeconds: activityTimer.remainingSeconds, deadline: activityTimer.deadline, minutes: activityTimer.minutes, storageFailed: activityTimer.storageFailed}, timerSetupOpen: root.timerSetupOpen,
        expandedCategory: root.expandedCategory, clusterKinds: root.clusterKinds,
        agentNavigation: agentsPanel.navigationTargets(), agentNavigationOrigin: agentsPanel.mapToItem(panel, 0, 0), agentDetail: agentsPanel.detail, selectedAgentKey: root.selectedAgentKey, followedAgentKey: root.effectiveFollowedAgentKey, agentPanelHeight: agentsPanel.implicitHeight, agentIconRotating: compactAgentRows.some(function(a) { return a.phase === "working" }) && root.motionEnabled && agentPill.visible, agentIconBreathing: false,
        agentCount: root.agentCluster.total, agentAttentionCount: root.agentCluster.attentionCount,
        compactSessionVisible: agentPill.visible, compactSessionText: root.compactSessionLabel, compactAgentText: root.compactAgentText, compactUsageText: root.compactUsageText,
        notification: root.notification, titleLines: 0, bodyLines: 0, eventTimerRunning: hideTimer.running,
        unreadCount: root.unreadCount, notificationCenterOpen: root.notificationCenterOpen, panelOpen: root.panelOpen,
        notificationItems: root.notificationQueue, urgentCount: root.urgentCount, notificationQuiet: root.notificationQuiet, transientKey: root.transientNotificationKey, transientTimerRunning: transientTimer.running, transientNotification: root.transientNotificationActive, overflowCount: root.clusterModel.overflow.length, agentsView: root.agentsView})
    }
  }

  PinnedPanel { id: musicPin; hub: root; category: "music" }
  PinnedPanel { id: agentsPin; hub: root; category: "agents" }

  DisplayWindow {
    id: window
    outputScreen: root.selectedScreen
    requestedVisible: root.islandEnabled
    onScreenChanged: {
      hubTransitions.outputChanged()
      root.hovered = false; root.clusterHovered = false
      if (displayClient.holding && root.panelOpen && screen) {
        root.focusPrimed = false
        focusPrime.restart()
        Qt.callLater(displaysPanel.focusConfirmation)
      }
    }
    anchors.top: true
    implicitWidth: screen ? screen.width : 1120
    implicitHeight: screen ? screen.height : 620
    margins.top: 0
    color: "transparent"
    surfaceFormat.opaque: false
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "dynamic-island"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.panelOpen ? (root.focusPrimed && !displayClient.holding ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive) : WlrKeyboardFocus.None
    mask: Region {
      PillRegion { pill: clockPill }
      PillRegion { pill: eventPill }
      PillRegion { pill: notificationPill }
      PillRegion { pill: musicPill }
      PillRegion { pill: agentPill }
      PillRegion { pill: timerPill }
      PillRegion { pill: overflowPill }
      Region {
        x: Math.floor(panel.x); y: Math.floor(panel.y)
        width: root.islandEnabled && panel.visible ? Math.ceil(panel.x + panel.width) - x : 0
        height: root.islandEnabled && panel.visible ? Math.ceil(panel.y + panel.height) - y : 0
      }
    }
    HyprlandFocusGrab {
      id: focusGrab
      windows: [window]
      // Clearing our own focus during collapse must not start a second close.
      onCleared: if (root.expandedAny && !root.closingPanel) root.close()
    }

    // ---- Compact cluster (independent pills) ----
    Item {
      id: cluster
      property real drawnWidth: 0
      property bool widthReady: false
      // Use the width drawn on this frame so both edges resize around the same midpoint.
      x: Island.placedX("center", window.width, width)
      y: Math.max(0, (Style.bar.sizeHorizontal - root.compactPillHeight) / 2)
      visible: root.islandEnabled && panel.amount < 1
      enabled: !root.expandedAny
      opacity: 1 - panel.amount
      implicitWidth: root.clusterModel.width
      implicitHeight: root.compactPillHeight
      width: drawnWidth
      height: implicitHeight
      CompactGeometryAnimation { id: clusterWidth; target: cluster; property: "drawnWidth" }
      Component.onCompleted: { drawnWidth = implicitWidth; widthReady = true }
      onImplicitWidthChanged: if (widthReady) root.moveCompactGeometry(clusterWidth, implicitWidth, root.compactMotionEnabled)
      Connections {
        target: root
        function onCompactMotionEnabledChanged() {
          if (!root.compactMotionEnabled) root.moveCompactGeometry(clusterWidth, cluster.implicitWidth, false)
        }
      }
      HoverHandler {
        id: clusterHover
      }
      Item {
        id: clusterRow
        width: parent.width; height: root.compactPillHeight

        CompactPill {
          id: clockPill
          kind: "clock"; accessibleName: root.clockText
          participating: root.clusterKinds.indexOf("clock") >= 0
          accentColor: root.mutedInk
          onClicked: root.openBarPanel("omarchy.clock")
          Label { id: clockCompactText; anchors.left: parent.left; anchors.leftMargin: 12; anchors.verticalCenter: parent.verticalCenter; width: Math.max(0, parent.width - 24 - root.agentIndicatorWidth); horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: root.clockText; font.pixelSize: 11; font.bold: true }
          MouseArea { anchors.fill: parent; acceptedButtons: Qt.RightButton | Qt.MiddleButton; cursorShape: Qt.PointingHandCursor; z: 1
            onClicked: function(mouse) { if (mouse.button === Qt.MiddleButton) timezonePicker.running = true; else IpcRegistry.call("omarchy.clock", "cycleFormat", []) } }
        }

        CompactPill {
          id: eventPill
          kind: "event"; participating: root.clusterKinds.indexOf("event") >= 0
          accessibleName: root.message
          onClicked: {}
          Row {
            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12 + root.agentIndicatorWidth; spacing: 8
            Label { width: 20; anchors.verticalCenter: parent.verticalCenter; text: root.icon; horizontalAlignment: Text.AlignHCenter; font.pixelSize: 14 }
            ProgressBar { width: Math.max(0, parent.width - 78); anchors.verticalCenter: parent.verticalCenter; visible: root.progress >= 0; value: root.progress; accentColor: root.ink }
            Label { width: root.progress >= 0 ? 42 : Math.max(0, parent.width - 28); anchors.verticalCenter: parent.verticalCenter; text: root.message; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight; font.pixelSize: 11 }
          }
        }

        CompactPill {
          id: notificationPill
          participating: root.clusterKinds.indexOf("notification") >= 0
          kind: "notification"; accessibleName: root.transientNotificationSummary
          accentColor: root.notificationColor(root.transientNotificationPriority)
          onClicked: root.bell()
          Row { anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12 + root.agentIndicatorWidth; spacing: 8
            Label { id: notificationBell; anchors.verticalCenter: parent.verticalCenter; text: "󰂚"; font.pixelSize: 12; color: root.ink
              // Scale bell shake durations through Style.duration() with OutCubic easing for snappy feedback.
              SequentialAnimation on rotation { running: root.motionEnabled && root.transientNotificationActive; loops: 1; NumberAnimation { to: -12; duration: Style.duration(60); easing.type: Easing.OutCubic } NumberAnimation { to: 12; duration: Style.duration(100); easing.type: Easing.OutCubic } NumberAnimation { to: 0; duration: Style.duration(80); easing.type: Easing.OutCubic } }
            }
            Column { anchors.verticalCenter: parent.verticalCenter; width: parent.width - 24
              Label { visible: false; width: parent.width; text: root.transientNotificationApp || strings.t("notification"); font.pixelSize: 10; color: root.quietInk; elide: Text.ElideRight }
              Label { id: notifText; width: parent.width; text: root.transientNotificationSummary; font.pixelSize: 12; elide: Text.ElideRight }
            }
          }
        }

        CompactPill {
          id: musicPill
          participating: root.clusterKinds.indexOf("music") >= 0
          kind: "music"; accessibleName: strings.t("music") + ": " + (root.player ? root.player.trackTitle : "")
          accentColor: "#909090"
          onClicked: {}
          Row {
            id: musicRow
            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12 + root.musicIndicatorWidth + (root.musicAgentProviders.length ? 9 : 0); spacing: 8
            readonly property real controlWidth: 80
            Row {
              width: 18; height: Math.min(20, parent.height - 4); spacing: 2; anchors.verticalCenter: parent.verticalCenter
              Repeater { model: 5; delegate: Rectangle {
                required property int index
                width: 2; height: 3 + (parent.height - 3) * Math.max(0, Math.min(1, root.audioLevels[index] || 0)); radius: 1; color: root.mutedInk; anchors.verticalCenter: parent.verticalCenter
              } }
            }
            Rectangle { width: Math.min(18, parent.height - 4); height: width; radius: 5; anchors.verticalCenter: parent.verticalCenter; color: "#1c1c1c"; clip: true
              Image { anchors.fill: parent; source: root.player && /^file:/.test(root.player.trackArtUrl) ? root.player.trackArtUrl : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true }
              Label { anchors.centerIn: parent; text: "󰝚"; visible: !parent.children[0] || parent.children[0].status !== Image.Ready; font.pixelSize: 11; color: root.mutedInk }
            }
            Column { anchors.verticalCenter: parent.verticalCenter; width: Math.max(0, parent.width - musicRow.controlWidth); spacing: 2
              CompactMediaTitle {
                id: musicTitle
                width: Math.max(0, parent.width); height: implicitHeight
                targetWidth: Math.max(0, musicPill.targetWidth - musicRow.anchors.leftMargin - musicRow.anchors.rightMargin - musicRow.controlWidth)
                text: root.hasMedia ? Music.compactMediaText(root.player.trackTitle, root.compactLyric) : ""
                font.family: Style.font.family; font.pixelSize: 12; color: root.ink
                motionEnabled: root.motionEnabled
                active: root.playing && musicPill.visible && !root.expandedAny && root.islandEnabled
              }
              Label { width: parent.width; visible: false; text: root.hasMedia ? (root.player.trackArtist || "") : ""; font.pixelSize: 10; color: root.mutedInk; elide: Text.ElideRight }
              Rectangle { width: parent.width; height: 2; radius: 1; color: "#2d2d2d"; visible: false
                Rectangle { width: parent.width * Math.max(0, Math.min(1, root.mediaPosition / root.mediaLength)); height: 2; radius: 1; color: "#909090" }
              }
            }
            Control { width: 20; height: 20; radius: 7; anchors.verticalCenter: parent.verticalCenter; text: root.playing ? "󰏤" : "󰐊"; accessibleName: strings.t(root.playing ? "pause" : "play"); enabled: !!root.player && root.player.canTogglePlaying; onClicked: root.player.togglePlaying() }
          }
        }

        CompactPill {
          id: agentPill
          participating: root.clusterKinds.indexOf("agents") >= 0
          kind: "agents"; accessibleName: strings.t("agents") + ": " + root.compactAgentText
          accentColor: root.agentCluster.attentionCount > 0 ? root.warning : root.phaseAccent
          onClicked: {}
          Row { anchors.centerIn: parent; spacing: 8
            Repeater {
              model: root.compactAgentRows.slice(0, 3)
              delegate: Row {
                required property var modelData
                required property int index
                spacing: 8
                Accessible.role: Accessible.Grouping
                Accessible.name: modelData.providerLabel + "; " + strings.t("agent." + modelData.phase)
                Label { visible: index > 0; text: "|"; color: root.mutedInk; font.pixelSize: 11 }
                AgentProviderIcon { width: 18; provider: modelData.provider; motion: false }
                Label { text: root.compactFiveHour(modelData); visible: !!text; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter }
                AgentIcon { width: 18; height: 18; phase: modelData.phase; activity: modelData.activity || ""; motion: root.motionEnabled }
              }
            }
            Label { visible: root.compactAgentRows.length > 3; width: 18; text: "+" + (root.compactAgentRows.length - 3); font.pixelSize: 10 }
          }
        }

        CompactPill {
          id: timerPill
          participating: root.clusterKinds.indexOf("timer") >= 0
          kind: "timer"; accessibleName: strings.t("timerRemaining").arg(activityTimer.displayTime)
          accentColor: "#c1c1c1"
          onClicked: {}
          TimerCompact { hub: root; anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12 + root.agentIndicatorWidth }
        }

        CompactPill {
          id: overflowPill
          participating: false
          kind: "overflow"; accessibleName: strings.t("moreActivities").arg(root.clusterModel.overflow.length); accentColor: root.mutedInk
          onClicked: root.openOverflow()
          Label { anchors.centerIn: parent; text: strings.t("moreActivities").arg(root.clusterModel.overflow.length); font.pixelSize: 10; color: root.mutedInk }
        }


      }
    }

    // ---- One interruptible surface, shared by categories and utilities ----
    HubSurface {
      id: panel
      expanded: root.expandedAny
      motion: root.panelMotionEnabled
      attached: root.notch
      y: cluster.y
      compactX: root.expandedAny ? root.openingX : cluster.x + (root.clusterModel.positions[root.surfaceOrigin] || 0)
      compactWidth: root.expandedAny ? root.openingWidth : root.clusterModel.widths[root.surfaceOrigin] || 280
      compactHeight: root.compactPillHeight
      expandedX: {
        const preferredX = Island.placedX(root.placement, window.width, expandedWidth)
        if (!root.hoverPreview) return preferredX
        // Keep the trigger covered, or keep the pointer inside when the pill is wider.
        const fitsTrigger = root.openingWidth <= expandedWidth
        const left = fitsTrigger ? root.openingX : root.openingPointerX
        const right = fitsTrigger ? root.openingX + root.openingWidth : root.openingPointerX + 1
        return Math.max(8, Math.min(window.width - expandedWidth - 8,
          Math.max(right - expandedWidth, Math.min(left, preferredX))))
      }
      expandedWidth: 440
      expandedHeight: Math.min(window.height - y - 8, panelContent.implicitHeight + 24)
      color: root.surfaceGlass
      border.width: 1; border.color: "#28dfdfdf"; clip: true
      focus: root.keyboardMode
      Keys.onEscapePressed: function(event) { root.withoutPanelMotion(root.close); event.accepted = true }
      HoverHandler { id: panelHover }

      Item {
        visible: root.surfaceOrigin === "music" && root.contentView === "music" && panel.amount < 0.999
        opacity: 1 - panelScroll.opacity
        x: 8 + 8 * panel.amount
        y: 5 + 79 * panel.amount
        width: panel.width - x * 2; height: 34 + 86 * panel.amount
        Rectangle {
          width: 34 + 86 * panel.amount; height: width; radius: 9 + 7 * panel.amount
          color: "#1c1c1c"; clip: true
          Image { id: continuityArt; anchors.fill: parent; source: root.player && /^file:/.test(root.player.trackArtUrl) ? root.player.trackArtUrl : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true }
          Label { anchors.centerIn: parent; visible: continuityArt.status !== Image.Ready; text: "󰝚"; color: "#909090" }
        }
        Label { x: 48 + 90 * panel.amount; width: Math.max(0, parent.width - x); anchors.verticalCenter: parent.verticalCenter
          text: root.player ? root.player.trackTitle : ""; font.pixelSize: 12 + 7 * panel.amount; elide: Text.ElideRight }
      }

      Flickable {
        id: panelScroll
        anchors.fill: parent; anchors.margins: 12
        contentWidth: width; contentHeight: panelContent.implicitHeight
        opacity: 0
        property real pageOpacity: 1
        scale: root.panelMotionEnabled ? 0.98 + 0.02 * opacity : 1
        transformOrigin: Item.Top
        // Ease panel opacity out quickly so entering/exiting content responds immediately with the surface morph.
        NumberAnimation { id: panelFade; target: panelScroll; property: "opacity"; easing.type: Easing.OutCubic }
        // Match AgentView's 160ms OutCubic entrance so tab page reveals feel cohesive across expanded views.
        NumberAnimation { id: pageReveal; target: panelScroll; property: "pageOpacity"; to: 1; duration: Style.duration(160); easing.type: Easing.OutCubic }
        function resetScroll() { cancelFlick(); contentY = 0 }
        function updateVisibility(animate) {
          const endpoint = root.expandedAny ? 1 : 0
          panelFade.stop()
          if (!animate || !root.panelMotionEnabled || opacity === endpoint) { opacity = endpoint; return }
          panelFade.from = opacity
          panelFade.to = endpoint
          panelFade.duration = Style.duration(root.expandedAny ? 180 : 130)
          panelFade.start()
        }
        function settlePage() { pageReveal.stop(); pageOpacity = 1 }
        function revealPage() {
          if (!root.panelMotionEnabled) { settlePage(); return }
          const start = pageReveal.running ? pageOpacity : 0.90
          pageReveal.stop()
          pageOpacity = start
          pageReveal.from = start
          pageReveal.start()
        }
        clip: true; boundsBehavior: Flickable.StopAtBounds
        Controls.ScrollBar.vertical: Controls.ScrollBar {
          // Preset rows share the hub scroll area so keyboard reveal can reach them.
          policy: ["audio", "hardware", "displays", "configuration", "notifications"].indexOf(root.contentView) >= 0 && panelScroll.contentHeight > panelScroll.height ? Controls.ScrollBar.AlwaysOn : Controls.ScrollBar.AlwaysOff
          width: 3
          contentItem: Rectangle { implicitWidth: 3; radius: 1; color: "#929292" }
          background: Item {}
        }
        Column {
        id: panelContent
        x: 0; width: panel.expandedWidth - root.inset * 2; spacing: root.expandedCategory === "music" ? 8 : 12

        Row { id: desktopControls; width: parent.width; spacing: 8; enabled: !displayClient.holding
          readonly property real trailingWidth: worldClockControl.width + weatherControl.width + dismissControl.width + spacing * 3
          Action {
            id: panelClock
            width: Math.max(30, parent.width - desktopControls.trailingWidth); height: 26
            text: root.clockText; Accessible.name: strings.t("openCalendar")
            onClicked: root.openBarPanel("omarchy.clock")
            MouseArea {
              anchors.fill: parent; acceptedButtons: Qt.RightButton | Qt.MiddleButton
              cursorShape: Qt.PointingHandCursor
              onClicked: function(mouse) {
                if (mouse.button === Qt.MiddleButton) { root.withoutPanelMotion(root.close); timezonePicker.running = true }
                else IpcRegistry.call("omarchy.clock", "cycleFormat", [])
              }
            }
          }
          Control { id: worldClockControl; width: 28; height: 26; text: "󰇧"; accessibleName: strings.t("openWorldClock"); onClicked: root.openBarPanel("omarchy.elsewhen") }
          Control { id: weatherControl; width: 28; height: 26; text: "󰖐"; accessibleName: strings.t("openWeather"); onClicked: root.openBarPanel("omarchy.weather") }
          Action { id: dismissControl; width: 64; height: 26; text: strings.t("dismiss"); onClicked: root.close() }
        }

        // System controls share the activity tab row even when no media plays.
        Row {
          id: headerTabs
          width: parent.width; spacing: 6; enabled: !displayClient.holding
          function navigationTargets() {
            // Live input checks use the rendered controls, including tab width and scroll changes.
            const targets = {}
            function center(item) { return item.mapToItem(panel, item.width / 2, item.height / 2) }
            for (let i = 0; i < categoryTabs.count; i++) {
              const tab = categoryTabs.itemAt(i)
              if (tab) targets[tab.modelData] = center(tab)
            }
            targets.notifications = center(headerBell)
            targets.configuration = center(headerSettings)
            return targets
          }
          Repeater {
            id: categoryTabs
            model: {
              var tabs = []
              if (root.hasMedia || root.expandedCategory === "music") tabs.push("music")
              if (root.hasAgents || root.expandedCategory === "agents") tabs.push("agents")
              if (activityTimer.active) tabs.push("timer")
              // Output presets remain available when there is no media player.
              tabs.push("audio")
              tabs.push("hardware")
              tabs.push("displays")
              return tabs
            }
            delegate: Action {
              required property string modelData
              width: 36; height: 32; textSize: 16; textOffset: -2
              text: modelData === "audio" ? "󰕾" : modelData === "hardware" ? "󰻠" : modelData === "displays" ? "󰍹" : modelData === "music" ? "󰝚" : modelData === "agents" ? "󰚩" : "󰥔"
              Rectangle { visible: modelData === "agents" && root.agentCluster.attentionCount > 0; width: 5; height: 5; radius: 2.5; color: root.warning; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 4 }
              Accessible.name: strings.t(modelData)
              HoverHandler { id: categoryHover }
              Controls.ToolTip.visible: (["audio", "hardware", "displays"].indexOf(modelData) >= 0) && (categoryHover.hovered || activeFocus)
              Controls.ToolTip.text: strings.t(modelData)
              selected: root.expandedCategory === modelData && !root.timerSetupOpen && !root.displayChooserOpen && !root.notificationCenterOpen && !root.overflowOpen
              Accessible.role: Accessible.PageTab
              Accessible.selected: selected
              onClicked: root.activateCategoryTab(modelData, activeFocus)
              Keys.onLeftPressed: root.moveCategoryTab(modelData, -1)
              Keys.onRightPressed: root.moveCategoryTab(modelData, 1)
            }
          }
          Action { id: headerBell; width: 36; textSize: 16; textOffset: -2; text: "󰂚"; Accessible.name: strings.t("notificationsBell"); selected: root.notificationCenterOpen; onClicked: root.bell(root.hoverPreview) }
          Action { id: headerSettings; width: 36; textSize: 16; textOffset: -2; text: "󰒓"; Accessible.name: strings.t("configuration"); selected: root.displayChooserOpen; onClicked: root.selectTab(root.displayChooserOpen ? "activity" : "configuration", root.hoverPreview) }
        }
        Column {
          width: parent.width; spacing: 8; visible: root.contentView === "overflow"
          opacity: panelScroll.pageOpacity
          Label { text: strings.t("activities"); font.pixelSize: 16; font.bold: true }
          Repeater { model: root.clusterModel.overflow
            delegate: Action { required property string modelData; width: panelContent.width; height: 42
              text: strings.t(modelData === "notification" ? "notificationHistory" : modelData)
              onClicked: root.openCategory(modelData === "notification" ? "notifications" : modelData)
            }
          }
          Label { visible: root.clusterModel.overflow.length === 0; text: strings.t("allActivitiesVisible"); color: root.mutedInk }
        }

        // Urgent updates stay discoverable without replacing the selected activity.
        NotificationView {
          hub: root; compact: true
          width: parent.width
          visible: root.contentView !== "notifications" && root.transientNotificationActive && !!root.activeNotice.persistent
        }

        // Legacy OSD/notification preview event
        Rectangle {
          visible: root.opened && !root.displayChooserOpen && !root.notificationCenterOpen
          width: parent.width; radius: 14; color: "#10ffffff"; border.width: 1; border.color: "#12ffffff"; height: legacyCol.implicitHeight + 18
          Column { id: legacyCol; x: 10; y: 9; width: parent.width - 20; spacing: 6
            Row { width: parent.width; spacing: 8
              Rectangle { visible: !!root.icon; width: 26; height: 26; radius: 8; color: Qt.rgba(root.liveAccent.r, root.liveAccent.g, root.liveAccent.b, 0.16); Label { anchors.centerIn: parent; text: root.icon; color: root.liveAccent } }
              Column { width: parent.width - (root.icon ? 34 : 0)
                Label { width: parent.width; text: root.notification ? (root.appName || strings.t("notification")) : root.message; font.pixelSize: 13; font.bold: true; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight }
                Label { width: parent.width; text: root.detail; visible: !!root.detail; font.pixelSize: 10; color: root.mutedInk; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight }
              }
            }
            ProgressBar { visible: root.progress >= 0; width: parent.width; value: root.progress; accentColor: root.liveAccent }
            Row { visible: root.notification; width: parent.width; spacing: 8
              Action { width: (parent.width - 8) / 2; height: 28; text: strings.t("openNotification"); primary: true; enabled: !!root.notificationKey; onClicked: root.openNotification() }
              Action { width: (parent.width - 8) / 2; height: 28; text: strings.t("dismiss"); onClicked: root.opened = false }
            }
          }
        }

        // Music owns a dedicated, capability-aware mini-player.
        MusicView {
          id: musicView
          hub: root
          visible: root.contentView === "music"
          enabled: root.expandedAny
          opacity: panelScroll.pageOpacity
          width: parent.width
        }

        Item {
          width: parent.width; height: agentsPanel.implicitHeight
          visible: root.contentView === "agents" && !agentsPin.shown
          opacity: panelScroll.pageOpacity
          AgentView {
            id: agentsPanel
            availableHeight: Math.max(220, window.height - 150)
            hub: root
            width: parent.width
          }
        }

        NotificationView {
          hub: root
          visible: root.contentView === "notifications"
          historyOpen: root.notificationCenterOpen
          opacity: panelScroll.pageOpacity
          width: parent.width
        }

        TimerView {
          hub: root
          visible: root.contentView === "timer"
          opacity: panelScroll.pageOpacity
          width: parent.width
        }

        AudioPresetView {
          id: audioPresetView
          hub: root
          visible: root.expandedAny && root.contentView === "audio"
          opacity: panelScroll.pageOpacity
          width: parent.width
        }

        HardwareView {
          id: hardwarePanel
          hub: root
          visible: root.expandedAny && root.contentView === "hardware"
          opacity: panelScroll.pageOpacity
          width: parent.width
          onErrorChanged: if (error) panelScroll.contentY = 0
        }

        DisplayView {
          id: displaysPanel
          hub: root
          visible: root.expandedAny && root.contentView === "displays"
          opacity: panelScroll.pageOpacity
          width: parent.width
          status: displayClient.status
          error: displayClient.error
          busy: displayClient.busy
          onRequest: (action, fields) => displayClient.send(action, fields)
        }

        SettingsView {
          hub: root
          visible: root.contentView === "configuration"
          opacity: panelScroll.pageOpacity
          width: parent.width
        }
        }
      }
    }
  }

  // Region.item does not track an ancestor's animated placement reliably.
  // Express each input rectangle in window coordinates, including pill gaps.
  component PillRegion: Region {
    required property var pill
    readonly property bool active: root.islandEnabled && !root.expandedAny && pill.participating
    x: Math.floor(cluster.x + pill.x); y: Math.floor(cluster.y + pill.y)
    width: active ? Math.ceil(cluster.x + pill.x + pill.width) - x : 0
    height: active ? Math.ceil(cluster.y + pill.y + pill.height) - y : 0
  }

  component CompactPill: Rectangle {
    id: pill
    property string kind: ""
    property string accessibleName: kind
    property color accentColor: root.accent
    property bool participating: true
    readonly property bool reorderable: kind === "music" || kind === "agents" || kind === "timer"
    readonly property bool dragging: root.draggedPill === pill
    readonly property real targetX: root.clusterModel.positions[kind] || 0
    readonly property real targetWidth: root.clusterModel.widths[kind] || 36
    property real presentedX: 0
    property bool positionReady: false
    visible: participating
    enabled: participating
    signal clicked()
    x: presentedX
    width: participating ? cluster.width : targetWidth
    height: root.compactPillHeight; radius: height / 2
    clip: true
    topLeftRadius: root.notch ? 0 : radius; topRightRadius: topLeftRadius
    color: root.surfaceGlass
    border.width: activeFocus ? 2 : 1
    border.color: activeFocus ? root.ink : pillMouse.containsMouse ? accentColor : "#28dfdfdf"
    activeFocusOnTab: true
    Accessible.role: Accessible.Button; Accessible.name: accessibleName
    Accessible.description: strings.t("reorderHelp")
    Accessible.onPressAction: clicked()
    CompactGeometryAnimation { id: pillPosition; target: pill; property: "presentedX" }
    function settlePosition() {
      if (!positionReady || dragging) return
      root.moveCompactGeometry(pillPosition, targetX, root.compactMotionEnabled && participating)
    }
    Component.onCompleted: { presentedX = targetX; positionReady = true }
    onTargetXChanged: settlePosition()
    onParticipatingChanged: if (!participating) {
      if (dragging) root.draggedPill = null
      settlePosition()
    }
    Connections {
      target: root
      function onCompactMotionEnabledChanged() {
        if (!root.compactMotionEnabled) pill.settlePosition()
      }
    }
    Row {
      anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
      property var providers: pill.kind === "music" ? root.musicAgentProviders : root.agentProviders
      spacing: 8; visible: pill.kind !== "agents" && providers.length > 0
      Rectangle { visible: pill.kind === "music"; width: 1; height: Math.min(16, pill.height - 8); anchors.verticalCenter: parent.verticalCenter; color: "#66ffffff" }
      Repeater {
        model: parent.providers.slice(0, 3)
        delegate: AgentProviderIcon {
          required property string modelData
          provider: modelData
          agents: root.agentCluster.agents
          motion: pill.kind !== "agents" && root.motionEnabled
        }
      }
      Label { visible: parent.providers.length > 3; width: 18; anchors.verticalCenter: parent.verticalCenter; text: "+" + (parent.providers.length - 3); font.pixelSize: 10 }
    }
    Keys.onReturnPressed: clicked()
    Keys.onSpacePressed: clicked()
    Keys.onLeftPressed: function(event) { if (event.modifiers & Qt.AltModifier) root.withoutCompactMotion(() => root.moveCategory(kind, -1)); else event.accepted = false }
    Keys.onRightPressed: function(event) { if (event.modifiers & Qt.AltModifier) root.withoutCompactMotion(() => root.moveCategory(kind, 1)); else event.accepted = false }
    HoverHandler {
      onHoveredChanged: {
        if (hovered) {
          root.clusterHovered = true
          hubTransitions.pillEntered(pill.kind, !!root.draggedPill)
        } else {
          hubTransitions.pillLeft(pill.kind)
        }
      }
    }
    MouseArea {
      id: pillMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
      property real pressX: 0
      property real pressPillX: 0
      property real distance: 0
      onPressed: function(mouse) {
        distance = 0
        if (!pill.reorderable) return
        pressX = mapToItem(cluster, mouse.x, mouse.y).x
        pressPillX = pill.presentedX
        // Stop active position motion before manual drag takes over presentedX.
        pillPosition.stop()
        root.draggedPill = pill
        hubTransitions.cancelPreviewEntry()
      }
      onPositionChanged: function(mouse) {
        if (pressed && pill.dragging) {
          distance = mapToItem(cluster, mouse.x, mouse.y).x - pressX
          pill.presentedX = pressPillX + Math.max(-100, Math.min(100, distance))
        }
      }
      function finishDrag(reorder) {
        if (!pill.dragging) return
        if (reorder) root.moveCategory(pill.kind, distance > 0 ? 1 : -1)
        root.draggedPill = null
        pill.settlePosition()
      }
      onReleased: finishDrag(Math.abs(distance) > 40)
      onCanceled: finishDrag(false)
      onClicked: if (Math.abs(distance) <= 40) pill.clicked()
    }
  }

  component Label: Text {
    textFormat: Text.PlainText
    color: root.ink
    font.family: Style.font.family
    font.pixelSize: 12
  }

  component ProgressBar: Rectangle {
    id: meter
    property real value: 0
    property color accentColor: root.accent
    readonly property real targetValue: Math.max(0, Math.min(1, value))
    property real shownValue: 0
    width: parent ? parent.width : 100
    height: 4; radius: height / 2; color: "#2ad4d4d4"
    Rectangle { width: parent.width * meter.shownValue; height: parent.height; radius: parent.radius; color: parent.accentColor }
    NumberAnimation { id: fillMotion; target: meter; property: "shownValue"; duration: Style.duration(140); easing.type: Easing.OutCubic }
    function settle() { fillMotion.stop(); shownValue = targetValue }
    Component.onCompleted: settle()
    onVisibleChanged: settle()
    onTargetValueChanged: {
      if (!visible || !root.motionEnabled || shownValue === targetValue) { settle(); return }
      fillMotion.stop()
      fillMotion.from = shownValue
      fillMotion.to = targetValue
      fillMotion.start()
    }
    Connections { target: root; function onMotionEnabledChanged() { if (!root.motionEnabled) meter.settle() } }
  }

  component Action: Rectangle {
    property string text: ""
    property int textSize: 10
    property real textOffset: 0
    property bool selected: false
    property bool primary: false
    signal clicked()
    implicitWidth: actionLabel.implicitWidth + 12
    width: 120; height: 32; radius: 9
    // Keep the header flat between interactions and outline active controls.
    color: "transparent"
    opacity: enabled ? 1 : 0.45
    border.width: activeFocus || selected || primary || actionPointer.containsMouse ? 1 : 0
    border.color: activeFocus ? root.ink : selected || primary ? root.accent : "#8a8a8a"
    // Match IslandButton's subtle pointer-only tactile press while keeping keyboard activation instant.
    scale: actionPointer.pressed && enabled && root.motionEnabled ? 0.97 : 1
    Behavior on scale { enabled: root.motionEnabled; NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    Behavior on border.color { enabled: root.motionEnabled; ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    activeFocusOnTab: true
    onActiveFocusChanged: if (activeFocus) root.revealFocus(this)
    function activateImmediately() { if (enabled) root.withoutPanelMotion(() => clicked()) }
    Accessible.role: Accessible.Button; Accessible.name: text; Accessible.onPressAction: activateImmediately()
    Keys.onReturnPressed: activateImmediately()
    Keys.onSpacePressed: activateImmediately()
    Label { id: actionLabel; anchors.centerIn: parent; anchors.horizontalCenterOffset: parent.textOffset; width: parent.width - 12; horizontalAlignment: Text.AlignHCenter; text: parent.text; elide: Text.ElideRight; font.pixelSize: parent.textSize; font.bold: primary || selected }
    MouseArea { id: actionPointer; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (parent.enabled) parent.clicked() }
  }

  component Control: Rectangle {
    property string text: ""
    property string accessibleName: ""
    property bool primary: false
    signal clicked()
    width: 40; height: 32; radius: 11
    color: "transparent"
    opacity: enabled ? 1 : 0.35
    activeFocusOnTab: true
    onActiveFocusChanged: if (activeFocus) root.revealFocus(this)
    function activateImmediately() { if (enabled) root.withoutPanelMotion(() => clicked()) }
    Accessible.role: Accessible.Button; Accessible.name: accessibleName; Accessible.onPressAction: activateImmediately()
    Keys.onReturnPressed: activateImmediately()
    Keys.onSpacePressed: activateImmediately()
    border.width: activeFocus ? 2 : primary || pointer.containsMouse ? 1 : 0
    border.color: activeFocus ? root.ink : primary ? root.accent : "#8a8a8a"
    // Align inline transport/header controls with IslandButton's 0.97 pointer press scale.
    scale: pointer.pressed && enabled && root.motionEnabled ? 0.97 : 1
    Behavior on scale { enabled: root.motionEnabled; NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    Behavior on border.color { enabled: root.motionEnabled; ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    Label { anchors.centerIn: parent; text: parent.text; font.pixelSize: 18 }
    MouseArea { id: pointer; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (parent.enabled) parent.clicked() }
  }
}
