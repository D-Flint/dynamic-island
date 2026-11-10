import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons

// Presentation only. This sample never creates TimerState, writes timer data,
// sends a notification, or performs timer lifecycle operations.
PanelWindow {
  id: board
  implicitWidth: 500; implicitHeight: 540
  anchors.top: true; anchors.right: true
  margins.top: 42; margins.right: 28
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "dynamic-island-timer-design"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  color: "#101114"
  QtObject {
    id: sample
    property bool active: true
    property bool paused: true
    property bool ready: true
    property bool storageFailed: false
    property string phase: "paused"
    property string label: "Focus session"
    property string displayTime: "18:42"
    property string endTime: ""
    property int minutes: 25
    property real fraction: 0.748
    function pause() {}
    function resume() {}
    function cancel() {}
    function start() { return false }
    function setMinutes(value) {}
    function setLabel(value) {}
  }
  QtObject {
    id: previewHub
    property var timerState: sample
    property color ink: "#f3f6fb"
    property color mutedInk: "#A1A1AA"
    property color accent: "#6EE7B7"
    function tr(key) { return strings.t(key) }
    function revealFocus(item) {}
    function openCategory(name) {}
  }
  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }
  Column {
    x: 24; y: 20; width: parent.width - 48; spacing: 18
    Text {
      width: parent.width; text: "Design sample · paused timer\nIllustrative values. No timer is running."
      textFormat: Text.PlainText; color: "#A1A1AA"; font.family: Style.font.family; font.pixelSize: 12
    }
    Rectangle {
      width: 260; height: 58; radius: 29; color: "#08090B"; border.width: 1; border.color: "#28d8dfef"
      TimerCompact { hub: previewHub; anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 10 }
    }
    Rectangle {
      width: 420; height: timerView.implicitHeight + 32; radius: 22; color: "#08090B"; border.width: 1; border.color: "#42dbe3f3"
      TimerView { id: timerView; hub: previewHub; x: 16; y: 16; width: parent.width - 32 }
    }
  }
  MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
}
