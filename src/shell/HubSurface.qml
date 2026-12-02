import QtQuick
import qs.Commons

// Morphing surface container for the expanded Dynamic Island hub.
// Animate only scene-graph items. The Wayland surface and content layout keep
// their own stable dimensions throughout expansion, reversal and tab switches.
Rectangle {
  id: surface
  // State inputs, compact/expanded target geometry, and mid-flight reversal tracking.
  property bool expanded: false
  property bool motion: true
  property bool attached: false
  property real compactX: 0
  property real compactWidth: 280
  property real compactHeight: 44
  property real expandedX: 0
  property real expandedWidth: 450
  property real expandedHeight: 420
  property real morph: 0
  readonly property real amount: motion ? morph : (expanded ? 1 : 0)
  property var collapseGeometry: null
  property var openingGeometry: null
  property bool geometryReady: false
  // Interruptible expand/collapse transitions; snapshots mid-flight geometry so reversals stay continuous.
  function moveGeometry(animation, endpoint, animated) {
    animation.stop()
    const current = surface[animation.property]
    if (!animated || current === endpoint) { surface[animation.property] = endpoint; return }
    animation.from = current
    animation.to = endpoint
    animation.start()
  }
  function prepareCollapse() {
    const progress = amount || 1
    collapseGeometry = {compactX: compactX, compactWidth: compactWidth,
      expandedX: compactX + (x - compactX) / progress,
      width: compactWidth + (width - compactWidth) / progress,
      height: compactHeight + (height - compactHeight) / progress}
    openingGeometry = null
  }
  onExpandedChanged: {
    if (expanded) {
      openingGeometry = collapseGeometry && morph > 0 && morph < 1 ?
        {x: x, width: width, height: height, amount: amount} : null
      collapseGeometry = null
    }
    if (!geometryReady) return
    // Use OutCubic and sub-300ms durations so expand/collapse responds immediately without a slow start.
    morphAnimation.duration = Style.duration(expanded ? 260 : 220)
    moveGeometry(morphAnimation, expanded ? 1 : 0, motion)
  }
  // Driven surface properties and OutCubic animations for morph progress and cross-tab size transitions.
  readonly property var closingGeometry: collapseGeometry
  property real drawnWidth: 0
  property real drawnHeight: 0
  NumberAnimation {
    id: morphAnimation
    target: surface; property: "morph"
    easing.type: Easing.OutCubic
  }
  // Keep expanded panel resizes snappy so bounds track view switches without lagging.
  component ResizeAnimation: NumberAnimation {
    duration: Style.duration(220)
    easing.type: Easing.OutCubic
  }
  ResizeAnimation { id: widthAnimation; target: surface; property: "drawnWidth" }
  ResizeAnimation { id: heightAnimation; target: surface; property: "drawnHeight" }
  // Lifecycle and reactive hooks that snap geometry when motion is off or animate dimension changes while open.
  function settleGeometry() {
    openingGeometry = null
    moveGeometry(morphAnimation, expanded ? 1 : 0, false)
    moveGeometry(widthAnimation, expandedWidth, false)
    moveGeometry(heightAnimation, expandedHeight, false)
  }
  Component.onCompleted: { settleGeometry(); geometryReady = true }
  onMotionChanged: if (geometryReady && !motion) settleGeometry()
  onExpandedWidthChanged: if (geometryReady) moveGeometry(widthAnimation, expandedWidth, motion && expanded)
  onExpandedHeightChanged: if (geometryReady) moveGeometry(heightAnimation, expandedHeight, motion && expanded)
  // Interpolated scene-graph geometry, corner rounding (flat top when notch-attached), opacity, and clipping.
  readonly property real fromX: closingGeometry ? closingGeometry.compactX : compactX
  readonly property real fromWidth: closingGeometry ? closingGeometry.compactWidth : compactWidth
  readonly property real openingAmount: openingGeometry ? Math.max(0, Math.min(1,
    (amount - openingGeometry.amount) / (1 - openingGeometry.amount))) : 0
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
