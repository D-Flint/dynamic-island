import QtQuick
import qs.Commons

Rectangle {
  id: button
  required property var hub
  property string text: ""
  property string accessibleName: text
  property bool selected: false
  property bool checkable: false
  property bool primary: false
  property bool outlined: false
  property bool instantActivation: false
  // A clipped carousel button can stay in the tab order while its pointer area is offscreen.
  property alias pointerEnabled: pointer.enabled
  property int textSize: 12
  property color accent: hub.accent
  signal clicked()
  implicitWidth: Math.max(34, caption.implicitWidth + 22)
  implicitHeight: 32
  radius: 10
  // Ordinary buttons stay flat at rest. Paired tabs can opt into a resting outline.
  color: "transparent"
  border.width: outlined || selected || primary || activeFocus || pointer.containsMouse ? 1 : 0
  border.color: activeFocus ? hub.ink : selected || primary ? accent : pointer.containsMouse ? "#8a8a8a" : "#777777"
  opacity: enabled ? 1 : 0.35
  activeFocusOnTab: true
  onActiveFocusChanged: if (activeFocus && typeof hub.revealFocus === "function") hub.revealFocus(this)
  Accessible.role: Accessible.Button
  Accessible.name: accessibleName
  Accessible.checkable: checkable
  Accessible.checked: checkable && selected
  function activate() {
    if (!enabled) return
    if (instantActivation) hub.withoutPanelMotion(() => clicked())
    else clicked()
  }
  Accessible.onPressAction: activate()
  Keys.onReturnPressed: activate()
  Keys.onSpacePressed: activate()
  Text {
    id: caption
    anchors.centerIn: parent
    // Fit the caption to its button so long preset names can elide at the viewport edge.
    width: Math.min(implicitWidth, parent.width - 12)
    text: button.text
    textFormat: Text.PlainText
    font.family: Style.font.family
    font.pixelSize: button.textSize
    font.bold: button.primary || button.selected
    color: button.hub.ink
    // Keep press scale subtle so pointer feedback feels crisp rather than exaggerated.
    scale: pointer.pressed && button.hub.motionEnabled ? 0.96 : 1
    Behavior on scale { NumberAnimation { duration: button.hub.motionEnabled ? Style.duration(100) : 0; easing.type: Easing.OutCubic } }
    elide: Text.ElideRight
  }
  MouseArea {
    id: pointer
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: button.clicked()
  }
}
