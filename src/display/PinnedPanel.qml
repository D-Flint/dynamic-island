import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons

// Detached floating overlay window hosting a pinned Music or Agents panel,
// with pointer/keyboard drag and resize, edge docking, and display routing.
DisplayWindow {
  id: floating
  // ---- Inputs, layout bounds, and edit/focus state ----
  required property var hub
  required property string category
  readonly property var prefs: hub.preferences
  readonly property var settings: prefs.panelSettings(category)
  readonly property bool shown: category === "agents" && prefs.islandEnabled && settings.enabled === true
  readonly property color activityAccent: category === "music" ? "#909090" : "#cacaca"
  readonly property var targetScreen: {
    var screens = prefs.connectedScreens
    for (var i = 0; i < screens.length; i++) if (screens[i].name === settings.display) return screens[i]
    // A disconnected panel falls back to a stable display, never follows focus.
    return screens.length ? screens[0] : null
  }
  readonly property real topInset: Style.bar.sizeHorizontal + 88
  readonly property bool stacked: width < 986
  readonly property real minimumWidth: Math.min(360, Math.max(1, width - 16))
  readonly property real minimumHeight: Math.min(280, Math.max(1, height - topInset - 8))
  readonly property real defaultWidth: category === "music" ? 450 : 500
  readonly property real defaultHeight: stacked ? Math.max(minimumHeight, (height - topInset - 24) / 2) : category === "music" ? 420 : 460
  readonly property string dock: ["left", "right"].indexOf(settings.dock) >= 0 ? settings.dock : "free"
  property bool editing: false
  property real draftX: 0
  property real draftY: 0
  property real draftWidth: 450
  property real draftHeight: 420
  property bool displayMenu: false
  property bool keyboardEngaged: false
  readonly property var geometry: ({shown: shown, display: screen ? screen.name : "", dock: dock,
    x: card.x, y: card.y, width: card.width, height: card.height})
  // ---- Geometry clamping, drag/resize transactions, and focus routing ----
  function number(value, fallback) { return typeof value === "number" && isFinite(value) ? value : fallback }
  function bounded(value, low, high) { return Math.max(low, Math.min(Math.max(low, high), value)) }
  function beginEdit() {
    draftX = card.x; draftY = card.y; draftWidth = card.width; draftHeight = card.height
    editing = true
  }
  function commitEdit() {
    prefs.updatePinnedPanel(category, {x: card.x, y: card.y, width: card.width, height: card.height, dock: "free"})
    editing = false
  }
  function dockTo(edge) {
    prefs.updatePinnedPanel(category, {dock: edge, x: card.x, y: card.y, width: card.width, height: card.height})
  }
  function nudge(dx, dy, resize) {
    beginEdit()
    if (resize) { draftWidth += dx; draftHeight += dy }
    else { draftX += dx; draftY += dy }
    commitEdit()
  }
  function focusPanel() { keyboardEngaged = true; Qt.callLater(function() { moveHandle.forceActiveFocus() }) }
  function focusDetail() { content.contentY = 0; Qt.callLater(function() { agentView.focusDetail() }) }
  // Moves the host Flickable so keyboard-focused child controls stay in view.
  function revealFocus(item) {
    if (!shown) return false
    var ancestor = item
    while (ancestor && ancestor !== card) ancestor = ancestor.parent
    if (!ancestor) return false
    Qt.callLater(function() {
      if (!item.activeFocus) return
      var point = item.mapToItem(body, 0, 0)
      if (point.y < content.contentY) content.contentY = Math.max(0, point.y - 4)
      else if (point.y + item.height > content.contentY + content.height)
        content.contentY = Math.max(0, Math.min(content.contentHeight - content.height, point.y + item.height - content.height + 4))
    })
    return true
  }
  // ---- Layer-shell window configuration & click-through mask ----
  outputScreen: targetScreen
  requestedVisible: shown
  anchors.top: true
  anchors.left: true
  implicitWidth: screen ? screen.width : 1120
  implicitHeight: screen ? screen.height : 800
  color: "transparent"
  surfaceFormat.opaque: false
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "dynamic-island"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: keyboardEngaged ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
  mask: Region { item: card }
  onVisibleChanged: if (!visible) { keyboardEngaged = false; displayMenu = false }

  // ---- Floating card surface & bounds ----
  component Caption: Text {
    textFormat: Text.PlainText
    font.family: Style.font.family
    font.pixelSize: 11
    color: floating.hub.ink
    elide: Text.ElideRight
  }
  Rectangle {
    id: card
    width: floating.bounded(floating.editing ? floating.draftWidth : floating.number(floating.settings.width, floating.defaultWidth), floating.minimumWidth, Math.min(640, floating.width - 16))
    height: floating.bounded(floating.editing ? floating.draftHeight : floating.number(floating.settings.height, floating.defaultHeight), floating.minimumHeight, Math.min(700, floating.height - floating.topInset - 8))
    x: floating.editing ? floating.bounded(floating.draftX, 8, floating.width - width - 8) :
      floating.dock === "left" ? 8 : floating.dock === "right" ? floating.width - width - 8 :
      floating.bounded(floating.number(floating.settings.x, floating.stacked ? floating.width - width - 16 : floating.category === "music" ? floating.width - 982 : floating.width - width - 16), 8, floating.width - width - 8)
    y: floating.bounded(floating.editing ? floating.draftY : floating.number(floating.settings.y,
      floating.topInset + (floating.stacked && floating.category === "agents" ? floating.defaultHeight + 16 : 0)), Style.bar.sizeHorizontal + 8, floating.height - height - 8)
    radius: 22
    color: "#f5090909"
    border.width: 1
    border.color: "#35dfdfdf"
    clip: true
    focus: false
    Keys.onEscapePressed: { floating.displayMenu = false; floating.keyboardEngaged = false }
    TapHandler { onPressedChanged: if (pressed) floating.keyboardEngaged = true }

    // ---- Header drag handle & unpin/close actions ----
    Item {
      id: moveHandle
      x: 16; y: 8; width: parent.width - 126; height: 38
      activeFocusOnTab: true
      Accessible.role: Accessible.Button
      Accessible.name: floating.hub.tr("movePinnedPanel").arg(floating.hub.tr(floating.category))
      Accessible.description: floating.hub.tr("movePinnedHelp")
      Rectangle { anchors.fill: parent; color: "transparent"; radius: 8; border.width: parent.activeFocus ? 1 : 0; border.color: floating.activityAccent }
      Caption { anchors.verticalCenter: parent.verticalCenter; text: floating.hub.tr(floating.category); font.pixelSize: 14; font.bold: true; color: floating.activityAccent }
      Caption { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: floating.hub.tr("pinnedPanel"); color: floating.hub.mutedInk; font.pixelSize: 10 }
      Keys.onLeftPressed: floating.nudge(-16, 0, false)
      Keys.onRightPressed: floating.nudge(16, 0, false)
      Keys.onUpPressed: floating.nudge(0, -16, false)
      Keys.onDownPressed: floating.nudge(0, 16, false)
      MouseArea {
        anchors.fill: parent; cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        property point start
        property real startX
        property real startY
        onPressed: function(mouse) {
          floating.keyboardEngaged = true
          floating.beginEdit()
          start = mapToItem(card.parent, mouse.x, mouse.y); startX = card.x; startY = card.y
        }
        onPositionChanged: function(mouse) {
          if (!pressed) return
          var point = mapToItem(card.parent, mouse.x, mouse.y)
          floating.draftX = startX + point.x - start.x; floating.draftY = startY + point.y - start.y
        }
        onReleased: floating.commitEdit()
        onCanceled: floating.commitEdit()
      }
    }
    Row {
      anchors.right: parent.right; anchors.rightMargin: 12; y: 12; spacing: 2
      IslandButton { hub: floating.hub; width: 62; height: 30; text: hub.tr("unpin"); accent: floating.activityAccent; onClicked: hub.unpinCategory(floating.category) }
      IslandButton { hub: floating.hub; width: 28; height: 30; text: "󰅖"; accessibleName: hub.tr("closePinnedPanel"); onClicked: floating.prefs.updatePinnedPanel(floating.category, {enabled: false}) }
    }
    // ---- Edge-docking & display-picker toolbar ----
    Row {
      x: 16; y: 50; width: parent.width - 32; spacing: 4
      IslandButton { hub: floating.hub; width: (parent.width - 12) / 4; height: 28; text: hub.tr("dockLeft"); selected: floating.dock === "left"; accent: floating.activityAccent; onClicked: floating.dockTo("left") }
      IslandButton { hub: floating.hub; width: (parent.width - 12) / 4; height: 28; text: hub.tr("floatPanel"); selected: floating.dock === "free"; accent: floating.activityAccent; onClicked: floating.dockTo("free") }
      IslandButton { hub: floating.hub; width: (parent.width - 12) / 4; height: 28; text: hub.tr("dockRight"); selected: floating.dock === "right"; accent: floating.activityAccent; onClicked: floating.dockTo("right") }
      IslandButton { hub: floating.hub; width: (parent.width - 12) / 4; height: 28; text: hub.tr("display"); selected: floating.displayMenu; accent: floating.activityAccent; onClicked: floating.displayMenu = !floating.displayMenu }
    }
    Rectangle { x: 16; y: 88; width: parent.width - 32; height: 1; color: floating.hub.hairline }
    // ---- Scrollable activity content & per-panel display submenu ----
    Flickable {
      id: content
      x: 16; y: 104; width: parent.width - 32; height: parent.height - y - 32
      contentWidth: width; contentHeight: body.implicitHeight
      boundsBehavior: Flickable.StopAtBounds; clip: true
      Column {
        id: body
        width: content.width; spacing: 12
        MusicView { hub: floating.hub; width: parent.width; visible: floating.category === "music" && !floating.displayMenu }
        AgentView { id: agentView; hub: floating.hub; pinnedPanel: true; availableHeight: Math.max(220, content.height); width: parent.width; visible: floating.category === "agents" && !floating.displayMenu }
        Column {
          width: parent.width; spacing: 8; visible: floating.displayMenu
          Caption { width: parent.width; text: floating.hub.tr("panelDisplay"); font.pixelSize: 15; font.bold: true }
          Caption { width: parent.width; text: floating.settings.display || ""; color: floating.hub.mutedInk }
          Repeater {
            model: floating.prefs.connectedScreens
            delegate: IslandButton {
              required property var modelData
              hub: floating.hub; width: body.width; text: modelData.name; selected: floating.settings.display === modelData.name
              onClicked: { floating.prefs.updatePinnedPanel(floating.category, {display: modelData.name}); floating.displayMenu = false }
            }
          }
        }
      }
    }
    // ---- Footer hint, corner resize handle, and custom scroll thumb ----
    Caption { x: 16; anchors.bottom: parent.bottom; anchors.bottomMargin: 10; width: parent.width - 60; text: floating.hub.tr("pinnedPanelHint"); color: floating.hub.mutedInk; font.pixelSize: 10 }
    Item {
      x: parent.width - 30; y: parent.height - 30; width: 30; height: 30
      activeFocusOnTab: true
      Accessible.role: Accessible.Button
      Accessible.name: floating.hub.tr("resizePinnedPanel")
      Accessible.description: floating.hub.tr("resizePinnedHelp")
      Rectangle { anchors.fill: parent; anchors.margins: 3; radius: 6; color: "transparent"; border.width: parent.activeFocus ? 1 : 0; border.color: floating.activityAccent }
      Canvas { anchors.centerIn: parent; width: 12; height: 12; onPaint: { var ctx = getContext("2d"); ctx.strokeStyle = "#a2a2a2"; ctx.lineWidth = 1; ctx.beginPath(); ctx.moveTo(2, 10); ctx.lineTo(10, 2); ctx.moveTo(7, 10); ctx.lineTo(10, 7); ctx.stroke() } }
      Keys.onLeftPressed: floating.nudge(-16, 0, true)
      Keys.onRightPressed: floating.nudge(16, 0, true)
      Keys.onUpPressed: floating.nudge(0, -16, true)
      Keys.onDownPressed: floating.nudge(0, 16, true)
      MouseArea {
        anchors.fill: parent; cursorShape: Qt.SizeFDiagCursor
        property point start
        property real startWidth
        property real startHeight
        onPressed: function(mouse) { floating.beginEdit(); start = mapToItem(card.parent, mouse.x, mouse.y); startWidth = card.width; startHeight = card.height }
        onPositionChanged: function(mouse) {
          if (!pressed) return
          var point = mapToItem(card.parent, mouse.x, mouse.y)
          floating.draftWidth = startWidth + point.x - start.x; floating.draftHeight = startHeight + point.y - start.y
        }
        onReleased: floating.commitEdit()
        onCanceled: floating.commitEdit()
      }
    }
    Rectangle { anchors.right: content.right; y: content.y + (content.contentHeight > content.height ? (content.height - height) * content.contentY / (content.contentHeight - content.height) : 0); width: 2; height: Math.max(20, content.height * content.height / Math.max(content.height, content.contentHeight)); radius: 1; color: "#60a2a2a2"; visible: content.contentHeight > content.height }
  }
}
