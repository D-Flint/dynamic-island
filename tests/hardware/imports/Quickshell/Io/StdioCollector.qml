// Test stub replacing Quickshell.Io.StdioCollector to hold mocked stdout/stderr text for hardware tests.
import QtQuick

QtObject {
  // The hardware fixture injects the helper's JSON reply here.
  property string text: ""
}
