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
  readonly property color accent: Commons.Color.accent
  readonly property color success: "#7ee787"
  readonly property color warning: "#f2cc60"
  readonly property color danger: "#ff7b72"
  readonly property color ink: "#f3f6fb"
  readonly property color mutedInk: "#bcc4d6"
  readonly property color quietInk: "#9099ad"
  readonly property color hairline: "#22d8dfef"
  readonly property color surfaceTop: "#d8242933"
  readonly property color surfaceBottom: "#bb0f121a"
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
  readonly property string lyricKey: hasMedia ? JSON.stringify({title: player.trackTitle, artist: player.trackArtist, duration: player.lengthSupported ? Math.round(player.length) : 0}) : ""
  onLyricKeyChanged: {
    lyricLines = []; lyricLine = ""; lyricStatus = hasMedia ? "loading" : "unavailable"
    lyricLookup.running = false
    lyricDebounce.restart()
  }
  function updateLyric() {
    if (!player || !player.positionSupported || !lyricLines.length) { lyricLine = ""; return }
    var position = player.position
    var current = ""
    for (var i = 0; i < lyricLines.length; i++) {
      if (lyricLines[i][0] > position) break
      current = lyricLines[i][1]
    }
    lyricLine = current
  }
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
      root.mediaPosition = root.player && root.player.positionSupported ? Math.max(0, root.player.position) : -1
      root.mediaLength = root.player && root.player.lengthSupported ? Math.max(0, root.player.length) : -1
      root.updateLyric()
    }
  }
  Connections {
    target: root.player
    function onPositionChanged() {
      root.mediaPosition = root.player && root.player.positionSupported ? Math.max(0, root.player.position) : -1
      root.updateLyric()
    }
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
    if (transientNotificationActive && !expandedAny && !notificationCenterOpen && !clusterHovered && !pinned && transientRemaining > 0) {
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
  readonly property int compactPillHeight: 36
  readonly property int inset: 16

  readonly property bool showTransientPill: transientNotificationActive && !expandedAny && !opened
  readonly property bool showMusicPill: hasMedia && !expandedAny && !opened
  readonly property bool showAgentPill: hasAgents && !expandedAny && !opened
  readonly property var clusterModel: Island.clusterActivities({
    notification: { active: showTransientPill },
    music: { active: showMusicPill },
    agents: { active: showAgentPill, total: agentCluster.total, attentionCount: agentCluster.attentionCount },
    timer: { active: false },
    maxVisible: showTransientPill ? 3 : 2
  })
  readonly property var clusterKinds: clusterModel.visible
  readonly property bool showBell: unreadCount > 0 || notificationCenterOpen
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
    saved.style = appearance; saved.display = displayChoice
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
      hideTimer.stop(); eventRemaining = duration; opened = true
      if (notification) ingestNotification({ key: notificationKey, app: appName, summary: message, detail: detail, urgency: 1, ts: Date.now() / 1000 })
      else panelOpen = true
      resumeEvent()
    } catch (e) { console.warn("Dynamic Island: invalid payload") }
  }
  function close() {
    keyboardMode = false; opened = false; pinned = false; hovered = false; panelOpen = false
    displayChooserOpen = false; notificationCenterOpen = false; activeTab = "activity"; agentsView = "list"
    hoverExit.stop(); hideTimer.stop(); transientTimer.stop()
  }
  function openCategory(name) {
    if (name === "notifications") { notificationCenterOpen = true; panelOpen = true; displayChooserOpen = false; expandedCategory = "notifications"; return true }
    if (name !== "music" && name !== "agents" && name !== "timer") return false
    expandedCategory = name; notificationCenterOpen = false; displayChooserOpen = false; panelOpen = true; return true
  }
  function selectTab(name) {
    if (name !== "activity" && name !== "configuration") return false
    activeTab = name; displayChooserOpen = name === "configuration"; panelOpen = panelOpen || displayChooserOpen; return true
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
  onPinnedChanged: { if (pinned) pauseEvent(); else { if (keyboardMode) keyboardMode = false; resumeEvent() } }
  onClusterHoveredChanged: { if (clusterHovered) pauseTransient(); else resumeTransient() }
  onNotificationCenterOpenChanged: { if (notificationCenterOpen) pauseEvent(); else resumeEvent() }
  Timer { id: hideTimer; onTriggered: { root.opened = false } }
  Timer { interval: 1000; running: true; repeat: true; onTriggered: root.now = new Date() }
  Timer { id: hoverExit; interval: 120; onTriggered: { root.hovered = false; root.clusterHovered = false; if (!root.pinned && !root.keyboardMode && !root.displayChooserOpen && !root.notificationCenterOpen && !root.opened) root.panelOpen = false } }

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
    function expand(): string { root.panelOpen = true; root.pinned = true; return "ok" }
    function keyboard(): string {
      if (root.keyboardMode) root.close()
      else { root.panelOpen = true; root.pinned = true; root.keyboardMode = true; Qt.callLater(function() { panel.forceActiveFocus() }) }
      return "ok"
    }
    function collapse(): string { root.close(); return "ok" }
    function setStyle(name: string): string { return root.setStyle(name) ? "ok" : "invalid style or preferences not ready" }
    function toggleStyle(): string { return root.setStyle(root.notch ? "island" : "notch") ? root.appearance : "preferences not ready" }
    function setDisplay(name: string): string { return root.setDisplay(name) ? "ok" : "display unavailable or preferences not ready" }
    function toggleDisplays(): string { root.toggleDisplays(); return "ok" }
    function selectTab(name: string): string { return root.selectTab(name) ? "ok" : "invalid tab" }
    function openCategory(name: string): string { return root.openCategory(name) ? "ok" : "invalid category" }
    function selectAgent(provider: string, session: string): string { root.selectedAgentKey = provider + "\0" + session; root.agentsView = "detail"; return "ok" }
    function ingestNotification(payloadJson: string): string { root.ingestNotification(payloadJson); return "ok" }
    function bell(): string { root.notificationCenterOpen = !root.notificationCenterOpen; root.panelOpen = root.notificationCenterOpen; root.displayChooserOpen = false; if (root.notificationCenterOpen) root.expandedCategory = "notifications"; return "ok" }
    function markNotificationsRead(): string { root.markAllNotificationsRead(); return "ok" }
    function state(): string {
      return JSON.stringify({expanded: root.expandedAny, event: root.opened, media: root.hasMedia,
        playing: root.playing, title: root.player ? root.player.trackTitle : "",
        message: root.message, width: cluster.visible ? cluster.width : panel.width, height: cluster.visible ? cluster.height : panel.height, targetHeight: cluster.visible ? cluster.height : panel.height,
        compactHeight: Style.bar.sizeHorizontal, surfaceWidth: window.width, surfaceHeight: window.height, style: root.appearance,
        cardY: 0, topRadius: root.notch ? 0 : 18, codex: root.codex, session: root.codex, agents: root.agentCluster,
        screenName: window.screen ? window.screen.name : "",
        display: root.displayChoice, displayMissing: root.displayMissing,
        displays: root.connectedScreens.map(function(screen) { return screen.name }),
        displayChooserOpen: root.displayChooserOpen, activeTab: root.activeTab,
        lyricsStatus: root.lyricStatus, lyricCount: root.lyricLines.length, lyricActive: !!root.lyricLine,
        position: root.player && root.player.positionSupported ? root.player.position : -1,
        uiRevision: 14, clock: root.clockText, pinned: root.pinned, hovered: root.hovered || root.clusterHovered, keyboardMode: root.keyboardMode,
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
    implicitWidth: Math.min(1120, screen ? screen.width - 8 : 1120)
    implicitHeight: Math.min(620, screen ? screen.height : 620)
    margins.top: 0
    color: "transparent"
    surfaceFormat.opaque: false
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "dynamic-island"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.keyboardMode ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    mask: Region { item: root.expandedAny ? panel : cluster }

    // ---- Compact cluster (independent pills) ----
    Item {
      id: cluster
      anchors.horizontalCenter: parent.horizontalCenter
      y: 0
      visible: !root.expandedAny
      implicitWidth: clusterRow.implicitWidth
      implicitHeight: root.compactPillHeight + 2
      width: implicitWidth; height: implicitHeight
      HoverHandler {
        onHoveredChanged: {
          if (hovered) { hoverExit.stop(); root.clusterHovered = true }
          else hoverExit.restart()
        }
      }
      Row {
        id: clusterRow
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 6

        CompactPill {
          id: clockPill
          pillWidth: Math.max(72, clockCompactText.implicitWidth + 24)
          accentColor: root.mutedInk
          onClicked: { root.panelOpen = !root.panelOpen; if (root.panelOpen && !root.expandedCategory) root.expandedCategory = root.hasAgents ? "agents" : "music" }
          Label { id: clockCompactText; anchors.centerIn: parent; text: root.clockText; font.pixelSize: 11; font.bold: true }
          MouseArea { anchors.fill: parent; acceptedButtons: Qt.RightButton | Qt.MiddleButton; cursorShape: Qt.PointingHandCursor; z: 1
            onClicked: function(mouse) { if (mouse.button === Qt.MiddleButton) timezonePicker.running = true; else IpcRegistry.call("omarchy.clock", "cycleFormat", []) } }
        }

        CompactPill {
          visible: root.clusterKinds.indexOf("notification") >= 0
          pillWidth: Math.min(320, 150 + Math.min(150, notifText.implicitWidth))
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
          visible: root.clusterKinds.indexOf("music") >= 0
          pillWidth: Math.min(290, 110 + Math.min(140, musicTitle.implicitWidth))
          accentColor: root.playing ? root.accent : root.mutedInk
          onClicked: root.openCategory("music")
          Row { anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 6
            Rectangle { width: 22; height: 22; radius: 6; anchors.verticalCenter: parent.verticalCenter; color: "#28303d"; clip: true
              Image { anchors.fill: parent; source: root.player && /^file:/.test(root.player.trackArtUrl) ? root.player.trackArtUrl : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true }
              Label { anchors.centerIn: parent; text: "󰝚"; visible: !parent.children[0] || parent.children[0].status !== Image.Ready; font.pixelSize: 11; color: root.mutedInk }
            }
            Column { anchors.verticalCenter: parent.verticalCenter; width: parent.width - 62
              Label { id: musicTitle; width: parent.width; text: root.hasMedia ? root.player.trackTitle : ""; font.pixelSize: 10; elide: Text.ElideRight }
              Label { width: parent.width; text: root.hasMedia ? (root.player.trackArtist || "") : ""; font.pixelSize: 8; color: root.quietInk; elide: Text.ElideRight }
            }
            Control { width: 26; height: 24; radius: 8; anchors.verticalCenter: parent.verticalCenter; text: root.playing ? "󰏤" : "󰐊"; accessibleName: strings.t(root.playing ? "pause" : "play"); enabled: !!root.player && root.player.canTogglePlaying; onClicked: root.player.togglePlaying() }
          }
        }

        CompactPill {
          id: agentPill
          visible: root.clusterKinds.indexOf("agents") >= 0
          pillWidth: Math.min(340, 130 + Math.min(170, agentLabel.implicitWidth))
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
          visible: root.clusterModel.overflow.length > 0
          pillWidth: 40; accentColor: root.mutedInk
          onClicked: root.openCategory("agents")
          Label { anchors.centerIn: parent; text: strings.t("moreActivities").arg(root.clusterModel.overflow.length); font.pixelSize: 10; color: root.mutedInk }
        }

        CompactPill {
          id: bellPill
          visible: root.showBell || root.unreadCount > 0
          pillWidth: root.unreadCount > 0 ? 44 : 34
          accentColor: root.unreadCount > 0 ? root.accent : root.mutedInk
          onClicked: root.bell()
          Row { anchors.centerIn: parent; spacing: 4
            Label { text: "󰂚"; font.pixelSize: 12; color: bellPill.accentColor; anchors.verticalCenter: parent.verticalCenter }
            Label { visible: root.unreadCount > 0; text: root.unreadCount; font.pixelSize: 9; font.bold: true; color: bellPill.accentColor; anchors.verticalCenter: parent.verticalCenter }
          }
        }
      }
    }

    // ---- Expanded panel ----
    Rectangle {
      id: panel
      anchors.horizontalCenter: parent.horizontalCenter
      y: 0
      visible: root.expandedAny
      width: Math.min(540, window.width - 28)
      height: Math.min(window.height - 8, panelContent.implicitHeight + 20)
      radius: 22
      topLeftRadius: root.notch ? 0 : radius
      topRightRadius: topLeftRadius
      gradient: Gradient { GradientStop { position: 0; color: root.surfaceTop } GradientStop { position: 1; color: root.surfaceBottom } }
      border.width: 1; border.color: "#42dbe3f3"; clip: true
      focus: root.keyboardMode
      Keys.onEscapePressed: function(event) { root.close(); event.accepted = true }
      HoverHandler { onHoveredChanged: { if (hovered) { hoverExit.stop(); root.clusterHovered = true; root.hovered = true } else hoverExit.restart() } }
      Rectangle { anchors.fill: parent; anchors.margins: 1; radius: Math.max(0, parent.radius - 1); topLeftRadius: root.notch ? 0 : radius; topRightRadius: topLeftRadius; color: "transparent"; border.width: 1; border.color: "#12ffffff" }

      Column {
        id: panelContent
        x: root.inset; y: 10; width: panel.width - root.inset * 2; spacing: 12

        Row { width: parent.width; spacing: 8
          Label { text: root.clockText; font.pixelSize: 11; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
          Item { width: Math.max(0, parent.width - 180); height: 1 }
          Action { width: 64; height: 26; text: strings.t(root.pinned ? "unpin" : "pin"); selected: root.pinned; onClicked: root.pinned = !root.pinned }
          Action { width: 64; height: 26; text: strings.t("dismiss"); onClicked: root.close() }
        }

        // Category tabs (music/agents; bell drives notifications; config separate) — no notification tab
        Row { width: parent.width; spacing: 6; visible: !root.displayChooserOpen
          Repeater {
            model: {
              var tabs = []
              if (root.hasMedia || root.expandedCategory === "music") tabs.push({ key: "music", label: strings.t("music") })
              if (root.hasAgents || root.expandedCategory === "agents") tabs.push({ key: "agents", label: strings.t("agents") + (root.agentCluster.attentionCount > 0 ? " •" : "") })
              if (root.notificationCenterOpen || root.expandedCategory === "notifications") tabs.push({ key: "notifications", label: strings.t("notificationsBell") + (root.unreadCount > 0 ? " (" + root.unreadCount + ")" : "") })
              tabs.push({ key: "configuration", label: strings.t("configuration") })
              return tabs
            }
            delegate: Action {
              required property var modelData
              width: Math.max(66, (panelContent.width - 18) / 4); height: 28
              text: modelData.label
              selected: modelData.key === "configuration" ? root.displayChooserOpen : (root.expandedCategory === modelData.key && !root.displayChooserOpen)
              onClicked: {
                if (modelData.key === "configuration") { root.displayChooserOpen = true; root.notificationCenterOpen = false }
                else { root.displayChooserOpen = false; root.notificationCenterOpen = (modelData.key === "notifications"); root.expandedCategory = modelData.key; root.panelOpen = true }
              }
            }
          }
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

        // Music panel
        Column {
          visible: root.expandedCategory === "music" && !root.displayChooserOpen && !root.notificationCenterOpen
          width: parent.width; spacing: 10
          Row { width: parent.width; spacing: 12
            Rectangle { width: 76; height: 76; radius: 12; color: "#28303d"; clip: true; border.width: 1; border.color: "#16ffffff"
              Image { id: pArt; anchors.fill: parent; source: root.player && /^file:/.test(root.player.trackArtUrl) ? root.player.trackArtUrl : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true }
              Rectangle { anchors.fill: parent; color: "#30000000"; visible: pArt.status === Image.Ready }
              Label { anchors.centerIn: parent; text: "󰝚"; color: root.mutedInk; visible: pArt.status !== Image.Ready; font.pixelSize: 24 }
            }
            Column { width: parent.width - 88; spacing: 3
              Label { width: parent.width; text: root.hasMedia ? root.player.trackTitle : strings.t("music"); font.pixelSize: 15; font.bold: true; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight }
              Label { width: parent.width; text: root.hasMedia ? (root.player.trackArtist || root.player.identity || "") : ""; color: root.mutedInk; font.pixelSize: 11; elide: Text.ElideRight }
              Label { text: root.hasMedia ? (root.playing ? strings.t("nowPlaying") : strings.t("paused")) : ""; color: root.playing ? root.accent : root.quietInk; font.pixelSize: 10 }
            }
          }
          Label { width: parent.width; font.pixelSize: 12; text: root.lyricLine || strings.t(root.lyricStatus === "loading" ? "lyricsLoading" : root.lyricStatus === "ready" ? "lyricsIntro" : "lyricsUnavailable"); maximumLineCount: 3; wrapMode: Text.Wrap; elide: Text.ElideRight; color: root.lyricLine ? root.ink : root.mutedInk }
          Column { visible: root.hasMediaProgress; width: parent.width; spacing: 3
            ProgressBar { width: parent.width; height: 4; value: Math.max(0, Math.min(1, root.mediaPosition / root.mediaLength)); accentColor: root.accent }
            Item { width: parent.width; height: 12
              Label { text: root.formatTime(root.mediaPosition); font.pixelSize: 9; color: root.quietInk }
              Label { anchors.right: parent.right; text: root.formatTime(root.mediaLength); font.pixelSize: 9; color: root.quietInk }
            }
          }
          Row { anchors.horizontalCenter: parent.horizontalCenter; spacing: 12
            Control { text: "󰒮"; accessibleName: strings.t("previous"); enabled: !!root.player && root.player.canGoPrevious; onClicked: root.player.previous() }
            Control { primary: true; text: root.playing ? "󰏤" : "󰐊"; accessibleName: strings.t(root.playing ? "pause" : "play"); enabled: !!root.player && root.player.canTogglePlaying; onClicked: root.player.togglePlaying() }
            Control { text: "󰒭"; accessibleName: strings.t("next"); enabled: !!root.player && root.player.canGoNext; onClicked: root.player.next() }
          }
        }

        // Agents panel (list + detail)
        Column {
          visible: root.expandedCategory === "agents" && !root.displayChooserOpen && !root.notificationCenterOpen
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
          visible: (root.expandedCategory === "notifications" || root.notificationCenterOpen) && !root.displayChooserOpen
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
          visible: root.displayChooserOpen
          width: parent.width; spacing: 10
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

  component CompactPill: Rectangle {
    id: pill
    property real pillWidth: 120
    property color accentColor: root.accent
    signal clicked()
    width: pillWidth; height: root.compactPillHeight; radius: root.notch ? 0 : height / 2
    bottomLeftRadius: radius; bottomRightRadius: radius
    topLeftRadius: root.notch ? 0 : radius; topRightRadius: topLeftRadius
    gradient: Gradient { GradientStop { position: 0; color: root.surfaceTop } GradientStop { position: 1; color: root.surfaceBottom } }
    border.width: 1; border.color: pillMouse.containsMouse ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.35) : "#28d8dfef"
    Behavior on width { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
    MouseArea { id: pillMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pill.clicked() }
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
    activeFocusOnTab: root.keyboardMode && enabled && visible
    Accessible.role: Accessible.Button; Accessible.name: text; Accessible.onPressAction: if (enabled) clicked()
    Keys.onReturnPressed: if (enabled) clicked()
    Keys.onSpacePressed: if (enabled) clicked()
    Label { anchors.centerIn: parent; width: parent.width - 12; horizontalAlignment: Text.AlignHCenter; text: parent.text; elide: Text.ElideRight; font.pixelSize: 10; font.bold: primary || selected }
    MouseArea { id: actionPointer; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (parent.enabled) parent.clicked() }
  }

  component Control: Rectangle {
    property string text: ""
    property string accessibleName: ""
    property bool primary: false
    signal clicked()
    width: 40; height: 32; radius: 11
    color: !enabled ? "#10ffffff" : pointer.containsMouse ? (primary ? "#f0f3f8" : "#34ffffff") : primary ? "#e3e8f0" : "#13ffffff"
    opacity: enabled ? 1 : 0.35
    activeFocusOnTab: root.keyboardMode && enabled && visible
    Accessible.role: Accessible.Button; Accessible.name: accessibleName; Accessible.onPressAction: if (enabled) clicked()
    Keys.onReturnPressed: if (enabled) clicked()
    Keys.onSpacePressed: if (enabled) clicked()
    border.width: activeFocus ? 2 : 0; border.color: root.accent
    Label { anchors.centerIn: parent; text: parent.text; color: parent.primary ? "#151820" : root.ink; font.pixelSize: 18 }
    MouseArea { id: pointer; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (parent.enabled) parent.clicked() }
  }
}
