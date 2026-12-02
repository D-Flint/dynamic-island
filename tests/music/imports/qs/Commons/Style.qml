// Test stub replacing qs.Commons.Style with configurable reduced-motion timing.
pragma Singleton
import QtQuick
QtObject {
  // Test-only shell typography. Production imports the actual Omarchy singleton.
  readonly property QtObject font: QtObject { readonly property string family: "sans-serif" }
  property bool reducedMotion: false
  function duration(ms) { return reducedMotion ? 0 : ms }
}
