// Test stub replacing Quickshell.Io.FileView with in-memory text storage and signal hooks.
import QtQuick
QtObject {
  objectName: "testFile"
  property string path
  property bool atomicWrites
  property bool printErrors
  property bool watchChanges: false
  property string content: ""
  signal saveFailed()
  signal saved()
  signal loaded()
  signal loadFailed()
  signal fileChanged()
  function text() { return content }
  function setText(value) { content = value; saved() }
  // Simulate reloading updated disk content for watchChanges tests.
  function reload() { loaded() }
  // Emit loadFailed on startup by default so tests start from clean defaults until seeded.
  Component.onCompleted: loadFailed()
}
