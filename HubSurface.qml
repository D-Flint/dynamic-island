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
  // Retire the shell at its compact endpoint, including residual spring rebound.
  property bool collapseComplete: true
  readonly property real amount: !motion ? (expanded ? 1 : 0) : !expanded && collapseComplete ? 0 : Math.max(0, Math.min(1, morph))
  property var collapseGeometry: null
  property var openingGeometry: null
  function prepareCollapse() {
    const progress = Math.max(0.001, amount)
    collapseGeometry = {compactX: compactX, compactWidth: compactWidth,
      expandedX: compactX + (x - compactX) / progress,
      width: compactWidth + (width - compactWidth) / progress,
      height: compactHeight + (height - compactHeight) / progress}
    openingGeometry = null
  }
  onExpandedChanged: {
    if (expanded) {
      openingGeometry = collapseGeometry && !collapseComplete ?
        {x: x, width: width, height: height, amount: amount} : null
      collapseComplete = false
      collapseGeometry = null
    }
    else if (morph <= 0.001) collapseComplete = true
  }
  onMorphChanged: if (!expanded && morph <= 0.001) collapseComplete = true
  readonly property var closingGeometry: collapseGeometry
  property real drawnWidth: expandedWidth
  property real drawnHeight: expandedHeight
  Behavior on morph { enabled: surface.motion; SpringAnimation { spring: surface.hoverExpansion ? 2.5 : 4.5; damping: 0.32; epsilon: 0.005 } }
  Behavior on drawnWidth { enabled: surface.motion && surface.expanded; SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.25 } }
  Behavior on drawnHeight { enabled: surface.motion && surface.expanded; SpringAnimation { spring: 4.5; damping: 0.32; epsilon: 0.25 } }
  // Behaviors already in flight can outlive enabled=false; presentation must
  // nevertheless land immediately when reduced motion is requested.
  onMotionChanged: if (!motion) openingGeometry = null
  readonly property real fromX: closingGeometry ? closingGeometry.compactX : compactX
  readonly property real fromWidth: closingGeometry ? closingGeometry.compactWidth : compactWidth
  readonly property real openingAmount: openingGeometry ? Math.max(0, Math.min(1,
    (amount - openingGeometry.amount) / Math.max(0.001, 1 - openingGeometry.amount))) : 0
  x: openingGeometry && expanded ? openingGeometry.x + (expandedX - openingGeometry.x) * openingAmount :
    fromX + ((closingGeometry ? closingGeometry.expandedX : expandedX) - fromX) * amount
  width: openingGeometry && expanded ? openingGeometry.width + (drawnWidth - openingGeometry.width) * openingAmount :
    fromWidth + ((closingGeometry ? closingGeometry.width : !motion ? expandedWidth : drawnWidth) - fromWidth) * amount
  height: openingGeometry && expanded ? openingGeometry.height + (drawnHeight - openingGeometry.height) * openingAmount :
    compactHeight + ((closingGeometry ? closingGeometry.height : !motion ? expandedHeight : drawnHeight) - compactHeight) * amount
  radius: compactHeight / 2 + (22 - compactHeight / 2) * amount
  topLeftRadius: attached ? 0 : radius
  topRightRadius: topLeftRadius
  opacity: amount
  visible: expanded || amount > 0
  clip: true
}
