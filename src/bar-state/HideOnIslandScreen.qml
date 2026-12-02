// Hides a status-bar widget whenever it sits on the same screen as an active Dynamic Island.
import QtQuick
import Quickshell

Binding {
  // Target bar widget and the window it is currently attached to.
  required property Item widget
  readonly property var widgetWindow: widget ? widget.QsWindow.window : null

  // Force widget.visible to false while its screen matches the active island screen.
  target: widget
  property: "visible"
  value: false
  when: !!widgetWindow && !!widgetWindow.screen && IslandBarState.screenName === widgetWindow.screen.name
}
