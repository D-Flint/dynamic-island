import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import "OsdModel.js" as Model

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
  Timer { interval: 200; running: root.hasMedia && root.playing && root.lyricLines.length > 0; repeat: true; onTriggered: root.updateLyric() }
  Connections {
    target: root.player
    function onPositionChanged() { root.updateLyric() }
    function onIsPlayingChanged() { root.updateLyric() }
  }
  property date now: new Date()
  property bool hovered: false
  property bool keyboardMode: false
  readonly property bool expanded: opened || pinned || hovered
  readonly property color accent: Commons.Color.accent
  readonly property var battery: UPower.displayDevice
  property string appearance: "island"
  readonly property bool notch: appearance === "notch"
  property bool preferencesReady: false
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }
  property var codex: ({threadId: "", phase: "offline", title: ""})
  readonly property bool followingCodex: !!codex.threadId
  readonly property string codexLabel: strings.t("codex." + (codex.phase || "offline"))
  Process {
    id: codexStatus
    command: ["python3", "-u", decodeURIComponent(Qt.resolvedUrl("CodexStatus.py").toString().replace(/^file:\/\//, ""))]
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
      root.codex = {threadId: root.codex.threadId, phase: "offline", title: root.codex.title}
      codexRestart.restart()
    }
  }
  Process { id: timezonePicker; command: ["omarchy-menu-timezone"] }
  Timer { id: codexRestart; interval: 5000; onTriggered: codexStatus.running = true }

  function setStyle(name) {
    if ((name !== "island" && name !== "notch") || !preferencesReady) return false
    appearance = name
    preferences.setText(JSON.stringify({style: name}) + "\n")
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
      try {
        var saved = JSON.parse(text())
        if (saved.style === "island" || saved.style === "notch") root.appearance = saved.style
      } catch (e) {}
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
  function close() { keyboardMode = false; opened = false; pinned = false; hideTimer.stop() }
  function pauseEvent() {
    if (hideTimer.running) {
      eventRemaining = Math.max(0, eventDeadline - Date.now())
      hideTimer.stop()
    }
  }
  function resumeEvent() {
    if (!opened || duration <= 0 || hovered || pinned) return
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
    function state(): string {
      return JSON.stringify({expanded: root.expanded, event: root.opened, media: root.hasMedia,
        playing: root.playing, title: root.player ? root.player.trackTitle : "",
        message: root.message, width: card.width, height: card.height, targetHeight: card.targetHeight,
        compactHeight: Style.bar.sizeHorizontal, surfaceWidth: window.width, surfaceHeight: window.height, style: root.appearance,
        cardY: card.y, topRadius: card.topLeftRadius, codex: root.codex,
        lyricsStatus: root.lyricStatus, lyricCount: root.lyricLines.length, lyricActive: !!root.lyricLine, position: root.player && root.player.positionSupported ? root.player.position : -1, uiRevision: 5, clock: root.clockText, pinned: root.pinned, hovered: root.hovered, keyboardMode: root.keyboardMode,
        notification: root.notification, titleLines: notificationTitle.lineCount,
        bodyLines: notificationBody.lineCount, eventTimerRunning: hideTimer.running})
    }
  }

  // One palette and rhythm across compact, session, media and event states.
  readonly property color ink: "#f0f2f7"
  readonly property color mutedInk: "#b7bdcb"
  readonly property color quietInk: "#929bab"
  readonly property color hairline: "#24d8dfef"
  readonly property int inset: 20

  PanelWindow {
    id: window
    anchors.top: true
    readonly property real expandedWidth: Math.min(380, screen ? screen.width - 32 : 380)
    implicitWidth: expandedWidth + 16
    // The compositor surface never negotiates a new size during a transition.
    implicitHeight: Math.min(560, screen ? screen.height : 560)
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
      readonly property real leftContentWidth: root.hasMedia ? 21 + Math.min(100, compactText.implicitWidth) : 0
      readonly property real rightContentWidth: root.followingCodex ? 17 + compactCodex.implicitWidth : 0
      readonly property real targetHeight: root.expanded ? expandedBody.y + expandedBody.implicitHeight + 18 : Style.bar.sizeHorizontal
      width: root.expanded ? window.expandedWidth : Math.min(window.expandedWidth, Math.max(128, capsuleClock.implicitWidth + 44 + 2 * Math.max(leftContentWidth, rightContentWidth)))
      height: targetHeight
      radius: root.expanded ? 22 : Style.bar.sizeHorizontal / 2
      topLeftRadius: root.notch ? 0 : radius
      topRightRadius: topLeftRadius
      gradient: Gradient {
        GradientStop { position: 0; color: "#dc202329" }
        GradientStop { position: 1; color: "#c00c0e13" }
      }
      border.width: 1
      border.color: root.expanded ? "#3dd5deef" : "#27d5deef"
      clip: true
      focus: root.keyboardMode
      Accessible.role: Accessible.Pane
      Accessible.name: strings.t("island")
      Keys.onEscapePressed: function(event) { root.close(); event.accepted = true }
      Behavior on width { NumberAnimation { duration: Style.duration(root.expanded ? 260 : 200); easing.type: Easing.OutCubic } }
      Behavior on height { NumberAnimation { duration: Style.duration(root.expanded ? 260 : 200); easing.type: Easing.OutCubic } }
      Behavior on radius { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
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
        width: Math.max(0, (parent.width - capsuleClock.width) / 2 - 23)
        spacing: 6
        visible: !root.expanded && root.hasMedia
        StatusMark { anchors.verticalCenter: parent.verticalCenter; busy: root.playing; width: 15 }
        Item {
          id: compactTextViewport
          width: Math.max(0, parent.width - 21); height: compactText.implicitHeight; clip: true
          Label {
            id: compactText
            readonly property bool scrolling: root.playing && !!root.lyricLine && implicitWidth > compactTextViewport.width
            width: scrolling ? implicitWidth : compactTextViewport.width
            text: root.hasMedia ? (root.playing && root.lyricLine ? root.lyricLine : root.player.trackTitle) : ""
            font.pixelSize: 10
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
        x: (parent.width + capsuleClock.width) / 2 + 10
        width: Math.max(0, parent.width - x - 12); spacing: 5
        anchors.verticalCenter: parent.verticalCenter
        visible: !root.expanded && root.followingCodex
        StatusMark { anchors.verticalCenter: parent.verticalCenter; width: 12 }
        Label {
          id: compactCodex
          width: Math.max(0, parent.width - 17)
          text: root.codexLabel; font.pixelSize: 10; color: root.mutedInk; elide: Text.ElideRight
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
        Rectangle { anchors.fill: parent; anchors.margins: -4; radius: 4; color: "transparent"; border.width: parent.activeFocus ? 2 : 0; border.color: root.ink }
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
      Label {
        x: root.inset; y: 20
        width: window.expandedWidth - capsuleClock.width - root.inset * 2 - 16
        text: root.opened ? (root.notification ? root.appName || strings.t("notification") : strings.t("island")) : strings.t("island")
        font.pixelSize: 10; color: root.mutedInk; elide: Text.ElideRight
        visible: root.expanded
      }

      Column {
        id: expandedBody
        x: root.inset; y: 54; width: window.expandedWidth - root.inset * 2; spacing: 16
        opacity: root.expanded ? 1 : 0
        visible: opacity > 0
        enabled: root.expanded
        Behavior on opacity { NumberAnimation { duration: Style.duration(root.expanded ? 180 : 90); easing.type: Easing.OutCubic } }
        Column {
          visible: root.opened && !root.notification
          width: parent.width; spacing: 12
          Row {
            width: parent.width; spacing: 12
            Label { text: root.icon; color: root.accent; font.pixelSize: 26; width: 30; visible: !!text }
            Column {
              width: parent.width - (root.icon ? 42 : 0); spacing: 6
              Label { text: root.message; width: parent.width; font.pixelSize: 18; font.bold: true; maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight }
              Label { text: root.detail; visible: !!root.detail; color: root.mutedInk; width: parent.width; maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight }
            }
          }
          Rectangle {
            visible: root.progress >= 0
            width: parent.width; height: 4; radius: 2; color: "#35cbd5e8"
            Rectangle {
              width: parent.width * Math.max(0, Math.min(1, root.progress)); height: 4; radius: 2; color: root.accent
              Behavior on width { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
            }
          }
        }
        Column {
          id: notificationContent
          visible: root.opened && root.notification
          enabled: visible
          width: parent.width; spacing: 12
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
            font.pixelSize: 12; lineHeight: 1.3; color: root.mutedInk
            wrapMode: Text.Wrap; maximumLineCount: 6; elide: Text.ElideRight
          }
          Row {
            width: parent.width; height: 34; spacing: 8
            Action { width: (parent.width - parent.spacing) / 2; text: strings.t("openNotification"); enabled: !!root.notificationKey; onClicked: root.openNotification() }
            Action { width: (parent.width - parent.spacing) / 2; text: strings.t("dismiss"); onClicked: root.close() }
          }
        }
        Column {
          id: sessionContent
          visible: !root.opened
          enabled: visible
          width: parent.width; spacing: 18
          Row {
            width: parent.width; spacing: 10
            visible: root.followingCodex || !root.hasMedia
            StatusMark { y: 5; width: 18 }
            Column {
              width: parent.width - 28; spacing: 6
              Label { width: parent.width; text: root.followingCodex ? "Codex · " + root.codexLabel : strings.t("island"); font.pixelSize: root.hasMedia ? 13 : 18; font.bold: true; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight }
              Label { width: parent.width; text: root.followingCodex ? root.codex.title || strings.t("codexSession") : root.now.toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), "dddd, d MMMM"); font.pixelSize: 12; color: root.mutedInk; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight }
            }
          }
          Rectangle { visible: root.hasMedia && root.followingCodex; width: parent.width; height: 1; color: root.hairline }
          Column {
            visible: root.hasMedia
            width: parent.width; spacing: 16
            Row {
              width: parent.width; spacing: 14
              Rectangle {
                width: 56; height: 56; radius: 10; color: "#2e333e"; clip: true
                Image { id: artwork; anchors.fill: parent; source: root.player && /^file:/.test(root.player.trackArtUrl) ? root.player.trackArtUrl : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true }
                Label { anchors.centerIn: parent; text: "󰝚"; color: root.mutedInk; visible: artwork.status !== Image.Ready; font.pixelSize: 24 }
              }
              Column {
                width: parent.width - 70; spacing: 5
                Label { width: parent.width; text: root.hasMedia ? root.player.trackTitle : ""; font.pixelSize: 14; font.bold: true; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight }
                Label { width: parent.width; text: root.hasMedia ? root.player.trackArtist || root.player.identity : ""; color: root.mutedInk; font.pixelSize: 11; elide: Text.ElideRight }
              }
            }
            Column {
              width: parent.width; spacing: 5
              Label { width: parent.width; font.pixelSize: 13; text: root.lyricLine || strings.t(root.lyricStatus === "loading" ? "lyricsLoading" : root.lyricStatus === "ready" ? "lyricsIntro" : "lyricsUnavailable"); maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight; color: root.lyricLine ? root.ink : root.mutedInk }
              Label { text: "LRCLIB"; font.pixelSize: 9; color: root.quietInk; visible: root.lyricStatus === "ready" }
            }
            Row {
              anchors.horizontalCenter: parent.horizontalCenter; spacing: 20
              Control { text: "󰒮"; accessibleName: strings.t("previous"); enabled: !!root.player && root.player.canGoPrevious; onClicked: root.player.previous() }
              Control { primary: true; text: root.playing ? "󰏤" : "󰐊"; accessibleName: strings.t(root.playing ? "pause" : "play"); enabled: !!root.player && root.player.canTogglePlaying; onClicked: root.player.togglePlaying() }
              Control { text: "󰒭"; accessibleName: strings.t("next"); enabled: !!root.player && root.player.canGoNext; onClicked: root.player.next() }
            }
          }
          Rectangle { width: parent.width; height: 1; color: root.hairline }
          Item {
            width: parent.width; height: 32
            Label {
              anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
              color: root.mutedInk; font.pixelSize: 11
              text: root.battery && root.battery.isPresent ? (UPower.onBattery ? "󰁹  " : "󰂄  ") + Commons.I18n.formatNumber(Math.round(root.battery.percentage * 100)) + "%" : ""
              width: Math.max(0, parent.width - footerActions.width - 12); elide: Text.ElideRight
            }
            Row {
              id: footerActions
              anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 8
              Action { width: 76; height: 32; selected: root.pinned; text: strings.t(root.pinned ? "unpin" : "pin"); onClicked: root.pinned = !root.pinned }
              StyleSwitch { onClicked: root.setStyle(root.notch ? "island" : "notch") }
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
  component StatusMark: Item {
    width: 18; height: 14
    property bool busy: root.followingCodex && root.codex.phase === "working"
    readonly property color markColor: busy || (root.followingCodex && root.codex.phase === "waiting") ? root.accent : root.mutedInk
    Rectangle { anchors.centerIn: parent; width: 5; height: 5; radius: 3; color: parent.markColor; visible: !parent.busy }
    Row {
      anchors.centerIn: parent; spacing: 2; visible: parent.busy
      Repeater {
        model: 3
        Rectangle {
          id: activityBar
          required property int index
          width: 2; height: [5, 11, 7][index]; radius: 1; color: root.accent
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
    property bool selected: false
    signal clicked()
    width: 120; height: 34; radius: 9
    color: actionPointer.containsMouse ? "#35ffffff" : selected ? "#26ffffff" : "#13ffffff"
    opacity: enabled ? 1 : 0.4
    border.width: activeFocus || selected ? 1 : 0
    border.color: activeFocus ? root.ink : "#60cbd5e8"
    activeFocusOnTab: root.keyboardMode && root.expanded && enabled && visible
    Keys.onReturnPressed: if (enabled) clicked()
    Keys.onSpacePressed: if (enabled) clicked()
    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.onPressAction: if (enabled) clicked()
    Label { anchors.centerIn: parent; text: parent.text; font.pixelSize: 11 }
    MouseArea { id: actionPointer; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: parent.clicked() }
    Behavior on color { ColorAnimation { duration: Style.duration(100) } }
  }
  component Control: Rectangle {
    property string text: ""
    property string accessibleName: ""
    property bool primary: false
    signal clicked()
    width: 44; height: 36; radius: 12
    color: pointer.containsMouse ? "#35ffffff" : primary ? "#e1e5ed" : "#14ffffff"
    opacity: enabled ? 1 : 0.35
    activeFocusOnTab: root.keyboardMode && root.expanded && enabled && visible
    Accessible.role: Accessible.Button
    Accessible.name: accessibleName
    Accessible.onPressAction: if (enabled) clicked()
    Keys.onReturnPressed: if (enabled) clicked()
    Keys.onSpacePressed: if (enabled) clicked()
    border.width: activeFocus ? 2 : 0; border.color: root.accent
    Label { anchors.centerIn: parent; text: parent.text; color: parent.primary && !pointer.containsMouse ? "#151820" : root.ink; font.pixelSize: 20 }
    MouseArea { id: pointer; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: parent.clicked() }
  }
  component StyleSwitch: Rectangle {
    signal clicked()
    width: 34; height: 32; radius: 9
    color: pointer.containsMouse ? "#35ffffff" : "#13ffffff"
    activeFocusOnTab: root.keyboardMode && root.expanded && enabled && visible
    Keys.onReturnPressed: clicked()
    Keys.onSpacePressed: clicked()
    border.width: activeFocus ? 1 : 0; border.color: root.ink
    Accessible.role: Accessible.Button
    Accessible.name: strings.t(root.notch ? "switchIsland" : "switchNotch")
    Accessible.onPressAction: clicked()
    Rectangle {
      anchors.centerIn: parent; width: 20; height: 14; radius: 3
      color: "transparent"; border.width: 1; border.color: root.mutedInk
      Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter; y: root.notch ? 3 : 0
        width: 9; height: 3; radius: root.notch ? 2 : 0
        color: root.ink
      }
    }
    MouseArea { id: pointer; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: parent.clicked() }
  }
}
