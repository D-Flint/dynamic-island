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

Item {
  id: root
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
  readonly property bool mediaWithCodex: hasMedia && playing && followingCodex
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
  property date now: new Date()
  property bool hovered: false
  property bool keyboardMode: false
  readonly property bool expanded: opened || pinned || hovered || displayChooserOpen
  readonly property color accent: Commons.Color.accent
  readonly property color success: "#7ee787"
  readonly property color warning: "#f2cc60"
  readonly property color danger: "#ff7b72"
  readonly property color liveAccent: notification ? accent : (progress >= 0 ? accent : "#8cb4ff")
  readonly property color phaseAccent: {
    if (!followingCodex) return mutedInk
    if (codex.phase === "working") return accent
    if (codex.phase === "waiting") return warning
    if (codex.phase === "ready") return success
    if (codex.phase === "interrupted" || codex.phase === "error") return danger
    return mutedInk
  }
  readonly property var battery: UPower.displayDevice
  property string appearance: "island"
  readonly property bool notch: appearance === "notch"
  property bool preferencesReady: false
  property var savedPreferences: ({})
  property string displayChoice: "follow"
  property string activeTab: "activity"
  readonly property bool displayChooserOpen: activeTab === "configuration"
  onDisplayChooserOpenChanged: { if (displayChooserOpen) pauseEvent(); else resumeEvent() }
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
  // Keep the internal codex name and IPC field for existing desktop clients.
  // The shared follower now supplies the actual provider and session identity.
  property var codex: ({threadId: "", providerLabel: "Codex", phase: "offline", title: ""})
  readonly property bool followingCodex: !!codex.threadId
  readonly property string codexLabel: strings.t("agent." + (codex.phase || "offline"))
  readonly property string compactSessionLabel: strings.t("agentCompact").arg(codex.providerLabel || "Codex").arg(codexLabel)
  Process {
    id: codexStatus
    command: ["python3", "-u", decodeURIComponent(Qt.resolvedUrl("AgentStatus.py").toString().replace(/^file:\/\//, "")), "follow"]
    running: true
    stdout: SplitParser {
      onRead: function(line) {
        try {
          var status = JSON.parse(line)
          if (typeof status.threadId === "string" && typeof status.phase === "string") root.codex = status
        } catch (e) {}
      }
    }
    onExited: {
      root.codex = {threadId: root.codex.threadId, providerLabel: root.codex.providerLabel, phase: "offline", title: root.codex.title}
      codexRestart.restart()
    }
  }
  Process { id: timezonePicker; command: ["omarchy-menu-timezone"] }
  Timer { id: codexRestart; interval: 5000; onTriggered: codexStatus.running = true }

  function setStyle(name) {
    if ((name !== "island" && name !== "notch") || !preferencesReady) return false
    appearance = name
    savePreferences()
    return true
  }
  function savePreferences() {
    var saved = Object.assign({}, savedPreferences, {style: appearance, display: displayChoice})
    savedPreferences = saved
    preferences.setText(JSON.stringify(saved) + "\n")
  }
  function setDisplay(name) {
    if (!preferencesReady || (name !== "follow" &&
        !connectedScreens.some(function(screen) { return screen.name === name }))) return false
    displayChoice = name
    savePreferences()
    close()
    return true
  }
  FileView {
    id: preferences
    path: Quickshell.env("HOME") + "/.local/state/omarchy/island.json"
    atomicWrites: true
    printErrors: false
    watchChanges: true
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
      hideTimer.stop()
      eventRemaining = duration
      opened = true
      resumeEvent()
    } catch (e) { console.warn("Dynamic Island: invalid payload") }
  }
  function close() { keyboardMode = false; opened = false; pinned = false; hovered = false; activeTab = "activity"; hoverExit.stop(); hideTimer.stop() }
  function selectTab(name) {
    if (name !== "activity" && name !== "configuration") return false
    activeTab = name
    return true
  }
  function toggleDisplays() {
    selectTab(displayChooserOpen ? "activity" : "configuration")
    if (keyboardMode) Qt.callLater(function() { card.forceActiveFocus() })
  }
  function pauseEvent() {
    if (hideTimer.running) {
      eventRemaining = Math.max(0, eventDeadline - Date.now())
      hideTimer.stop()
    }
  }
  function resumeEvent() {
    if (!opened || duration <= 0 || hovered || pinned || displayChooserOpen) return
    hideTimer.interval = Math.max(1200, eventRemaining)
    eventDeadline = Date.now() + hideTimer.interval
    hideTimer.restart()
  }
  function openNotification() {
    IpcRegistry.call("notifications", "openFromIsland", [notificationKey])
    close()
  }
  onHoveredChanged: { if (hovered) pauseEvent(); else resumeEvent() }
  onPinnedChanged: { if (pinned) pauseEvent(); else { if (keyboardMode) keyboardMode = false; resumeEvent() } }
  Timer { id: hideTimer; onTriggered: root.opened = false }
  Timer { interval: 1000; running: true; repeat: true; onTriggered: root.now = new Date() }
  // Keep brief pointer crossings from reversing a transition mid-flight.
  Timer { id: hoverExit; interval: 100; onTriggered: root.hovered = false }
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
    function expand(): string { root.pinned = true; return "ok" }
    function keyboard(): string {
      if (root.keyboardMode) root.close()
      else { root.pinned = true; root.keyboardMode = true; Qt.callLater(function() { card.forceActiveFocus() }) }
      return "ok"
    }
    function collapse(): string { root.close(); return "ok" }
    function setStyle(name: string): string { return root.setStyle(name) ? "ok" : "invalid style or preferences not ready" }
    function toggleStyle(): string { return root.setStyle(root.notch ? "island" : "notch") ? root.appearance : "preferences not ready" }
    function setDisplay(name: string): string { return root.setDisplay(name) ? "ok" : "display unavailable or preferences not ready" }
    function toggleDisplays(): string { root.toggleDisplays(); return "ok" }
    function selectTab(name: string): string { return root.selectTab(name) ? "ok" : "invalid tab" }
    function state(): string {
      return JSON.stringify({expanded: root.expanded, event: root.opened, media: root.hasMedia,
        playing: root.playing, title: root.player ? root.player.trackTitle : "",
        message: root.message, width: card.width, height: card.height, targetHeight: card.targetHeight,
        compactHeight: Style.bar.sizeHorizontal, surfaceWidth: window.width, surfaceHeight: window.height, style: root.appearance,
        cardY: card.y, topRadius: card.topLeftRadius, codex: root.codex, session: root.codex,
        screenName: window.screen ? window.screen.name : "",
        display: root.displayChoice, displayMissing: root.displayMissing,
        displays: root.connectedScreens.map(function(screen) { return screen.name }),
        displayChooserOpen: root.displayChooserOpen, activeTab: root.activeTab,
        lyricsStatus: root.lyricStatus, lyricCount: root.lyricLines.length, lyricActive: !!root.lyricLine,
        position: root.player && root.player.positionSupported ? root.player.position : -1,
        uiRevision: 12, clock: root.clockText, pinned: root.pinned, hovered: root.hovered, keyboardMode: root.keyboardMode,
        compactSessionVisible: compactSession.visible, compactSessionText: compactCodex.text,
        notification: root.notification, titleLines: notificationTitle.lineCount,
        bodyLines: notificationBody.lineCount, eventTimerRunning: hideTimer.running})
    }
  }

  // One palette and rhythm across compact, session, media and event states.
  readonly property color ink: "#f3f6fb"
  readonly property color mutedInk: "#bcc4d6"
  readonly property color quietInk: "#9099ad"
  readonly property color hairline: "#22d8dfef"
  readonly property color surfaceTop: "#d8242933"
  readonly property color surfaceBottom: "#bb0f121a"
  readonly property int inset: 20

  PanelWindow {
    id: window
    // Layer surfaces otherwise stay on the output focused when they first map.
    screen: root.selectedScreen
    onScreenChanged: { hoverExit.stop(); root.hovered = false }
    anchors.top: true
    readonly property real expandedWidth: Math.min(392, screen ? screen.width - 28 : 392)
    implicitWidth: expandedWidth + 16
    // The compositor surface never negotiates a new size during a transition.
    implicitHeight: Math.min(580, screen ? screen.height : 580)
    margins.top: 0
    color: "transparent"
    surfaceFormat.opaque: false
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "dynamic-island"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.keyboardMode ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    mask: Region { item: card }

    Rectangle {
      id: card
      anchors.horizontalCenter: parent.horizontalCenter
      y: 0
      readonly property real leftContentWidth: root.hasMedia ? 29 + Math.min(118, compactText.implicitWidth) : 0
      readonly property real rightContentWidth: root.followingCodex ? 23 + compactCodex.implicitWidth : 0
      readonly property real targetHeight: root.expanded ? expandedBody.y + expandedBody.implicitHeight + 18 : Style.bar.sizeHorizontal
      width: root.expanded ? window.expandedWidth : Math.min(window.expandedWidth, Math.max(156, capsuleClock.implicitWidth + 68 + 2 * Math.max(leftContentWidth, rightContentWidth)))
      height: targetHeight
      radius: root.expanded ? 24 : Style.bar.sizeHorizontal / 2
      topLeftRadius: root.notch ? 0 : radius
      topRightRadius: topLeftRadius
      gradient: Gradient {
        GradientStop { position: 0; color: root.surfaceTop }
        GradientStop { position: 1; color: root.surfaceBottom }
      }
      border.width: 1
      border.color: root.expanded ? "#42dbe3f3" : "#28d8dfef"
      clip: true
      focus: root.keyboardMode
      Accessible.role: Accessible.Pane
      Accessible.name: strings.t("island")
      Keys.onEscapePressed: function(event) { root.close(); event.accepted = true }
      Behavior on width { NumberAnimation { duration: Style.duration(root.expanded ? 260 : 200); easing.type: Easing.OutCubic } }
      Behavior on height { NumberAnimation { duration: Style.duration(root.expanded ? 260 : 200); easing.type: Easing.OutCubic } }
      Behavior on radius { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
      Behavior on border.color { ColorAnimation { duration: Style.duration(180) } }
      Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: Math.max(0, parent.radius - 1)
        topLeftRadius: root.notch ? 0 : radius
        topRightRadius: topLeftRadius
        color: "transparent"
        border.width: 1
        border.color: "#12ffffff"
      }
      HoverHandler {
        onHoveredChanged: {
          if (hovered) { hoverExit.stop(); root.hovered = true }
          else hoverExit.restart()
        }
      }
      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: { if (root.opened && root.notification && root.notificationKey) root.openNotification(); else if (root.opened) root.close(); else root.pinned = !root.pinned }
      }

      Row {
        x: 12; anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, (parent.width - capsuleClock.width) / 2 - 24)
        spacing: 7
        visible: !root.expanded && root.hasMedia
        opacity: visible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Style.duration(120) } }
        StatusMark { anchors.verticalCenter: parent.verticalCenter; busy: root.playing; width: 16; accentColor: root.playing ? root.accent : root.mutedInk }
        Item {
          id: compactTextViewport
          width: Math.max(0, parent.width - 23); height: compactText.implicitHeight; clip: true
          Label {
            id: compactText
            readonly property bool scrolling: root.playing && !!root.lyricLine && implicitWidth > compactTextViewport.width
            width: scrolling ? implicitWidth : compactTextViewport.width
            text: root.hasMedia ? (root.playing && root.lyricLine ? root.lyricLine : root.player.trackTitle) : ""
            font.pixelSize: 10
            color: root.playing && root.lyricLine ? root.ink : root.mutedInk
            elide: scrolling ? Text.ElideNone : Text.ElideRight
            onTextChanged: { x = 0; Qt.callLater(function() { if (compactText.scrolling && !root.expanded && Style.duration(200) > 0) lyricScroll.restart(); else lyricScroll.stop() }) }
            SequentialAnimation {
              id: lyricScroll
              running: compactText.scrolling && !root.expanded && Style.duration(200) > 0
              loops: Animation.Infinite
              onRunningChanged: if (!running) compactText.x = 0
              PauseAnimation { duration: Style.duration(1000) }
              NumberAnimation { target: compactText; property: "x"; from: 0; to: Math.min(0, compactTextViewport.width - compactText.implicitWidth); duration: Style.duration(Math.max(800, (compactText.implicitWidth - compactTextViewport.width) * 28)); easing.type: Easing.Linear }
              PauseAnimation { duration: Style.duration(1000) }
            }
          }
        }
      }
      Row {
        id: compactSession
        x: (parent.width + capsuleClock.width) / 2 + 10
        width: Math.max(0, parent.width - x - 12); spacing: 6
        anchors.verticalCenter: parent.verticalCenter
        visible: !root.expanded && root.followingCodex
        opacity: visible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Style.duration(120) } }
        Rectangle {
          width: 7; height: 7; radius: 4; color: root.phaseAccent
          anchors.verticalCenter: parent.verticalCenter
          Behavior on color { ColorAnimation { duration: Style.duration(140) } }
        }
        Label {
          id: compactCodex
          width: Math.max(0, parent.width - 13)
          text: root.compactSessionLabel; font.pixelSize: 10; color: root.mutedInk; elide: Text.ElideRight
          Accessible.name: text
        }
      }
      Label {
        id: capsuleClock
        x: root.expanded ? window.expandedWidth - width - root.inset : (parent.width - width) / 2
        y: root.expanded ? 20 : (parent.height - height) / 2
        text: root.clockText; font.pixelSize: 11; font.bold: true
        activeFocusOnTab: root.keyboardMode
        Accessible.role: Accessible.Button
        Accessible.name: strings.t("openCalendar") + ", " + root.clockText
        Accessible.onPressAction: { root.close(); IpcRegistry.call("omarchy.clock", "toggle", []) }
        Keys.onReturnPressed: { root.close(); IpcRegistry.call("omarchy.clock", "toggle", []) }
        Keys.onSpacePressed: { root.close(); IpcRegistry.call("omarchy.clock", "toggle", []) }
        Rectangle { anchors.fill: parent; anchors.margins: -4; radius: 5; color: "transparent"; border.width: parent.activeFocus ? 2 : 0; border.color: root.ink }
        MouseArea {
          anchors.fill: parent; anchors.margins: -5
          acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
          cursorShape: Qt.PointingHandCursor
          onClicked: function(mouse) {
            root.close()
            if (mouse.button === Qt.MiddleButton) timezonePicker.running = true
            else IpcRegistry.call("omarchy.clock", mouse.button === Qt.RightButton ? "cycleFormat" : "toggle", [])
          }
        }
        Behavior on x { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
        Behavior on y { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
      }
      Item {
        x: root.inset; y: 18
        width: window.expandedWidth - capsuleClock.width - root.inset * 2 - 16
        height: 18
        visible: root.expanded
        Row {
          spacing: 8; anchors.verticalCenter: parent.verticalCenter
          Rectangle {
            visible: root.opened
            width: liveText.implicitWidth + 14; height: 18; radius: 9
            color: Qt.rgba(root.liveAccent.r, root.liveAccent.g, root.liveAccent.b, 0.18)
            border.width: 1; border.color: Qt.rgba(root.liveAccent.r, root.liveAccent.g, root.liveAccent.b, 0.26)
            Label { id: liveText; anchors.centerIn: parent; text: root.notification ? strings.t("notification") : strings.t("live"); font.pixelSize: 9; font.bold: true; color: root.liveAccent }
          }
          Label {
            anchors.verticalCenter: parent.verticalCenter
            text: root.opened ? (root.notification ? root.appName || strings.t("notification") : strings.t("island")) : strings.t("island")
            font.pixelSize: 10; color: root.mutedInk; elide: Text.ElideRight
            width: Math.max(0, parent.parent.width - (root.opened ? liveText.implicitWidth + 24 : 0))
          }
        }
      }

      Column {
        id: expandedBody
        x: root.inset; y: 56; width: window.expandedWidth - root.inset * 2; spacing: 16
        opacity: root.expanded ? 1 : 0
        visible: opacity > 0
        enabled: root.expanded
        Behavior on opacity { NumberAnimation { duration: Style.duration(root.expanded ? 180 : 90); easing.type: Easing.OutCubic } }
        Row {
          width: parent.width; spacing: 8
          Accessible.role: Accessible.PageTabList
          TabButton { id: activityTab; tabName: "activity"; text: strings.t("activity") }
          TabButton { id: configurationTab; tabName: "configuration"; text: strings.t("configuration") }
        }
        Column {
          visible: root.opened && !root.notification && !root.displayChooserOpen
          width: parent.width; spacing: 14
          Row {
            width: parent.width; spacing: 14
            Rectangle {
              visible: !!root.icon
              width: 38; height: 38; radius: 12
              color: Qt.rgba(root.liveAccent.r, root.liveAccent.g, root.liveAccent.b, 0.16)
              border.width: 1; border.color: Qt.rgba(root.liveAccent.r, root.liveAccent.g, root.liveAccent.b, 0.22)
              Label { anchors.centerIn: parent; text: root.icon; color: root.liveAccent; font.pixelSize: 22 }
            }
            Column {
              width: parent.width - (root.icon ? 52 : 0); spacing: 5
              Label { text: root.message; width: parent.width; font.pixelSize: 20; font.bold: true; maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight }
              Label { text: root.detail; visible: !!root.detail; color: root.mutedInk; width: parent.width; maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight }
            }
          }
          ProgressBar { visible: root.progress >= 0; width: parent.width; value: root.progress; accentColor: root.liveAccent }
        }
        Column {
          id: notificationContent
          visible: root.opened && root.notification && !root.displayChooserOpen
          enabled: visible
          width: parent.width; spacing: 12
          Row {
            width: parent.width; spacing: 8
            Rectangle {
              visible: !!root.icon
              width: 22; height: 22; radius: 7
              color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.16)
              Label { anchors.centerIn: parent; text: root.icon; color: root.accent; font.pixelSize: 12 }
            }
            Label {
              width: parent.width - (root.icon ? 30 : 0)
              text: root.appName || strings.t("notification")
              font.pixelSize: 10; font.bold: true; color: root.mutedInk; elide: Text.ElideRight
            }
          }
          Label {
            id: notificationTitle
            width: parent.width; text: root.message
            font.pixelSize: 16; font.bold: true; lineHeight: 1.15
            wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
          }
          Label {
            id: notificationBody
            visible: !!root.detail
            width: parent.width; text: root.detail
            font.pixelSize: 12; lineHeight: 1.35; color: root.mutedInk
            wrapMode: Text.Wrap; maximumLineCount: 6; elide: Text.ElideRight
          }
          Row {
            width: parent.width; height: 36; spacing: 8
            Action { width: (parent.width - parent.spacing) / 2; text: strings.t("openNotification"); primary: true; enabled: !!root.notificationKey; onClicked: root.openNotification() }
            Action { width: (parent.width - parent.spacing) / 2; text: strings.t("dismiss"); onClicked: root.close() }
          }
        }
        Column {
          id: sessionContent
          visible: !root.opened && !root.displayChooserOpen
          enabled: visible
          width: parent.width; spacing: 16
          Rectangle {
            width: parent.width; radius: 16
            height: sessionColumn.y + sessionColumn.implicitHeight + 14
            color: "#10ffffff"; border.width: 1; border.color: "#12ffffff"
            visible: root.followingCodex || !root.hasMedia
            Column {
              id: sessionColumn
              x: 14; y: 14; width: parent.width - 28; spacing: 8
              Row {
                width: parent.width; spacing: 10
                Rectangle {
                  width: 26; height: 26; radius: 9
                  color: Qt.rgba(root.phaseAccent.r, root.phaseAccent.g, root.phaseAccent.b, 0.16)
                  StatusMark { anchors.centerIn: parent; width: 16; accentColor: root.phaseAccent }
                }
                Column {
                  width: parent.width - 36; spacing: 2
                  Label { width: parent.width; text: root.followingCodex ? root.codex.providerLabel + " · " + root.codexLabel : strings.t("island"); font.pixelSize: root.hasMedia ? 13 : 18; font.bold: true; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight }
                  Label { width: parent.width; text: root.followingCodex ? root.codex.title || strings.t("agentSession") : root.now.toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), "dddd, d MMMM"); font.pixelSize: 12; color: root.mutedInk; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight }
                }
              }
            }
          }
          Column {
            visible: root.hasMedia
            width: parent.width; spacing: 14
            Row {
              width: parent.width; spacing: 14
              Rectangle {
                width: 60; height: 60; radius: 14; color: "#28303d"; clip: true
                border.width: 1; border.color: "#16ffffff"
                Image { id: artwork; anchors.fill: parent; source: root.player && /^file:/.test(root.player.trackArtUrl) ? root.player.trackArtUrl : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true }
                Rectangle { anchors.fill: parent; color: "#30000000"; visible: artwork.status === Image.Ready }
                Label { anchors.centerIn: parent; text: "󰝚"; color: root.mutedInk; visible: artwork.status !== Image.Ready; font.pixelSize: 24 }
              }
              Column {
                width: parent.width - 74; spacing: 5
                Label { width: parent.width; text: root.hasMedia ? root.player.trackTitle : ""; font.pixelSize: 14; font.bold: true; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight }
                Label { width: parent.width; text: root.hasMedia ? root.player.trackArtist || root.player.identity : ""; color: root.mutedInk; font.pixelSize: 11; elide: Text.ElideRight }
                Label { width: parent.width; text: root.playing ? strings.t("nowPlaying") : strings.t("paused"); color: root.playing ? root.accent : root.quietInk; font.pixelSize: 10 }
              }
            }
            Column {
              width: parent.width; spacing: 6
              Label { width: parent.width; font.pixelSize: 13; text: root.lyricLine || strings.t(root.lyricStatus === "loading" ? "lyricsLoading" : root.lyricStatus === "ready" ? "lyricsIntro" : "lyricsUnavailable"); maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight; color: root.lyricLine ? root.ink : root.mutedInk }
              Row {
                visible: root.lyricStatus === "ready"
                spacing: 6
                Rectangle { width: 4; height: 4; radius: 2; color: root.quietInk; anchors.verticalCenter: parent.verticalCenter }
                Label { text: "LRCLIB"; font.pixelSize: 9; color: root.quietInk }
              }
            }
            Column {
              visible: root.hasMediaProgress
              width: parent.width; spacing: 6
              ProgressBar { width: parent.width; height: 3; value: Math.max(0, Math.min(1, root.mediaPosition / root.mediaLength)); accentColor: root.accent }
              Item {
                width: parent.width; height: timeNow.implicitHeight
                Label { id: timeNow; text: root.formatTime(root.mediaPosition); font.pixelSize: 9; color: root.quietInk }
                Label { anchors.right: parent.right; text: root.formatTime(root.mediaLength); font.pixelSize: 9; color: root.quietInk }
              }
            }
            Row {
              anchors.horizontalCenter: parent.horizontalCenter; spacing: 18
              Control { text: "󰒮"; accessibleName: strings.t("previous"); enabled: !!root.player && root.player.canGoPrevious; onClicked: root.player.previous() }
              Control { primary: true; text: root.playing ? "󰏤" : "󰐊"; accessibleName: strings.t(root.playing ? "pause" : "play"); enabled: !!root.player && root.player.canTogglePlaying; onClicked: root.player.togglePlaying() }
              Control { text: "󰒭"; accessibleName: strings.t("next"); enabled: !!root.player && root.player.canGoNext; onClicked: root.player.next() }
            }
          }
          Rectangle { width: parent.width; height: 1; color: root.hairline }
          Item {
            width: parent.width; height: 32
            Row {
              anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; spacing: 8
              Label {
                color: root.mutedInk; font.pixelSize: 11
                text: root.battery && root.battery.isPresent ? (UPower.onBattery ? "󰁹" : "󰂄") + "  " + Commons.I18n.formatNumber(Math.round(root.battery.percentage * 100)) + "%" : ""
                visible: !!text
              }
              Label {
                visible: root.opened && hideTimer.running
                color: root.quietInk; font.pixelSize: 10
                text: "·  " + Commons.I18n.formatNumber(Math.max(1, Math.ceil(root.eventRemaining / 1000))) + "s"
              }
            }
            Row {
              id: footerActions
              anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 8
              Action { width: 78; height: 32; selected: root.pinned; text: strings.t(root.pinned ? "unpin" : "pin"); onClicked: root.pinned = !root.pinned }
            }
          }
        }
        Column {
          id: configurationContent
          visible: root.displayChooserOpen
          enabled: visible
          width: parent.width; spacing: 12
          Label { text: strings.t("appearance"); font.pixelSize: 14; font.bold: true }
          Row {
            width: parent.width; spacing: 8
            Repeater {
              model: ["island", "notch"]
              delegate: Action {
                required property string modelData
                width: (configurationContent.width - 8) / 2; height: 40
                text: strings.t(modelData); selected: root.appearance === modelData
                enabled: root.preferencesReady
                Accessible.role: Accessible.RadioButton
                Accessible.checkable: true
                Accessible.checked: selected
                onClicked: root.setStyle(modelData)
              }
            }
          }
          Rectangle { width: parent.width; height: 1; color: root.hairline }
          Label { text: strings.t("display"); font.pixelSize: 14; font.bold: true }
          Label {
            width: parent.width; text: root.displayLabel
            color: root.mutedInk; wrapMode: Text.WrapAnywhere
          }
          Flickable {
            id: displayViewport
            width: parent.width
            height: Math.min(displayRows.implicitHeight, Math.max(40, window.height - y - configurationContent.y - expandedBody.y - 18))
            contentHeight: displayRows.implicitHeight
            clip: true; boundsBehavior: Flickable.StopAtBounds
            Column {
              id: displayRows
              width: parent.width; spacing: 6
              Repeater {
                model: root.displayOptions
                delegate: Action {
                  required property var modelData
                  width: displayRows.width; height: 40
                  contentInset: 30
                  text: modelData.label; selected: root.displayChoice === modelData.name
                  enabled: root.preferencesReady
                  Accessible.role: Accessible.RadioButton
                  Accessible.checkable: true
                  Accessible.checked: selected
                  onActiveFocusChanged: if (activeFocus) displayViewport.contentY = Math.max(0, Math.min(y, displayViewport.contentHeight - displayViewport.height))
                  onClicked: root.setDisplay(modelData.name)
                  Rectangle { x: 12; anchors.verticalCenter: parent.verticalCenter; width: 12; height: 12; radius: 6; color: "transparent"; border.width: 1; border.color: root.mutedInk
                    Rectangle { anchors.centerIn: parent; width: 6; height: 6; radius: 3; color: root.ink; visible: selected }
                  }
                }
              }
            }
          }
        }
      }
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
    height: 4
    radius: height / 2
    color: "#2acbd5e8"
    Rectangle {
      width: parent.width * Math.max(0, Math.min(1, parent.value))
      height: parent.height
      radius: parent.radius
      color: parent.accentColor
      Behavior on width { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
      Behavior on color { ColorAnimation { duration: Style.duration(140) } }
    }
  }
  component StatusMark: Item {
    width: 18; height: 14
    property bool busy: root.followingCodex && root.codex.phase === "working"
    property color accentColor: root.accent
    readonly property color markColor: busy || (root.followingCodex && root.codex.phase === "waiting") ? accentColor : root.mutedInk
    Rectangle { anchors.centerIn: parent; width: 5; height: 5; radius: 3; color: parent.markColor; visible: !parent.busy }
    Row {
      anchors.centerIn: parent; spacing: 2; visible: parent.busy
      Repeater {
        model: 3
        Rectangle {
          id: activityBar
          required property int index
          width: 2; height: [5, 11, 7][index]; radius: 1; color: accentColor
          anchors.verticalCenter: parent.verticalCenter
          SequentialAnimation on height {
            running: activityBar.visible && Style.duration(240) > 0
            loops: Animation.Infinite
            onRunningChanged: if (!running) activityBar.height = [5, 11, 7][activityBar.index]
            NumberAnimation { to: 4; duration: Style.duration(480 + activityBar.index * 100); easing.type: Easing.InOutSine }
            NumberAnimation { to: 12; duration: Style.duration(480 + activityBar.index * 100); easing.type: Easing.InOutSine }
          }
        }
      }
    }
  }
  component Action: Rectangle {
    property string text: ""
    property real contentInset: 10
    property bool selected: false
    property bool primary: false
    signal clicked()
    width: 120; height: 34; radius: 10
    color: !enabled ? "#10ffffff" : actionPointer.containsMouse ? (primary ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.28) : "#34ffffff") : primary ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.18) : selected ? "#24ffffff" : "#12ffffff"
    opacity: enabled ? 1 : 0.45
    border.width: activeFocus || selected || primary ? 1 : 0
    border.color: activeFocus ? root.ink : primary ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.32) : "#5ccbd5e8"
    activeFocusOnTab: root.keyboardMode && root.expanded && enabled && visible
    Keys.onReturnPressed: if (enabled) clicked()
    Keys.onSpacePressed: if (enabled) clicked()
    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.onPressAction: if (enabled) clicked()
    Label { anchors.centerIn: parent; width: parent.width - parent.contentInset * 2; horizontalAlignment: Text.AlignHCenter; text: parent.text; elide: Text.ElideRight; font.pixelSize: 11; font.bold: primary || selected; color: root.ink }
    MouseArea { id: actionPointer; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (parent.enabled) parent.clicked() }
    Behavior on color { ColorAnimation { duration: Style.duration(110) } }
  }
  component Control: Rectangle {
    property string text: ""
    property string accessibleName: ""
    property bool primary: false
    signal clicked()
    width: 44; height: 36; radius: 13
    color: !enabled ? "#10ffffff" : pointer.containsMouse ? (primary ? "#f0f3f8" : "#34ffffff") : primary ? "#e3e8f0" : "#13ffffff"
    opacity: enabled ? 1 : 0.35
    activeFocusOnTab: root.keyboardMode && root.expanded && enabled && visible
    Accessible.role: Accessible.Button
    Accessible.name: accessibleName
    Accessible.onPressAction: if (enabled) clicked()
    Keys.onReturnPressed: if (enabled) clicked()
    Keys.onSpacePressed: if (enabled) clicked()
    border.width: activeFocus ? 2 : primary ? 0 : 1
    border.color: activeFocus ? root.accent : "#14ffffff"
    Label { anchors.centerIn: parent; text: parent.text; color: parent.primary ? "#151820" : root.ink; font.pixelSize: 20 }
    MouseArea { id: pointer; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (parent.enabled) parent.clicked() }
    Behavior on color { ColorAnimation { duration: Style.duration(110) } }
  }
  component TabButton: Action {
    required property string tabName
    width: (expandedBody.width - 8) / 2
    selected: root.activeTab === tabName
    Accessible.role: Accessible.PageTab
    Accessible.selected: selected
    onClicked: root.selectTab(tabName)
    function moveTab() {
      var target = tabName === "activity" ? configurationTab : activityTab
      root.selectTab(target.tabName)
      target.forceActiveFocus()
    }
    Keys.onLeftPressed: moveTab()
    Keys.onRightPressed: moveTab()
  }
}
