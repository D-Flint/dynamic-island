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
  property var shell: null
  readonly property var players: Mpris.players.values
  readonly property var player: {
    for (var i = 0; i < players.length; i++) if (players[i].isPlaying) return players[i]
    return players.length ? players[0] : null
  }
  readonly property bool hasMedia: !!player && !!(player.trackTitle || player.trackArtist)
  readonly property bool playing: !!player && player.isPlaying
  property date now: new Date()
  property bool hovered: false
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
      progress = s.hasProgress ? s.value / s.maxValue : -1
      duration = s.duration
      opened = true
      if (duration > 0) hideTimer.restart(); else hideTimer.stop()
    } catch (e) { console.warn("Dynamic Island: invalid payload") }
  }
  function close() { opened = false; pinned = false; hideTimer.stop() }
  Timer { id: hideTimer; interval: root.duration; onTriggered: root.opened = false }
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
    function expand(): string { root.pinned = true; return "ok" }
    function collapse(): string { root.close(); return "ok" }
    function setStyle(name: string): string { return root.setStyle(name) ? "ok" : "invalid style or preferences not ready" }
    function toggleStyle(): string { return root.setStyle(root.notch ? "island" : "notch") ? root.appearance : "preferences not ready" }
    function state(): string {
      return JSON.stringify({expanded: root.expanded, event: root.opened, media: root.hasMedia,
        playing: root.playing, title: root.player ? root.player.trackTitle : "",
        message: root.message, width: card.width, height: card.height,
        surfaceWidth: window.width, surfaceHeight: window.height, style: root.appearance,
        cardY: card.y, topRadius: card.topLeftRadius, codex: root.codex})
    }
  }

  PanelWindow {
    id: window
    anchors.top: true
    // Never resize the Wayland surface during motion. A resize round-trip
    // also starts Hyprland's layer animation, fighting our QML animation.
    readonly property real expandedWidth: Math.min(380, screen ? screen.width - 32 : 380)
    implicitWidth: expandedWidth + 16
    implicitHeight: Style.bar.sizeHorizontal + 276
    margins.top: 0
    color: "transparent"
    surfaceFormat.opaque: false
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "dynamic-island"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region { item: card }

    Rectangle {
      id: card
      anchors.horizontalCenter: parent.horizontalCenter
      y: root.notch ? 0 : Style.bar.sizeHorizontal + 12
      width: root.expanded ? window.expandedWidth : root.followingCodex ? (root.notch ? 280 : 260) : root.notch ? 250 : root.hasMedia ? 236 : 156
      height: root.expanded ? (root.opened ? (root.detail ? 110 : 86) : root.followingCodex && root.hasMedia ? 252 : 204) : 38
      radius: root.expanded ? 28 : root.notch ? 16 : 19
      topLeftRadius: root.notch ? 0 : radius
      topRightRadius: topLeftRadius
      // Dark glass; compositor blur is scoped to the nontransparent card.
      color: "#b8080809"
      border.width: root.notch ? 0 : 1
      border.color: "#33ffffff"
      clip: true
      Behavior on width { NumberAnimation { duration: Style.duration(root.expanded ? 450 : 350); easing.type: Easing.OutCubic } }
      Behavior on height { NumberAnimation { duration: Style.duration(root.expanded ? 450 : 350); easing.type: Easing.OutCubic } }
      Behavior on radius { NumberAnimation { duration: Style.duration(root.expanded ? 450 : 350); easing.type: Easing.OutCubic } }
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
        onClicked: { if (root.opened) root.close(); else root.pinned = !root.pinned }
      }

      Row {
        anchors.centerIn: parent
        spacing: 12
        opacity: root.expanded ? 0 : 1
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
        Rectangle {
          width: 7; height: 7; radius: 4; color: root.accent
          anchors.verticalCenter: parent.verticalCenter
        }
        Label {
          width: root.followingCodex ? 190 : root.hasMedia ? 150 : implicitWidth
          text: root.followingCodex ? "Codex · " + root.codexLabel : root.hasMedia ? root.player.trackTitle : Qt.formatTime(root.now, "HH:mm", Qt.locale(Commons.I18n.formatLocale))
          font.pixelSize: 12; font.bold: true
          elide: Text.ElideRight
        }
        Label { visible: root.hasMedia && !root.followingCodex; text: root.playing ? "󰎈" : "󰏤"; color: root.accent }
      }

      Column {
        x: (parent.width - width) / 2; y: 19; width: window.expandedWidth - 44; spacing: 12
        opacity: root.expanded && root.opened ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Style.duration(260); easing.type: Easing.OutCubic } }
        Row {
          spacing: 12; width: parent.width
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
        x: (parent.width - width) / 2; y: 20; width: window.expandedWidth - 44; spacing: 16
        opacity: root.expanded && !root.opened ? 1 : 0
        visible: opacity > 0
        enabled: root.expanded && !root.opened
        Behavior on opacity { NumberAnimation { duration: Style.duration(260); easing.type: Easing.OutCubic } }
        Row {
          visible: root.followingCodex
          width: parent.width; height: 32; spacing: 12
          Rectangle {
            width: 7; height: 7; radius: 4; color: root.accent
            anchors.verticalCenter: parent.verticalCenter
          }
          Column {
            width: parent.width - 19; spacing: 3
            Label {
              width: parent.width; text: "Codex · " + root.codexLabel; font.bold: true
              elide: Text.ElideRight
              Accessible.role: Accessible.StaticText
              Accessible.name: text
            }
            Label {
              width: parent.width; text: root.codex.title || strings.t("codexSession")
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
            Label { width: parent.width; text: root.hasMedia ? root.player.trackArtist : Qt.formatDate(root.now, "dddd, d MMMM", Qt.locale(Commons.I18n.formatLocale)); color: "#aaaab3"; elide: Text.ElideRight }
          }
        }
        Row {
          visible: root.hasMedia || !root.followingCodex
          anchors.horizontalCenter: parent.horizontalCenter; spacing: 30
          Control { text: "󰒮"; enabled: !!root.player && root.player.canGoPrevious; onClicked: root.player.previous() }
          Control { text: root.playing ? "󰏤" : "󰐊"; enabled: !!root.player && root.player.canTogglePlaying; onClicked: root.player.togglePlaying() }
          Control { text: "󰒭"; enabled: !!root.player && root.player.canGoNext; onClicked: root.player.next() }
        }
        Label {
          anchors.horizontalCenter: parent.horizontalCenter; color: "#aaaab3"; font.pixelSize: 10
          text: root.battery && root.battery.isPresent
            ? (UPower.onBattery ? "󰁹  " : "󰂄  ") + Commons.I18n.formatNumber(Math.round(root.battery.percentage * 100)) + "%"
            : strings.t("island")
        }
        StyleSwitch {
          anchors.horizontalCenter: parent.horizontalCenter
          onClicked: root.setStyle(root.notch ? "island" : "notch")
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
  component Control: Rectangle {
    property string text: ""
    signal clicked()
    width: 42; height: 32; radius: 16
    color: pointer.containsMouse && enabled ? "#303035" : "#19191c"
    opacity: enabled ? 1 : 0.3
    Label { anchors.centerIn: parent; text: parent.text; font.pixelSize: 20 }
    MouseArea { id: pointer; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: parent.clicked() }
  }
  component StyleSwitch: Rectangle {
    signal clicked()
    width: 32; height: 28; radius: 10
    color: pointer.containsMouse ? "#303035" : "#19191c"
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
