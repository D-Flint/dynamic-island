import QtQuick
import Quickshell

Binding {
  required property Item widget
  readonly property var widgetWindow: widget ? widget.QsWindow.window : null

  target: widget
  property: "visible"
  value: false
  when: !!widgetWindow && !!widgetWindow.screen && IslandBarState.screenName === widgetWindow.screen.name
}
