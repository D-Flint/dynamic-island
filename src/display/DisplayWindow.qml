import QtQuick
import Quickshell

// PanelWindow base for Dynamic Island windows that safely restores visibility
// bindings after a Wayland output is removed or reassigned.
PanelWindow {
  id: displayWindow
  // ---- Output screen & visibility state ----
  property bool requestedVisible: true
  property var outputScreen: null
  screen: outputScreen

  // The native screen property can consult window visibility during remapping.
  // Bind visibility to the requested output, which is independent of the window.
  visible: requestedVisible && !!outputScreen

  // ---- Output remapping recovery ----
  Connections {
    target: displayWindow
    // A removed output can close the surface after the fallback is selected.
    function onClosed() { remap.restart() }
    function onScreenChanged() { remap.restart() }
  }
  Timer {
    id: remap
    interval: 100
    onTriggered: displayWindow.visible = Qt.binding(function() {
      return displayWindow.requestedVisible && !!displayWindow.outputScreen
    })
  }
}
