import QtQuick

// Animate only scene-graph items. The Wayland surface and content layout keep
// their own stable dimensions throughout expansion, reversal and tab switches.
Rectangle {
  id: surface
  property bool expanded: false
  property bool motion: true
  property bool hoverExpansion: false
  property bool attached: false
  property real compactX: 0
  property real compactWidth: 280
  property real compactHeight: 44
  property real expandedX: 0
  property real expandedWidth: 450
  property real expandedHeight: 420
  property real morph: expanded ? 1 : 0
  readonly property real amount: Math.max(0, Math.min(1, morph))
  property real drawnWidth: expandedWidth
  property real drawnHeight: expandedHeight
  Behavior on morph { enabled: surface.motion; SpringAnimation { spring: surface.hoverExpansion ? 2.5 : 4.5; damping: 0.32; epsilon: 0.005 } }
  Behavior on drawnWidth { enabled: surface.motion && surface.expanded; SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.25 } }
  Behavior on drawnHeight { enabled: surface.motion && surface.expanded; SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.25 } }
  x: compactX + (expandedX - compactX) * amount
  width: compactWidth + (drawnWidth - compactWidth) * amount
  height: compactHeight + (drawnHeight - compactHeight) * amount
  radius: compactHeight / 2 + (22 - compactHeight / 2) * amount
  topLeftRadius: attached ? 0 : radius
  topRightRadius: topLeftRadius
  visible: expanded || morph > 0.001
  clip: true
}
