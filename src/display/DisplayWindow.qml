import QtQuick
import Quickshell

// A removed Wayland output can close the surface after screen has already
// changed to its fallback. Reapply visibility after those events settle.
PanelWindow {
  id: displayWindow
  property bool requestedVisible: true
  visible: requestedVisible && !!screen

  Connections {
    target: displayWindow
    function onClosed() { remap.restart() }
    function onScreenChanged() { remap.restart() }
  }
  Timer {
    id: remap
    interval: 100
    onTriggered: displayWindow.visible = Qt.binding(function() {
      return displayWindow.requestedVisible && !!displayWindow.screen
    })
  }
}
