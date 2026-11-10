import QtQuick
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

Item {
  id: root

  // ---- Legacy event/OSD state (preserved) ----
  property bool opened: false
  property bool pinned: false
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
  readonly property string clockText: barClockLabel || now.toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), "HH:mm")
  property var shell: null

  // ---- Theme ----
  readonly property color accent: "#6EE7B7"
  readonly property color success: "#7ee787"
  readonly property color warning: "#f2cc60"
  readonly property color danger: "#ff7b72"
  readonly property color ink: "#f3f6fb"
  readonly property color mutedInk: "#A1A1AA"
  readonly property color quietInk: "#A1A1AA"
  readonly property color hairline: "#22d8dfef"
  readonly property color surfaceTop: "#f508090B"
  readonly property color surfaceBottom: "#f5101114"
  readonly property color liveAccent: notification ? accent : (progress >= 0 ? accent : "#8cb4ff")

  // ---- Media ----
  readonly property var players: Mpris.players.values
  readonly property var player: {
    for (var i = 0; i < players.length; i++) if (players[i].isPlaying) return players[i]
    return players.length ? players[0] : null
  }
  readonly property bool hasMedia: !!player && !!(player.trackTitle || player.trackArtist)
  readonly property bool playing: !!player && player.isPlaying
  property real mediaPosition: hasMedia && player.positionSupported ? Math.max(0, player.position) : -1
  property real mediaLength: hasMedia && player.lengthSupported ? Math.max(0, player.length) : -1
  readonly property bool hasMediaProgress: mediaLength > 0 && mediaPosition >= 0
  property var lyricLines: []
  property string lyricStatus: "unavailable"
  property string lyricLine: ""
  property int lyricIndex: -1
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
    interval: 200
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
  readonly property var agentCluster: Island.consolidateAgents(agentSnapshots.length ? agentSnapshots : [codex], selectedAgentKey)
  readonly property bool hasAgents: agentCluster.total > 0 && (agentCluster.primary && agentCluster.primary.phase !== "offline" || agentCluster.total > 1)
  readonly property var primaryAgent: agentCluster.primary || codex
  readonly property bool followingCodex: !!primaryAgent.sessionId || !!primaryAgent.threadId
  readonly property string codexLabel: strings.t("agent." + ((primaryAgent.phase) || "offline"))
  readonly property string compactSessionLabel: agentCluster.total > 1
    ? strings.t("agentsCompact").arg(agentCluster.total).arg(agentCluster.attentionCount).arg(codexLabel)
    : strings.t("agentCompact").arg(primaryAgent.providerLabel || "Codex").arg(codexLabel)
  readonly property color phaseAccent: {
    if (!followingCodex) return mutedInk
    var phase = primaryAgent.phase || "offline"
    if (phase === "working") return accent
    if (phase === "waiting") return warning
    if (phase === "ready") return success
    if (phase === "interrupted" || phase === "error") return danger
    return mutedInk
  }
  Process {
    id: codexStatus
    command: ["python3", "-u", decodeURIComponent(Qt.resolvedUrl("AgentStatus.py").toString().replace(/^file:\/\//, "")), "follow", "--snapshots"]
    running: true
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
      root.codex = {threadId: root.codex.threadId, providerLabel: root.codex.providerLabel, phase: "offline", title: root.codex.title}
      root.agentSnapshots = [root.codex]
      codexRestart.restart()
    }
  }
  Timer { id: codexRestart; interval: 5000; onTriggered: codexStatus.running = true }

  // ---- Notification history / priority plumbing ----
  property var notificationQueue: []
  property int unreadCount: 0
  property bool notificationCenterOpen: false
  property bool transientNotificationActive: false
  property string transientNotificationKey: ""
  property string transientNotificationApp: ""
  property string transientNotificationSummary: ""
  property string transientNotificationPriority: ""
  property real transientRemaining: 0
  property real transientDeadline: 0
  function ingestNotification(payload) {
    try {
      var p = typeof payload === "string" ? JSON.parse(payload || "{}") : (payload || {})
      var ev = Island.notificationEvent(p)
      if (ev.silent) return
      var merged = { read: false, ts: (typeof p.ts === "number" ? p.ts : Date.now() / 1000) }
      for (var k in p) merged[k] = p[k]
      for (var k2 in ev) merged[k2] = ev[k2]
      notificationQueue = Island.mergeNotificationQueue(notificationQueue, merged, 40)
      unreadCount = notificationQueue.filter(function(n) { return !n.read }).length
      if (ev.priority === "informational" || ev.priority === "important") {
        transientNotificationKey = ev.key
        transientNotificationApp = ev.app
        transientNotificationSummary = ev.summary
        transientNotificationPriority = ev.priority
        transientNotificationActive = true
        transientTimer.stop()
        transientRemaining = ev.duration || (ev.priority === "important" ? 4000 : 3000)
        transientTimer.interval = Math.max(1500, transientRemaining)
        transientDeadline = Date.now() + transientTimer.interval
        if (!expandedAny && !notificationCenterOpen) transientTimer.restart()
      } else if (ev.priority === "action" || ev.priority === "critical") {
        transientNotificationActive = false
        transientTimer.stop()
      }
    } catch (e) {}
  }
  function markAllNotificationsRead() {
    var out = []
    for (var i = 0; i < notificationQueue.length; i++) { var n = {}; for (var k in notificationQueue[i]) n[k] = notificationQueue[i][k]; n.read = true; out.push(n) }
    notificationQueue = out
    unreadCount = 0
  }
  function markNotificationRead(key) {
    var out = []
    for (var i = 0; i < notificationQueue.length; i++) {
      var n = {}; for (var k in notificationQueue[i]) n[k] = notificationQueue[i][k]
      if (n.key === key) n.read = true
      out.push(n)
    }
    notificationQueue = out
    unreadCount = notificationQueue.filter(function(n) { return !n.read }).length
  }
  function openNotificationFromHistory(key) {
    markNotificationRead(key)
    IpcRegistry.call("notifications", "openFromIsland", [key])
  }
  Timer { id: transientTimer; onTriggered: root.transientNotificationActive = false }
  function pauseTransient() { if (transientTimer.running) { transientRemaining = Math.max(0, transientDeadline - Date.now()); transientTimer.stop() } }
  function resumeTransient() {
    if (transientNotificationActive && !notificationCenterOpen && !clusterHovered && !pinned && transientRemaining > 0) {
      transientTimer.interval = Math.max(1200, transientRemaining)
      transientDeadline = Date.now() + transientTimer.interval
      transientTimer.restart()
    }
  }

  // ---- UI state ----
  property date now: new Date()
  property bool hovered: false
  property bool clusterHovered: false
  property bool keyboardMode: false
  property bool panelOpen: false
  property bool displayChooserOpen: false
  property string appearance: "island"
  readonly property bool notch: appearance === "notch"
  property bool preferencesReady: false
  property var savedPreferences: ({})
  property string displayChoice: "follow"
  property string activeTab: "activity"
  property string expandedCategory: "agents"
  readonly property bool expandedAny: opened || pinned || panelOpen || displayChooserOpen || notificationCenterOpen
  readonly property var battery: UPower.displayDevice
  readonly property int compactPillHeight: 58
  readonly property int inset: 16

  property string placement: "center"
  property string preferredCategory: "auto"
  property var categoryOrder: ["music", "agents", "timer"]
  property bool userOrdered: false
  property bool reduceMotion: false
  property int compactWidthLimit: 700
  property string shortcut: "SUPER + ALT + I"
  property string shortcutResult: ""
  property var activityRecency: ({})
  property bool overflowOpen: false
  property string surfaceOrigin: "agents"
  property real openingX: 0
  property real openingWidth: 280
  function captureOrigin(kind) {
    surfaceOrigin = kind
    openingX = cluster.x + (clusterModel.positions[kind] || 0)
    openingWidth = clusterModel.widths[kind] || 280
  }
  function chooseDefaultCategory() {
    if ((preferredCategory === "music" && hasMedia) || (preferredCategory === "agents" && hasAgents)) expandedCategory = preferredCategory
  }
  property bool keyboardInstant: false
  property bool focusPrimed: false
  readonly property bool motionEnabled: !Style.reduceMotion && !reduceMotion && !keyboardInstant
  readonly property string requestedView: displayChooserOpen ? "configuration" : notificationCenterOpen ? "notifications" : overflowOpen ? "overflow" : expandedCategory
  property string contentView: "agents"
  property bool contentReady: false
  readonly property string agentActivitySignature: agentSnapshots.map(function(a) { return a.provider + a.sessionId + a.phase }).join("|")
  function noteActivity(kind) {
    var next = Object.assign({}, activityRecency); next[kind] = Date.now(); activityRecency = next
  }
  onHasMediaChanged: if (hasMedia) noteActivity("music")
  onAgentActivitySignatureChanged: noteActivity("agents")
  readonly property var clusterModel: Island.compactLayout({
    notification: { active: transientNotificationActive },
    music: { active: hasMedia }, agents: {total: hasAgents ? agentCluster.total : 0, attentionCount: agentCluster.attentionCount},
    timer: { active: false }, availableWidth: Math.min(compactWidthLimit, window.width - 16),
    placement: placement, preferredCategory: preferredCategory, categoryOrder: categoryOrder,
    userOrdered: userOrdered, recency: activityRecency
  })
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
    Qt.callLater(function() {
      if (!root.expandedAny || !item.activeFocus) return
      var point = item.mapToItem(panelContent, 0, 0)
      if (point.y < panelScroll.contentY) panelScroll.contentY = Math.max(0, point.y - 4)
      else if (point.y + item.height > panelScroll.contentY + panelScroll.height)
        panelScroll.contentY = Math.max(0, Math.min(panelScroll.contentHeight - panelScroll.height, point.y + item.height - panelScroll.height + 4))
    })
  }
  function moveCategoryTab(from, delta) {
    keyboardInstant = true
    if (Commons.I18n.rightToLeft) delta = -delta
    var index = (categoryTabs.model.indexOf(from) + categoryTabs.count + delta) % categoryTabs.count
    openCategory(categoryTabs.model[index])
    Qt.callLater(function() { var tab = categoryTabs.itemAt(index); if (tab) tab.forceActiveFocus() })
  }
  function openOverflow() { if (!expandedAny) captureOrigin("overflow"); overflowOpen = true; notificationCenterOpen = false; displayChooserOpen = false; panelOpen = true }
  function bell() {
    if (notificationCenterOpen) { close(); return }
    if (!expandedAny) captureOrigin("bell")
    notificationCenterOpen = true; displayChooserOpen = false; overflowOpen = false; panelOpen = true
  }
  onRequestedViewChanged: {
    contentReady = false
    if (expandedAny && motionEnabled) contentSwitch.restart()
    else { contentSwitch.stop(); contentView = requestedView; contentReady = expandedAny }
  }
  onExpandedAnyChanged: {
    if (expandedAny) {
      contentView = requestedView; contentReady = !motionEnabled
      if (motionEnabled) contentSwitch.restart()
      
    } else { contentReady = false; contentSwitch.stop(); focusGrab.active = false; resumeTransient() }
  }
  onPanelOpenChanged: {
    if (panelOpen) {
      focusPrimed = false; focusPrime.restart()
      Qt.callLater(function() { panel.forceActiveFocus() })
    } else { focusPrime.stop(); focusGrab.active = false }
  }
  Timer { id: focusPrime; interval: 120; onTriggered: { root.focusPrimed = true; grabArm.restart() } }
  Timer { id: grabArm; interval: 30; onTriggered: if (root.panelOpen && !root.pinned) focusGrab.active = true }
  Timer { id: contentSwitch; interval: 100; onTriggered: { root.contentView = root.requestedView; panelScroll.contentY = 0; root.contentReady = true } }
  Process {
    id: shortcutProcess
    stdout: StdioCollector { onStreamFinished: {
      try { var result = JSON.parse(text); root.shortcutResult = result.message
        if (result.ok) { root.shortcut = result.shortcut; root.savePreferences() }
      } catch (e) { root.shortcutResult = strings.t("shortcutFailed") }
    } }
  }
  function setShortcut(value) {
    if (shortcutProcess.running) return
    shortcutProcess.command = ["python3", decodeURIComponent(Qt.resolvedUrl("ConfigureShortcut.py").toString().replace(/^file:\/\//, "")), value]
    shortcutProcess.running = true
  }
  readonly property bool mediaWithCodex: hasMedia && playing && followingCodex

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
    saved.placement = placement; saved.preferredCategory = preferredCategory; saved.categoryOrder = categoryOrder
    saved.userOrdered = userOrdered; saved.reduceMotion = reduceMotion; saved.compactWidth = compactWidthLimit; saved.shortcut = shortcut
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
      root.appearance = saved.style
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
    try {
      var p = JSON.parse(payloadJson || "{}")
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
      hideTimer.stop(); eventRemaining = duration; if (!expandedAny) captureOrigin(clusterKinds[0] || "clock"); opened = true
      if (notification) ingestNotification({ key: notificationKey, app: appName, summary: message, detail: detail, urgency: 1, ts: Date.now() / 1000 })
      resumeEvent()
    } catch (e) { console.warn("Dynamic Island: invalid payload") }
  }
  function close() {
    keyboardMode = false; opened = false; pinned = false; hovered = false; panelOpen = false
    displayChooserOpen = false; notificationCenterOpen = false; overflowOpen = false; activeTab = "activity"; agentsView = "list"
    hoverExit.stop(); hideTimer.stop(); resumeTransient()
  }
  function openCategory(name) {
    if (!keyboardMode) keyboardInstant = false
    if (name === "notifications") { if (!notificationCenterOpen) bell(); return true }
    if (name !== "music" && name !== "agents") return false
    if (!expandedAny) captureOrigin(name)
    expandedCategory = name; notificationCenterOpen = false; displayChooserOpen = false; overflowOpen = false; panelOpen = true; noteActivity(name); return true
  }
  function selectTab(name) {
    if (name !== "activity" && name !== "configuration") return false
    if (!expandedAny) captureOrigin("configuration")
    activeTab = name; displayChooserOpen = name === "configuration"; notificationCenterOpen = false; overflowOpen = false; panelOpen = true; return true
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
    if (opened && duration > 0 && !hovered && !pinned && !displayChooserOpen && !notificationCenterOpen) {
      hideTimer.interval = Math.max(1200, eventRemaining); eventDeadline = Date.now() + hideTimer.interval; hideTimer.restart()
    }
    resumeTransient()
  }
  function openNotification() { if (notificationKey) IpcRegistry.call("notifications", "openFromIsland", [notificationKey]); close() }
  onHoveredChanged: { if (hovered) pauseEvent(); else resumeEvent() }
  onPinnedChanged: { if (pinned) focusGrab.active = false; else if (panelOpen) grabArm.restart(); if (pinned) pauseEvent(); else resumeEvent() }
  onClusterHoveredChanged: { if (clusterHovered) pauseTransient(); else resumeTransient() }
  onNotificationCenterOpenChanged: { if (notificationCenterOpen) pauseEvent(); else resumeEvent() }
  Timer { id: hideTimer; onTriggered: { root.opened = false } }
  Timer { interval: 1000; running: true; repeat: true; onTriggered: root.now = new Date() }
  Timer { id: hoverExit; interval: 120; onTriggered: { root.hovered = false; root.clusterHovered = false;  } }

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
    function clockLabel(label: string): string { root.barClockLabel = label.slice(0, 100); return "ok" }
    function expand(): string { if (!root.expandedAny) root.captureOrigin(root.expandedCategory); root.panelOpen = true; return "ok" }
    function keyboard(): string {
      if (root.keyboardMode) root.close()
      else { root.keyboardInstant = true; root.keyboardMode = true; root.chooseDefaultCategory(); root.captureOrigin(root.expandedCategory); root.panelOpen = true; Qt.callLater(function() { panel.forceActiveFocus() }) }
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
    function selectAgent(provider: string, session: string): string { root.selectedAgentKey = provider + "\0" + session; root.agentsView = "detail"; return "ok" }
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
        compactPositions: root.clusterModel.positions, compactWidths: root.clusterModel.widths,
        placement: root.placement, preferredCategory: root.preferredCategory, categoryOrder: root.categoryOrder,
        userOrdered: root.userOrdered, compactWidthLimit: root.compactWidthLimit, shortcut: root.shortcut,
        overflowKinds: root.clusterModel.overflow, overflowOpen: root.overflowOpen, contentView: root.contentView,
        focusGrab: focusGrab.active, categoryTabs: categoryTabs.model,
        compactHeight: root.compactPillHeight + 2, surfaceWidth: window.width, surfaceHeight: window.height, style: root.appearance,
        cardY: panel.y, topRadius: root.notch ? 0 : 18, codex: root.codex, session: root.codex, agents: root.agentCluster,
        screenName: window.screen ? window.screen.name : "",
        display: root.displayChoice, displayMissing: root.displayMissing,
        displays: root.connectedScreens.map(function(screen) { return screen.name }),
        displayChooserOpen: root.displayChooserOpen, activeTab: root.activeTab,
        lyricsVisible: root.lyricsVisible, lyricIndex: root.lyricIndex, musicPanelHeight: musicView.implicitHeight, canSeek: !!root.player && root.player.canSeek, shuffleSupported: !!root.player && root.player.shuffleSupported, repeatSupported: !!root.player && root.player.loopSupported, lyricsStatus: root.lyricStatus, lyricCount: root.lyricLines.length, lyricActive: !!root.lyricLine,
        position: root.player && root.player.positionSupported ? root.player.position : -1,
        uiRevision: 18, clock: root.clockText, pinned: root.pinned, hovered: root.hovered || root.clusterHovered, keyboardMode: root.keyboardMode,
        expandedCategory: root.expandedCategory, clusterKinds: root.clusterKinds,
        agentCount: root.agentCluster.total, agentAttentionCount: root.agentCluster.attentionCount,
        compactSessionVisible: agentPill.visible, compactSessionText: root.compactSessionLabel,
        notification: root.notification, titleLines: 0, bodyLines: 0, eventTimerRunning: hideTimer.running,
        unreadCount: root.unreadCount, notificationCenterOpen: root.notificationCenterOpen, panelOpen: root.panelOpen,
        transientNotification: root.transientNotificationActive, overflowCount: root.clusterModel.overflow.length, agentsView: root.agentsView})
    }
  }

  PanelWindow {
    id: window
    screen: root.selectedScreen
    onScreenChanged: { hoverExit.stop(); root.hovered = false; root.clusterHovered = false }
    anchors.top: true
    implicitWidth: screen ? screen.width : 1120
    implicitHeight: Math.min(620, screen ? screen.height : 620)
    margins.top: 0
    color: "transparent"
    surfaceFormat.opaque: false
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "dynamic-island"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.panelOpen ? (root.focusPrimed ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive) : WlrKeyboardFocus.None
    mask: Region {
      Region { item: !root.expandedAny && clockPill.visible ? clockPill : null }
      Region { item: !root.expandedAny && notificationPill.visible ? notificationPill : null }
      Region { item: !root.expandedAny && musicPill.visible ? musicPill : null }
      Region { item: !root.expandedAny && agentPill.visible ? agentPill : null }
      Region { item: !root.expandedAny && overflowPill.visible ? overflowPill : null }
      Region { item: !root.expandedAny ? bellPill : null }
      Region { item: !root.expandedAny ? configPill : null }
      Region { item: panel.visible ? panel : null }
    }
    HyprlandFocusGrab { id: focusGrab; windows: [window]; onCleared: if (root.expandedAny && !root.pinned) root.close() }

    // ---- Compact cluster (independent pills) ----
    Item {
      id: cluster
      property real drawnX: Island.placedX(root.placement, window.width, width)
      x: Math.max(8, Math.min(window.width - width - 8, drawnX))
      y: Style.bar.sizeHorizontal + 8
      visible: !root.expandedAny || panel.morph < 0.999
      enabled: !root.expandedAny
      opacity: 1 - panel.amount
      implicitWidth: root.clusterModel.width
      implicitHeight: root.compactPillHeight + 2
      width: implicitWidth; height: implicitHeight
      Behavior on drawnX { enabled: root.motionEnabled; SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.25 } }
      HoverHandler {
        onHoveredChanged: {
          if (hovered) { hoverExit.stop(); root.clusterHovered = true }
          else hoverExit.restart()
        }
      }
      Item {
        id: clusterRow
        width: parent.width; height: root.compactPillHeight

        CompactPill {
          id: clockPill
          kind: "clock"; accessibleName: root.clockText
          participating: root.clusterKinds.indexOf("clock") >= 0
          accentColor: root.mutedInk
          onClicked: { root.chooseDefaultCategory(); root.openCategory(root.expandedCategory) }
          Label { id: clockCompactText; anchors.centerIn: parent; width: parent.width - 16; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: root.clockText; font.pixelSize: 11; font.bold: true }
          MouseArea { anchors.fill: parent; acceptedButtons: Qt.RightButton | Qt.MiddleButton; cursorShape: Qt.PointingHandCursor; z: 1
            onClicked: function(mouse) { if (mouse.button === Qt.MiddleButton) timezonePicker.running = true; else IpcRegistry.call("omarchy.clock", "cycleFormat", []) } }
        }

        CompactPill {
          id: notificationPill
          participating: root.clusterKinds.indexOf("notification") >= 0
          kind: "notification"; accessibleName: root.transientNotificationSummary
          accentColor: root.transientNotificationPriority === "important" ? root.warning : root.accent
          onClicked: root.openCategory("notifications")
          Row { anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
            Label { anchors.verticalCenter: parent.verticalCenter; text: "󰂚"; font.pixelSize: 12; color: parent.parent.accentColor }
            Column { anchors.verticalCenter: parent.verticalCenter; width: parent.width - 24
              Label { width: parent.width; text: root.transientNotificationApp || strings.t("notification"); font.pixelSize: 8; color: root.quietInk; elide: Text.ElideRight }
              Label { id: notifText; width: parent.width; text: root.transientNotificationSummary; font.pixelSize: 10; elide: Text.ElideRight }
            }
          }
        }

        CompactPill {
          id: musicPill
          participating: root.clusterKinds.indexOf("music") >= 0
          kind: "music"; accessibleName: strings.t("music") + ": " + (root.player ? root.player.trackTitle : "")
          accentColor: "#FB7185"
          onClicked: root.openCategory("music")
          Row { anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 6
            Rectangle { width: 42; height: 42; radius: 9; anchors.verticalCenter: parent.verticalCenter; color: "#1B1C23"; clip: true
              Image { anchors.fill: parent; source: root.player && /^file:/.test(root.player.trackArtUrl) ? root.player.trackArtUrl : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true }
              Label { anchors.centerIn: parent; text: "󰝚"; visible: !parent.children[0] || parent.children[0].status !== Image.Ready; font.pixelSize: 11; color: root.mutedInk }
            }
            Column { anchors.verticalCenter: parent.verticalCenter; width: parent.width - 86; spacing: 4
              Label { id: musicTitle; width: parent.width; text: root.hasMedia ? root.player.trackTitle : ""; font.pixelSize: 12; elide: Text.ElideRight }
              Label { width: parent.width; text: root.hasMedia ? (root.player.trackArtist || "") : ""; font.pixelSize: 10; color: root.mutedInk; elide: Text.ElideRight }
              Rectangle { width: parent.width; height: 2; radius: 1; color: "#2C2D35"; visible: root.hasMediaProgress
                Rectangle { width: parent.width * Math.max(0, Math.min(1, root.mediaPosition / root.mediaLength)); height: 2; radius: 1; color: "#FB7185" }
              }
            }
            Control { width: 32; height: 32; radius: 10; anchors.verticalCenter: parent.verticalCenter; text: root.playing ? "󰏤" : "󰐊"; accessibleName: strings.t(root.playing ? "pause" : "play"); enabled: !!root.player && root.player.canTogglePlaying; onClicked: root.player.togglePlaying() }
          }
        }

        CompactPill {
          id: agentPill
          participating: root.clusterKinds.indexOf("agents") >= 0
          kind: "agents"; accessibleName: strings.t("agents") + ": " + root.compactSessionLabel
          accentColor: root.agentCluster.attentionCount > 0 ? root.warning : root.phaseAccent
          onClicked: root.openCategory("agents")
          Row { anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 7
            Rectangle { width: root.agentCluster.attentionCount > 0 ? 16 : 8; height: root.agentCluster.attentionCount > 0 ? 16 : 8; radius: height / 2; anchors.verticalCenter: parent.verticalCenter; color: parent.parent.accentColor
              Label { anchors.centerIn: parent; visible: root.agentCluster.attentionCount > 0; text: root.agentCluster.attentionCount; font.pixelSize: 8; font.bold: true; color: "#20180a" }
            }
            Column { anchors.verticalCenter: parent.verticalCenter; width: parent.width - 36
              Label { id: agentLabel; width: parent.width; text: root.compactSessionLabel; font.pixelSize: 10; elide: Text.ElideRight }
              Label { width: parent.width; font.pixelSize: 8; color: root.quietInk; elide: Text.ElideRight
                text: root.primaryAgent && root.primaryAgent.quota && root.primaryAgent.quota.status === "available" && root.primaryAgent.quota.usedPercent !== null
                      ? strings.t("quotaUsed").arg(root.primaryAgent.quota.usedPercent)
                      : (root.primaryAgent && root.primaryAgent.quota ? strings.t("quotaWindow5h") + ": " + strings.t("quotaUnavailable") : "") }
            }
          }
        }

        CompactPill {
          id: overflowPill
          participating: root.clusterModel.overflow.length > 0
          kind: "overflow"; accessibleName: strings.t("moreActivities").arg(root.clusterModel.overflow.length); accentColor: root.mutedInk
          onClicked: root.openOverflow()
          Label { anchors.centerIn: parent; text: strings.t("moreActivities").arg(root.clusterModel.overflow.length); font.pixelSize: 10; color: root.mutedInk }
        }

        CompactPill {
          id: bellPill
          visible: true
          kind: "bell"; accessibleName: strings.t("notificationsBell") + ": " + root.unreadCount
          accentColor: root.unreadCount > 0 ? root.accent : root.mutedInk
          onClicked: root.bell()
          Row { anchors.centerIn: parent; spacing: 4
            Label { text: "󰂚"; font.pixelSize: 12; color: bellPill.accentColor; anchors.verticalCenter: parent.verticalCenter }
            Label { visible: root.unreadCount > 0; text: root.unreadCount > 9 ? "9+" : root.unreadCount; font.pixelSize: 9; font.bold: true; color: bellPill.accentColor; anchors.verticalCenter: parent.verticalCenter }
          }
        }
        CompactPill {
          id: configPill
          kind: "configuration"; accessibleName: strings.t("configuration")
          onClicked: root.selectTab("configuration")
          Label { anchors.centerIn: parent; text: "󰒓"; color: root.mutedInk; font.pixelSize: 16 }
        }
      }
    }

    // ---- One interruptible surface, shared by categories and utilities ----
    HubSurface {
      id: panel
      expanded: root.expandedAny
      motion: root.motionEnabled
      attached: root.notch
      y: cluster.y
      compactX: root.expandedAny ? root.openingX : cluster.x + (root.clusterModel.positions[root.surfaceOrigin] || 0)
      compactWidth: root.expandedAny ? root.openingWidth : root.clusterModel.widths[root.surfaceOrigin] || 280
      expandedX: Island.placedX(root.placement, window.width, expandedWidth)
      expandedWidth: Math.min(window.width - 16, root.requestedView === "music" ? 450 : root.requestedView === "agents" ? 500 : 420)
      expandedHeight: Math.min(window.height - y - 8,
        root.requestedView === "music" ? Math.max(380, Math.min(460, panelContent.implicitHeight + 20)) :
        root.requestedView === "agents" ? Math.max(380, Math.min(500, panelContent.implicitHeight + 20)) : Math.max(160, Math.min(550, panelContent.implicitHeight + 20)))
      gradient: Gradient { GradientStop { position: 0; color: root.requestedView === "music" ? "#f508090b" : root.surfaceTop } GradientStop { position: 1; color: root.requestedView === "music" ? "#f5101114" : root.surfaceBottom } }
      border.width: 1; border.color: "#42dbe3f3"; clip: true
      focus: root.keyboardMode
      Keys.onEscapePressed: function(event) { root.keyboardInstant = true; root.close(); event.accepted = true }
      HoverHandler { onHoveredChanged: { if (hovered) { hoverExit.stop(); root.clusterHovered = true; root.hovered = true } else hoverExit.restart() } }
      Rectangle { anchors.fill: parent; anchors.margins: 1; radius: Math.max(0, parent.radius - 1); topLeftRadius: root.notch ? 0 : radius; topRightRadius: topLeftRadius; color: "transparent"; border.width: 1; border.color: "#12ffffff" }

      Item {
        visible: root.surfaceOrigin === "music" && root.requestedView === "music" && panel.amount < 0.999
        opacity: 1 - panelScroll.opacity
        x: 8 + 8 * panel.amount
        y: 8 + 76 * panel.amount
        width: panel.width - x * 2; height: 42 + 78 * panel.amount
        Rectangle {
          width: 42 + 78 * panel.amount; height: width; radius: 9 + 7 * panel.amount
          color: "#1B1C23"; clip: true
          Image { id: continuityArt; anchors.fill: parent; source: root.player && /^file:/.test(root.player.trackArtUrl) ? root.player.trackArtUrl : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true }
          Label { anchors.centerIn: parent; visible: continuityArt.status !== Image.Ready; text: "󰝚"; color: "#FB7185" }
        }
        Label { x: 48 + 90 * panel.amount; width: Math.max(0, parent.width - x); anchors.verticalCenter: parent.verticalCenter
          text: root.player ? root.player.trackTitle : ""; font.pixelSize: 12 + 7 * panel.amount; elide: Text.ElideRight }
      }

      Flickable {
        id: panelScroll
        anchors.fill: parent; anchors.margins: 10
        contentWidth: width; contentHeight: panelContent.implicitHeight
        opacity: root.contentReady && root.expandedAny ? 1 : 0
        scale: root.motionEnabled ? 0.98 + 0.02 * opacity : 1
        transformOrigin: Item.Top
        Behavior on opacity { NumberAnimation { duration: root.motionEnabled ? Style.duration(root.contentReady ? 160 : 80) : 0; easing.type: Easing.OutCubic } }
        clip: true; boundsBehavior: Flickable.StopAtBounds
        Column {
        id: panelContent
        x: root.inset - 10; width: panel.expandedWidth - root.inset * 2; spacing: root.expandedCategory === "music" ? 8 : 12

        Row { width: parent.width; spacing: 8
          Label { id: panelClock; width: Math.max(30, parent.width - 144); elide: Text.ElideRight; text: root.clockText; font.pixelSize: 11; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
          Action { width: 64; height: 26; text: strings.t(root.pinned ? "unpin" : "pin"); selected: root.pinned; onClicked: root.pinned = !root.pinned }
          Action { width: 64; height: 26; text: strings.t("dismiss"); onClicked: root.close() }
        }

        // Activities are tabs. History, settings and overflow are separate utilities.
        Row { width: parent.width; spacing: 6
          Repeater {
            id: categoryTabs
            model: {
              var tabs = []
              if (root.hasMedia || root.expandedCategory === "music") tabs.push("music")
              if (root.hasAgents || root.expandedCategory === "agents") tabs.push("agents")
              return tabs
            }
            delegate: Action {
              required property string modelData
              width: Math.max(56, (panelContent.width - 84 - 6 * categoryTabs.count) / Math.max(1, categoryTabs.count)); height: 32
              text: strings.t(modelData) + (modelData === "agents" && root.agentCluster.attentionCount > 0 ? " •" : "")
              selected: root.expandedCategory === modelData && !root.displayChooserOpen && !root.notificationCenterOpen && !root.overflowOpen
              Accessible.role: Accessible.PageTab
              Accessible.selected: selected
              onClicked: root.openCategory(modelData)
              Keys.onLeftPressed: root.moveCategoryTab(modelData, -1)
              Keys.onRightPressed: root.moveCategoryTab(modelData, 1)
            }
          }
          Action { width: 36; text: "󰂚"; Accessible.name: strings.t("notificationsBell"); selected: root.notificationCenterOpen; onClicked: root.bell() }
          Action { width: 36; text: "󰒓"; Accessible.name: strings.t("configuration"); selected: root.displayChooserOpen; onClicked: root.selectTab(root.displayChooserOpen ? "activity" : "configuration") }
        }
        Column {
          width: parent.width; spacing: 8; visible: root.contentView === "overflow"
          Label { text: strings.t("activities"); font.pixelSize: 16; font.bold: true }
          Repeater { model: root.clusterModel.overflow
            delegate: Action { required property string modelData; width: panelContent.width; height: 42
              text: strings.t(modelData === "notification" ? "notificationHistory" : modelData)
              onClicked: root.openCategory(modelData === "notification" ? "notifications" : modelData)
            }
          }
          Label { visible: root.clusterModel.overflow.length === 0; text: strings.t("allActivitiesVisible"); color: root.mutedInk }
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
          width: parent.width
        }

        // Agents panel (list + detail)
        Column {
          visible: root.contentView === "agents"
          width: parent.width; spacing: 8
          Row { width: parent.width; spacing: 8
            Label { text: root.agentsView === "detail" ? strings.t("agentDetail") : strings.t("agentList"); font.pixelSize: 14; font.bold: true }
            Item { width: Math.max(0, parent.width - 210); height: 1 }
            Action { visible: root.agentsView === "detail"; width: 68; height: 24; text: strings.t("back"); onClicked: { root.agentsView = "list"; root.selectedAgentKey = "" } }
          }
          Column { visible: root.agentsView !== "detail"; width: parent.width; spacing: 5
            Label { visible: !root.hasAgents; text: strings.t("agent.offline"); color: root.mutedInk; font.pixelSize: 11 }
            Repeater { model: root.agentCluster.agents
              delegate: Rectangle {
                required property var modelData
                width: panelContent.width; height: 40; radius: 10
                color: modelData.attention ? "#14fbbf24" : "#0cffffff"; border.width: 1; border.color: modelData.attention ? "#38fbbf24" : "#10ffffff"
                Row { anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                  Rectangle { width: 8; height: 8; radius: 4; anchors.verticalCenter: parent.verticalCenter
                    color: modelData.phase === "working" ? root.accent : modelData.phase === "waiting" ? root.warning : modelData.phase === "ready" ? root.success : modelData.phase === "error" || modelData.phase === "interrupted" ? root.danger : root.mutedInk }
                  Column { width: parent.width - 108; anchors.verticalCenter: parent.verticalCenter
                    Label { width: parent.width; text: modelData.providerLabel + (modelData.title ? " · " + modelData.title : ""); font.pixelSize: 11; elide: Text.ElideRight }
                    Label { width: parent.width; text: strings.t("agent." + modelData.phase); font.pixelSize: 9; color: root.mutedInk }
                  }
                  Label { width: 78; anchors.verticalCenter: parent.verticalCenter; horizontalAlignment: Text.AlignRight; font.pixelSize: 9; color: root.quietInk; elide: Text.ElideRight
                    text: modelData.quota && modelData.quota.status === "available" && modelData.quota.usedPercent !== null ? strings.t("quotaUsed").arg(modelData.quota.usedPercent) : strings.t("quotaUnavailable") }
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.selectedAgentKey = modelData.provider + "\0" + modelData.sessionId; root.agentsView = "detail" } }
              }
            }
          }
          Column { visible: root.agentsView === "detail"; width: parent.width; spacing: 6
            property var detailAgent: Island.agentDetail(root.agentCluster, root.selectedAgentKey.split("\0")[0] || "", root.selectedAgentKey.split("\0")[1] || "")
            Rectangle { width: parent.width; radius: 12; color: "#10ffffff"; border.width: 1; border.color: "#12ffffff"; height: dcol.implicitHeight + 18
              Column { id: dcol; x: 10; y: 9; width: parent.width - 20; spacing: 5
                Label { width: parent.width; text: (parent.parent.parent.detailAgent ? parent.parent.parent.detailAgent.providerLabel : "") + " · " + strings.t("agent." + ((parent.parent.parent.detailAgent ? parent.parent.parent.detailAgent.phase : "offline") || "offline")); font.pixelSize: 12; font.bold: true; wrapMode: Text.Wrap }
                Label { width: parent.width; text: strings.t("currentStep") + ": " + ((parent.parent.parent.detailAgent && parent.parent.parent.detailAgent.title) ? parent.parent.parent.detailAgent.title : strings.t("agentSession")); font.pixelSize: 10; color: root.mutedInk; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight }
                Label { width: parent.width; font.pixelSize: 10; color: root.quietInk; wrapMode: Text.Wrap
                  text: {
                    var q = parent.parent.parent.detailAgent ? parent.parent.parent.detailAgent.quota : null
                    if (!q || q.status !== "available") return strings.t("quotaWindow5h") + ": " + strings.t("quotaUnavailable")
                    var parts = [strings.t("quotaWindow5h")]
                    if (q.usedPercent !== null) parts.push(strings.t("quotaUsed").arg(q.usedPercent))
                    if (q.remainingPercent !== null) parts.push(strings.t("quotaRemaining").arg(q.remainingPercent))
                    if (q.resetAt) parts.push(strings.t("quotaReset").arg(q.resetAt))
                    if (q.source) parts.push(strings.t("quotaSource").arg(q.source))
                    return parts.join(" · ")
                  }
                }
              }
            }
          }
        }

        // Notification history (bell-driven, not a tab)
        Column {
          visible: root.contentView === "notifications"
          width: parent.width; spacing: 6
          Row { width: parent.width
            Label { text: strings.t("notificationHistory"); font.pixelSize: 14; font.bold: true; width: parent.width - 86 }
            Action { width: 82; height: 24; text: strings.t("markAllRead"); enabled: root.unreadCount > 0; onClicked: root.markAllNotificationsRead() }
          }
          Label { visible: root.notificationQueue.length === 0; text: strings.t("noNotifications"); color: root.mutedInk; font.pixelSize: 11 }
          Repeater { model: root.notificationQueue.slice(0, 12)
            delegate: Rectangle {
              required property var modelData
              width: panelContent.width; radius: 10; height: hcol.implicitHeight + 14
              color: modelData.read ? "#08ffffff" : "#14ffffff"; border.width: 1; border.color: modelData.read ? "#0cffffff" : "#22ffffff"
              Column { id: hcol; x: 10; y: 7; width: parent.width - 20; spacing: 2
                Row { width: parent.width; spacing: 5
                  Rectangle { width: 6; height: 6; radius: 3; anchors.verticalCenter: parent.verticalCenter; visible: !modelData.read
                    color: modelData.priority === "critical" || modelData.priority === "action" ? root.danger : modelData.priority === "important" ? root.warning : root.mutedInk }
                  Label { width: parent.width - 14; text: (modelData.app || strings.t("notification")) + " · " + (modelData.priority || ""); font.pixelSize: 9; color: root.quietInk; elide: Text.ElideRight }
                }
                Label { width: parent.width; text: modelData.summary || ""; font.pixelSize: 11; font.bold: !modelData.read; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight }
              }
              MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { if (modelData.key) root.openNotificationFromHistory(modelData.key) } }
            }
          }
        }

        // Configuration
        Column {
          visible: root.contentView === "configuration"
          width: parent.width; spacing: 10
          Label { text: strings.t("layout"); font.pixelSize: 16; font.bold: true }
          Label { text: strings.t("placement"); color: root.mutedInk }
          Row { width: parent.width; spacing: 6
            Repeater { model: ["left", "center", "right"]
              delegate: Action { required property string modelData; width: (panelContent.width - 12) / 3
                text: strings.t(modelData); selected: root.placement === modelData; onClicked: root.setLayout({placement: modelData}) }
            }
          }
          Label { text: strings.t("compactWidth"); color: root.mutedInk }
          Row { width: parent.width; spacing: 6
            Repeater { model: [360, 500, 700]
              delegate: Action { required property int modelData; width: (panelContent.width - 12) / 3
                text: modelData + " px"; selected: root.compactWidthLimit === modelData; onClicked: root.setLayout({compactWidth: modelData}) }
            }
          }
          Label { text: strings.t("preferredCategory"); color: root.mutedInk }
          Row { width: parent.width; spacing: 6
            Repeater { model: ["auto", "music", "agents"]
              delegate: Action { required property string modelData; width: (panelContent.width - 12) / 3
                text: strings.t(modelData); selected: root.preferredCategory === modelData; onClicked: root.setLayout({preferredCategory: modelData}) }
            }
          }
          Label { width: parent.width; wrapMode: Text.Wrap; text: strings.t("reorderHelp"); color: root.mutedInk; font.pixelSize: 11 }
          Row { spacing: 6; width: parent.width
            Repeater { model: root.categoryOrder.filter(function(k) { return k !== "timer" })
              delegate: Action { required property string modelData; width: (panelContent.width - 6) / 2
                text: "↔ " + strings.t(modelData); onClicked: root.moveCategory(modelData, root.categoryOrder.indexOf(modelData) === 0 ? 1 : -1) }
            }
          }
          Action { width: parent.width; text: strings.t("automaticOrder"); selected: !root.userOrdered; onClicked: root.setLayout({userOrdered: false}) }
          Action { width: parent.width; text: strings.t("reducedMotion"); selected: root.reduceMotion; onClicked: root.setLayout({reduceMotion: !root.reduceMotion}) }
          Label { text: strings.t("keyboardShortcut"); color: root.mutedInk }
          Row { width: parent.width; spacing: 6
            Repeater { model: ["SUPER + ALT + I", "SUPER + CTRL + I", "off"]
              delegate: Action { required property string modelData; width: (panelContent.width - 12) / 3
                text: modelData === "off" ? strings.t("off") : modelData.replace("SUPER", "Super").replace("ALT", "Alt").replace("CTRL", "Ctrl")
                selected: root.shortcut === modelData; enabled: !shortcutProcess.running; onClicked: root.setShortcut(modelData) }
            }
          }
          Label { width: parent.width; visible: !!root.shortcutResult; text: root.shortcutResult; wrapMode: Text.Wrap; font.pixelSize: 11; color: root.mutedInk }
          Rectangle { width: parent.width; height: 1; color: root.hairline }
          Label { text: strings.t("appearance"); font.pixelSize: 14; font.bold: true }
          Row { width: parent.width; spacing: 8
            Repeater { model: ["island", "notch"]
              delegate: Action {
                required property string modelData
                width: (panelContent.width - 8) / 2; height: 34
                text: strings.t(modelData); selected: root.appearance === modelData
                enabled: root.preferencesReady
                onClicked: root.setStyle(modelData)
              }
            }
          }
          Rectangle { width: parent.width; height: 1; color: root.hairline }
          Label { text: strings.t("display"); font.pixelSize: 14; font.bold: true }
          Label { width: parent.width; text: root.displayLabel; color: root.mutedInk; wrapMode: Text.WrapAnywhere; font.pixelSize: 11 }
          Flickable {
            width: parent.width; height: Math.min(150, displayRows.implicitHeight)
            contentHeight: displayRows.implicitHeight; clip: true; boundsBehavior: Flickable.StopAtBounds
            Column { id: displayRows; width: parent.width; spacing: 6
              Repeater { model: root.displayOptions
                delegate: Action {
                  required property var modelData
                  width: displayRows.width; height: 32; text: modelData.label
                  selected: root.displayChoice === modelData.name
                  enabled: root.preferencesReady
                  onClicked: root.setDisplay(modelData.name)
                }
              }
            }
          }
        }
        }
      }
    }
  }

  component CompactPill: Rectangle {
    id: pill
    property string kind: ""
    property string accessibleName: kind
    property color accentColor: root.accent
    property real dragOffset: 0
    property bool participating: true
    visible: participating || opacity > 0.001
    enabled: participating
    opacity: participating ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: root.motionEnabled ? Style.duration(160) : 0; easing.type: Easing.OutCubic } }
    signal clicked()
    x: root.clusterModel.positions[kind] || 0
    width: root.clusterModel.widths[kind] || 36
    height: root.compactPillHeight; radius: height / 2
    topLeftRadius: root.notch ? 0 : radius; topRightRadius: topLeftRadius
    gradient: Gradient { GradientStop { position: 0; color: root.surfaceTop } GradientStop { position: 1; color: root.surfaceBottom } }
    border.width: activeFocus ? 2 : 1
    border.color: activeFocus ? root.ink : pillMouse.containsMouse ? accentColor : "#28d8dfef"
    activeFocusOnTab: true
    Accessible.role: Accessible.Button; Accessible.name: accessibleName
    Accessible.description: strings.t("reorderHelp")
    Accessible.onPressAction: clicked()
    Keys.onReturnPressed: clicked()
    Keys.onSpacePressed: clicked()
    Keys.onLeftPressed: function(event) { if (event.modifiers & Qt.AltModifier) root.moveCategory(kind, -1); else event.accepted = false }
    Keys.onRightPressed: function(event) { if (event.modifiers & Qt.AltModifier) root.moveCategory(kind, 1); else event.accepted = false }
    transform: Translate { x: pill.dragOffset }
    Behavior on x { enabled: root.motionEnabled; SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.25 } }
    Behavior on width { enabled: root.motionEnabled; SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.25 } }
    MouseArea {
      id: pillMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
      property real pressX: 0
      property real distance: 0
      onPressed: function(mouse) { root.keyboardInstant = false; pressX = mapToItem(cluster, mouse.x, mouse.y).x; distance = 0 }
      onPositionChanged: function(mouse) {
        if (pressed && (pill.kind === "music" || pill.kind === "agents")) {
          distance = mapToItem(cluster, mouse.x, mouse.y).x - pressX
          pill.dragOffset = Math.max(-100, Math.min(100, distance))
        }
      }
      onReleased: { if (Math.abs(distance) > 40) root.moveCategory(pill.kind, distance > 0 ? 1 : -1); pill.dragOffset = 0 }
      onCanceled: pill.dragOffset = 0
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
    property real value: 0
    property color accentColor: root.accent
    width: parent ? parent.width : 100
    height: 4; radius: height / 2; color: "#2acbd5e8"
    Rectangle { width: parent.width * Math.max(0, Math.min(1, parent.value)); height: parent.height; radius: parent.radius; color: parent.accentColor
      Behavior on width { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } } }
  }

  component Action: Rectangle {
    property string text: ""
    property bool selected: false
    property bool primary: false
    signal clicked()
    width: 120; height: 32; radius: 9
    color: !enabled ? "#10ffffff" : actionPointer.containsMouse ? (primary ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.28) : "#34ffffff") : primary ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.18) : selected ? "#24ffffff" : "#12ffffff"
    opacity: enabled ? 1 : 0.45
    border.width: activeFocus || selected || primary ? 1 : 0
    border.color: activeFocus ? root.ink : primary ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.32) : "#5ccbd5e8"
    activeFocusOnTab: true
    onActiveFocusChanged: if (activeFocus) root.revealFocus(this)
    Accessible.role: Accessible.Button; Accessible.name: text; Accessible.onPressAction: if (enabled) clicked()
    Keys.onReturnPressed: if (enabled) { root.keyboardInstant = true; clicked() }
    Keys.onSpacePressed: if (enabled) { root.keyboardInstant = true; clicked() }
    Label { anchors.centerIn: parent; width: parent.width - 12; horizontalAlignment: Text.AlignHCenter; text: parent.text; elide: Text.ElideRight; font.pixelSize: 10; font.bold: primary || selected }
    MouseArea { id: actionPointer; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (parent.enabled) { root.keyboardInstant = false; parent.clicked() } }
  }

  component Control: Rectangle {
    property string text: ""
    property string accessibleName: ""
    property bool primary: false
    signal clicked()
    width: 40; height: 32; radius: 11
    color: !enabled ? "#10ffffff" : pointer.containsMouse ? (primary ? "#f0f3f8" : "#34ffffff") : primary ? "#e3e8f0" : "#13ffffff"
    opacity: enabled ? 1 : 0.35
    activeFocusOnTab: true
    onActiveFocusChanged: if (activeFocus) root.revealFocus(this)
    Accessible.role: Accessible.Button; Accessible.name: accessibleName; Accessible.onPressAction: if (enabled) clicked()
    Keys.onReturnPressed: if (enabled) { root.keyboardInstant = true; clicked() }
    Keys.onSpacePressed: if (enabled) { root.keyboardInstant = true; clicked() }
    border.width: activeFocus ? 2 : 0; border.color: root.accent
    Label { anchors.centerIn: parent; text: parent.text; color: parent.primary ? "#151820" : root.ink; font.pixelSize: 18 }
    MouseArea { id: pointer; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (parent.enabled) { root.keyboardInstant = false; parent.clicked() } }
  }
}
