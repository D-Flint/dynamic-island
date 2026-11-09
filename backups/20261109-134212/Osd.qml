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
        message: root.message, width: card.width, height: card.height,
        compactHeight: Style.bar.sizeHorizontal, surfaceWidth: window.width, surfaceHeight: window.height, style: root.appearance,
        cardY: card.y, topRadius: card.topLeftRadius, codex: root.codex,
        lyricsStatus: root.lyricStatus, lyricCount: root.lyricLines.length, lyricActive: !!root.lyricLine, position: root.player && root.player.positionSupported ? root.player.position : -1, uiRevision: 4, clock: root.clockText, pinned: root.pinned, hovered: root.hovered, keyboardMode: root.keyboardMode,
        notification: root.notification, titleLines: notificationTitle.lineCount,
        bodyLines: notificationBody.lineCount, eventTimerRunning: hideTimer.running})
    }
  }

  PanelWindow {
    id: window
    anchors.top: true
    // Never resize the Wayland surface during motion. A resize round-trip
    // also starts Hyprland's layer animation, fighting our QML animation.
    readonly property real expandedWidth: Math.min(380, screen ? screen.width - 32 : 380)
    implicitWidth: expandedWidth + 16
    implicitHeight: Style.bar.sizeHorizontal + 388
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
      readonly property real leftContentWidth: root.hasMedia ? 31 + compactText.implicitWidth : 0
      readonly property real rightContentWidth: root.followingCodex ? compactCodex.implicitWidth : 0
      width: root.expanded ? window.expandedWidth : Math.min(window.expandedWidth, Math.max(120, capsuleClock.implicitWidth + 56 + 2 * Math.max(leftContentWidth, rightContentWidth)))
      height: root.expanded ? (root.opened ? (root.notification ? notificationContent.implicitHeight + 40 : (root.detail ? 110 : 86)) : root.hasMedia ? 292 : 184) : Style.bar.sizeHorizontal
      radius: root.expanded ? 28 : Style.bar.sizeHorizontal / 2
      topLeftRadius: root.notch ? 0 : radius
      topRightRadius: topLeftRadius
      // Dark glass; compositor blur is scoped to the nontransparent card.
      gradient: Gradient {
        GradientStop { position: 0; color: "#c21c1d22" }
        GradientStop { position: 0.45; color: "#b30e0f13" }
        GradientStop { position: 1; color: "#bf08090c" }
      }
      border.width: 1
      border.color: root.expanded ? "#48e2e5ef" : "#30d5d9e4"
      clip: true
      focus: root.keyboardMode
      Accessible.role: Accessible.Pane
      Accessible.name: strings.t("island")
      Keys.onEscapePressed: function(event) { root.close(); event.accepted = true }
      Behavior on width { NumberAnimation { duration: Style.duration(root.expanded ? 280 : 220); easing.type: Easing.OutCubic } }
      Behavior on height { NumberAnimation { duration: Style.duration(root.expanded ? 280 : 220); easing.type: Easing.OutCubic } }
      Behavior on radius { NumberAnimation { duration: Style.duration(root.expanded ? 280 : 220); easing.type: Easing.OutCubic } }
      Behavior on border.color { ColorAnimation { duration: Style.duration(180) } }
      Behavior on y { NumberAnimation { duration: Style.duration(450); easing.type: Easing.OutCubic } }
      Behavior on topLeftRadius { NumberAnimation { duration: Style.duration(450); easing.type: Easing.OutCubic } }

      HoverHandler {
        id: hover
        onHoveredChanged: {
          if (hovered) { hoverExit.stop(); root.hovered = true }
          else hoverExit.restart()
        }
      }
      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: { if (root.opened && root.notification) root.openNotification(); else if (root.opened) root.close(); else root.pinned = !root.pinned }
      }

      Row {
        x: 20; anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, (parent.width - capsuleClock.width) / 2 - 28)
        spacing: 8
        opacity: root.expanded ? 0 : 1
        visible: opacity > 0 && root.hasMedia
        Behavior on opacity { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
        StatusMark { anchors.verticalCenter: parent.verticalCenter }
        Item {
          id: compactTextViewport
          width: Math.max(0, parent.width - 31)
          height: compactText.implicitHeight; clip: true
          Label {
            id: compactText
            readonly property bool scrolling: root.playing && !!root.lyricLine && implicitWidth > compactTextViewport.width
            width: scrolling ? implicitWidth : compactTextViewport.width
            text: root.hasMedia ? (root.playing && root.lyricLine ? root.lyricLine : root.player.trackTitle) : root.followingCodex ? "Codex · " + root.codexLabel : strings.t("codex.ready")
            font.pixelSize: 12; font.bold: true
            elide: scrolling ? Text.ElideNone : Text.ElideRight
            onTextChanged: { x = 0; Qt.callLater(function() { if (compactText.scrolling && !root.expanded && Style.duration(200) > 0) lyricScroll.restart(); else lyricScroll.stop() }) }
            SequentialAnimation {
              id: lyricScroll
              running: compactText.scrolling && !root.expanded && Style.duration(200) > 0
              loops: Animation.Infinite
              onRunningChanged: if (!running) compactText.x = 0
              PauseAnimation { duration: Style.duration(900) }
              NumberAnimation { target: compactText; property: "x"; from: 0; to: Math.min(0, compactTextViewport.width - compactText.implicitWidth); duration: Style.duration(Math.max(800, (compactText.implicitWidth - compactTextViewport.width) * 28)); easing.type: Easing.Linear }
              PauseAnimation { duration: Style.duration(900) }
            }
          }
        }
      }

      Label {
        id: compactCodex
        x: (parent.width + capsuleClock.width) / 2 + 8
        width: Math.max(0, parent.width - x - 16)
        anchors.verticalCenter: parent.verticalCenter
        visible: !root.expanded && root.followingCodex
        text: "Codex · " + root.codexLabel
        font.pixelSize: 11
        color: "#b9bfcb"
        elide: Text.ElideRight
      }

      Label {
        id: capsuleClock
        x: root.expanded ? parent.width - width - 20 : (parent.width - width) / 2
        y: root.expanded ? 24 : (parent.height - height) / 2
        width: implicitWidth; horizontalAlignment: Text.AlignRight
        text: root.clockText; font.pixelSize: 11; font.bold: true
        color: "#d1d5df"
        activeFocusOnTab: root.keyboardMode
        Accessible.role: Accessible.Button
        Accessible.name: strings.t("openCalendar") + ", " + root.clockText
        Accessible.onPressAction: { root.close(); IpcRegistry.call("omarchy.clock", "toggle", []) }
        Keys.onReturnPressed: { root.close(); IpcRegistry.call("omarchy.clock", "toggle", []) }
        Keys.onSpacePressed: { root.close(); IpcRegistry.call("omarchy.clock", "toggle", []) }
        Rectangle { anchors.fill: parent; anchors.margins: -4; radius: 4; color: "transparent"; border.width: parent.activeFocus ? 2 : 0; border.color: "#f5f5f7" }
        MouseArea {
          anchors.fill: parent; anchors.margins: -8
          acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
          cursorShape: Qt.PointingHandCursor
          onClicked: function(mouse) {
            root.close()
            if (mouse.button === Qt.MiddleButton) timezonePicker.running = true
            else IpcRegistry.call("omarchy.clock", mouse.button === Qt.RightButton ? "cycleFormat" : "toggle", [])
          }
        }
        Behavior on y { NumberAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
      }

      Column {
        x: (parent.width - width) / 2; y: 19; width: window.expandedWidth - 44; spacing: 12
        opacity: root.expanded && root.opened && !root.notification ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Style.duration(260); easing.type: Easing.OutCubic } }
        Row {
          spacing: 12; width: parent.width - 56
          Label { text: root.icon; color: root.accent; font.pixelSize: 24; width: 28 }
          Column {
            width: parent.width - 40; spacing: 5
            Label { text: root.message; width: parent.width; font.bold: true; elide: Text.ElideRight }
            Label { text: root.detail; visible: !!root.detail; color: "#aaaab3"; width: parent.width; elide: Text.ElideRight }
          }
        }
        Rectangle {
          visible: root.progress >= 0
          width: parent.width; height: 5; radius: 3; color: "#35353a"
          Rectangle {
            width: parent.width * Math.max(0, root.progress); height: 5; radius: 3; color: root.accent
            Behavior on width { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
          }
        }
      }

      Column {
        id: notificationContent
        x: 24; y: 20; width: window.expandedWidth - 48; spacing: 12
        opacity: root.expanded && root.opened && root.notification ? 1 : 0
        visible: opacity > 0
        enabled: root.opened && root.notification
        Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
        Row {
          width: parent.width - 60; height: 28; spacing: 10
          Rectangle {
            width: 28; height: 28; radius: 9
            color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.14)
            Label { anchors.centerIn: parent; text: root.icon; color: root.accent; font.pixelSize: 17 }
          }
          Label {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 38; text: root.appName || strings.t("notification")
            font.pixelSize: 11; font.bold: true; color: "#cbd0db"; elide: Text.ElideRight
          }
        }
        Label {
          id: notificationTitle
          width: parent.width; text: root.message
          font.pixelSize: 14; font.bold: true; lineHeight: 1.18
          wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
        }
        Label {
          id: notificationBody
          visible: !!root.detail
          width: parent.width; text: root.detail
          font.pixelSize: 12; lineHeight: 1.35; color: "#c5c9d3"
          wrapMode: Text.Wrap; maximumLineCount: 6; elide: Text.ElideRight
        }
        Row {
          width: parent.width; height: 32; spacing: 8
          Action {
            width: parent.width - capsuleClock.width - 56; text: strings.t("openNotification")
            enabled: !!root.notificationKey
            onClicked: root.openNotification()
          }
          Action { width: 92; text: strings.t("dismiss"); onClicked: root.close() }
        }
      }

      Column {
        x: (parent.width - width) / 2; y: 20; width: window.expandedWidth - 44; spacing: 16
        opacity: root.expanded && !root.opened ? 1 : 0
        visible: opacity > 0
        enabled: root.expanded && !root.opened
        Behavior on opacity { NumberAnimation { duration: Style.duration(260); easing.type: Easing.OutCubic } }
        Row {
          width: parent.width - capsuleClock.width - 16; height: 32; spacing: 12
          StatusMark { anchors.verticalCenter: parent.verticalCenter }
          Column {
            width: parent.width - 28; spacing: 3
            Label {
              width: parent.width; text: root.hasMedia ? strings.t(root.playing ? "nowPlaying" : "paused") + (root.mediaWithCodex ? " | Codex · " + root.codexLabel : "") : root.followingCodex ? "Codex · " + root.codexLabel : strings.t("island"); font.bold: true
              elide: Text.ElideRight
              Accessible.role: Accessible.StaticText
              Accessible.name: text
            }
            Label {
              width: parent.width; text: root.hasMedia ? (root.player.identity || root.player.trackArtist || strings.t("media")) : root.followingCodex ? (root.codex.title || strings.t("codexSession")) : root.now.toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), "dddd, d MMMM")
              font.pixelSize: 10; color: "#aaaab3"; elide: Text.ElideRight
            }
          }
        }
        Row {
          width: parent.width; spacing: 14
          Rectangle {
            width: 48; height: 48; radius: 12; color: "#222226"; clip: true
            Image {
              anchors.fill: parent
              source: root.player && /^file:/.test(root.player.trackArtUrl) ? root.player.trackArtUrl : ""
              fillMode: Image.PreserveAspectCrop; asynchronous: true
            }
            Label { anchors.centerIn: parent; text: "󰝚"; color: root.accent; visible: !root.player || !/^file:/.test(root.player.trackArtUrl); font.pixelSize: 24 }
          }
          Column {
            width: parent.width - 62; spacing: 6
            Label { width: parent.width; text: root.hasMedia ? root.player.trackTitle : strings.t("ready"); font.bold: true; elide: Text.ElideRight }
            Label { width: parent.width; text: root.hasMedia ? root.player.trackArtist : root.now.toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), "dddd, d MMMM"); color: "#aaaab3"; elide: Text.ElideRight }
          }
        }
        Column {
          visible: root.hasMedia
          width: parent.width; height: 44; spacing: 4
          Label {
            width: parent.width; font.pixelSize: 12; font.bold: true
            text: root.lyricLine || strings.t(root.lyricStatus === "loading" ? "lyricsLoading" : root.lyricStatus === "ready" ? "lyricsIntro" : "lyricsUnavailable")
            maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight
          }
          Label { text: "LRCLIB"; font.pixelSize: 9; color: "#b9bfcb"; visible: root.lyricStatus === "ready" }
        }
        Row {
          visible: root.hasMedia
          anchors.horizontalCenter: parent.horizontalCenter; spacing: 30
          Control { text: "󰒮"; accessibleName: strings.t("previous"); enabled: !!root.player && root.player.canGoPrevious; onClicked: root.player.previous() }
          Control { text: root.playing ? "󰏤" : "󰐊"; accessibleName: strings.t(root.playing ? "pause" : "play"); enabled: !!root.player && root.player.canTogglePlaying; onClicked: root.player.togglePlaying() }
          Control { text: "󰒭"; accessibleName: strings.t("next"); enabled: !!root.player && root.player.canGoNext; onClicked: root.player.next() }
        }
        Item {
          width: parent.width; height: 32
          Label {
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            color: "#b9bfcb"; font.pixelSize: 11
            text: root.hasMedia && !root.playing && root.followingCodex ? "Codex · " + root.codexLabel : root.battery && root.battery.isPresent
              ? (UPower.onBattery ? "󰁹  " : "󰂄  ") + Commons.I18n.formatNumber(Math.round(root.battery.percentage * 100)) + "%"
              : strings.t("island")
          }
          Row {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 8
            Action { width: 76; height: 28; text: strings.t(root.pinned ? "unpin" : "pin"); onClicked: root.pinned = !root.pinned }
            StyleSwitch { onClicked: root.setStyle(root.notch ? "island" : "notch") }
          }
        }
      }
    }
  }
  component Label: Text {
    textFormat: Text.PlainText
    color: "#f5f5f7"
    font.family: Style.font.family
    font.pixelSize: 12
  }
  component StatusMark: Item {
    width: 23; height: 16
    readonly property bool busy: root.hasMedia ? root.playing : root.followingCodex && root.codex.phase === "working"
    Rectangle {
      anchors.centerIn: parent; width: 7; height: 7; radius: 4
      color: root.accent; visible: !parent.busy
    }
    Row {
      anchors.centerIn: parent; spacing: 2; visible: parent.busy
      Repeater {
        model: 5
        Rectangle {
          id: activityBar
          required property int index
          width: 3; height: [6, 12, 8, 12, 6][index]; radius: 1.5; color: root.accent
          antialiasing: true
          anchors.verticalCenter: parent.verticalCenter
          SequentialAnimation on height {
            running: activityBar.visible && root.playing && Style.duration(240) > 0
            loops: Animation.Infinite
            onRunningChanged: if (!running) activityBar.height = [6, 12, 8, 12, 6][activityBar.index]
            NumberAnimation { to: 4; duration: Style.duration(700 + activityBar.index * 90); easing.type: Easing.InOutSine }
            NumberAnimation { to: 16; duration: Style.duration(700 + activityBar.index * 90); easing.type: Easing.InOutSine }
          }
        }
      }
    }
  }
  component Action: Rectangle {
    property string text: ""
    signal clicked()
    width: 120; height: 32; radius: 12
    color: actionPointer.containsMouse ? "#35ffffff" : "#15ffffff"
    opacity: enabled ? 1 : 0.35
    border.width: 1; border.color: "#20ffffff"
    activeFocusOnTab: root.keyboardMode && enabled
    Keys.onReturnPressed: clicked()
    Keys.onSpacePressed: clicked()
    Rectangle { anchors.fill: parent; radius: parent.radius; color: "transparent"; border.width: parent.activeFocus ? 2 : 0; border.color: "#f5f5f7" }
    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.onPressAction: clicked()
    Label { anchors.centerIn: parent; text: parent.text; font.pixelSize: 11 }
    MouseArea {
      id: actionPointer; anchors.fill: parent; hoverEnabled: true
      cursorShape: Qt.PointingHandCursor; onClicked: parent.clicked()
    }
    Behavior on color { ColorAnimation { duration: Style.duration(120) } }
  }
  component Control: Rectangle {
    property string text: ""
    property string accessibleName: ""
    signal clicked()
    width: 42; height: 32; radius: 16
    color: pointer.containsMouse && enabled ? "#303035" : "#19191c"
    opacity: enabled ? 1 : 0.3
    activeFocusOnTab: root.keyboardMode && enabled
    Accessible.role: Accessible.Button
    Accessible.name: accessibleName
    Accessible.onPressAction: if (enabled) clicked()
    Keys.onReturnPressed: clicked()
    Keys.onSpacePressed: clicked()
    border.width: activeFocus ? 2 : 0; border.color: "#f5f5f7"
    Label { anchors.centerIn: parent; text: parent.text; font.pixelSize: 20 }
    MouseArea { id: pointer; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: parent.clicked() }
  }
  component StyleSwitch: Rectangle {
    signal clicked()
    width: 32; height: 28; radius: 10
    color: pointer.containsMouse ? "#303035" : "#19191c"
    activeFocusOnTab: root.keyboardMode
    Keys.onReturnPressed: clicked()
    Keys.onSpacePressed: clicked()
    border.width: activeFocus ? 2 : 0; border.color: "#f5f5f7"
    Accessible.role: Accessible.Button
    Accessible.name: strings.t(root.notch ? "switchIsland" : "switchNotch")
    Accessible.onPressAction: clicked()
    // A small screen previews the other style: click to switch to it.
    Rectangle {
      anchors.centerIn: parent
      width: 22; height: 16; radius: 3
      color: "transparent"; border.width: 1; border.color: "#aaaab3"
      Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.notch ? 4 : 0
        width: 10; height: 4; radius: root.notch ? 2 : 1
        topLeftRadius: root.notch ? 2 : 0
        topRightRadius: topLeftRadius
        color: root.accent
      }
    }
    MouseArea { id: pointer; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: parent.clicked() }
  }
}
