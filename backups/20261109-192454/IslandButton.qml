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
  property color accent: hub.accent
  signal clicked()
  implicitWidth: Math.max(34, caption.implicitWidth + 22)
  implicitHeight: 32
  radius: 10
  color: primary ? accent : pointer.containsMouse ? "#1B1C23" : selected ? "#25262E" : "transparent"
  border.width: activeFocus || selected ? 1 : 0
  border.color: activeFocus ? hub.ink : accent
  opacity: enabled ? 1 : 0.35
  activeFocusOnTab: enabled && visible
  onActiveFocusChanged: if (activeFocus && typeof hub.revealFocus === "function") hub.revealFocus(this)
  Accessible.role: Accessible.Button
  Accessible.name: accessibleName
  Accessible.checkable: checkable
  Accessible.checked: checkable && selected
  Accessible.onPressAction: if (enabled) clicked()
  Keys.onReturnPressed: if (enabled) clicked()
  Keys.onSpacePressed: if (enabled) clicked()
  Text {
    id: caption
    anchors.centerIn: parent
    width: Math.min(implicitWidth, parent.width - 12)
    text: button.text
    textFormat: Text.PlainText
    font.family: Style.font.family
    font.pixelSize: 12
    font.bold: button.primary || button.selected
    color: button.primary ? "#08090B" : button.hub.ink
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
