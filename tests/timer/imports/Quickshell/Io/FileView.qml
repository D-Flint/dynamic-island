import QtQuick
QtObject {
  objectName: "testFile"
  property string path
  property bool atomicWrites
  property bool printErrors
  property string content: ""
  signal saveFailed()
  signal saved()
  signal loaded()
  signal loadFailed()
  function text() { return content }
  function setText(value) { content = value; saved() }
  Component.onCompleted: loadFailed()
}
