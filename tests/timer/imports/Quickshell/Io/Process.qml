// Test stub replacing Quickshell.Io.Process so tests can inspect commands and drive exit signals.
import QtQuick
QtObject {
  objectName: "testProcess"
  property var command: []
  property bool running: false
  property QtObject stdout
  property QtObject stderr
  signal exited(int exitCode, int exitStatus)
}
