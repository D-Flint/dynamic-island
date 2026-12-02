// Test stub replacing Quickshell.Io.Process so hardware tests can drive command readbacks synchronously.
import QtQuick

QtObject {
  // Replies are driven by the test so it can interleave input and ASUS readback.
  objectName: "testHardwareProcess"
  property var command: []
  property bool running: false
  property QtObject stdout
  property QtObject stderr
  signal exited(int exitCode, int exitStatus)
}
