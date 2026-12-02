// Qt Quick test suite for HubSurface morph geometry, easing curves, collapse handoff, and motion interruption.
import QtQuick
import QtTest
import "../.."

TestCase {
  id: test
  name: "SharedSurface"
  when: windowShown
  width: 1120; height: 620
  HubSurface {
    id: card
    compactX: 100; compactWidth: 280
    expandedX: 335; expandedWidth: 450; expandedHeight: 420
  }
  // Reset surface geometry and motion state to baseline compact bounds before each test.
  function init() { card.expandedX = 335; card.compactX = 100; card.compactWidth = 280; card.collapseGeometry = null; card.motion = false; card.expanded = false; card.expandedWidth = 450; card.expandedHeight = 420; wait(20) }
  // Verify reduced-motion mode snaps directly between compact and expanded bounds.
  function test_reducedMotion() {
    card.expanded = true
    compare(card.width, 450); compare(card.height, 420); compare(card.x, 335)
    card.expanded = false
    compare(card.width, 280); compare(card.height, 44)
  }
  // Verify opening morph follows an OutCubic ease without backward jumps.
  // OutCubic starts quickly (responsive open) and stays monotonic through 260ms.
  function test_expansionEasesOutAndStaysMonotonic() {
    card.motion = true; card.expanded = true
    wait(80)
    verify(card.amount > 0.4 && card.amount < 1, "OutCubic expansion should start quickly")
    let previous = card.amount
    for (let frame = 0; frame < 60 && card.amount < 1; frame++) {
      wait(10)
      verify(card.amount >= previous && card.amount <= 1)
      previous = card.amount
    }
    compare(card.amount, 1)
  }
  // Verify toggling expanded mid-animation reverses smoothly from current height without jumping.
  function test_interruptedMorph() {
    card.motion = true; card.expanded = true
    wait(80)
    verify(card.morph > 0 && card.morph < 1)
    const before = card.height
    card.expanded = false
    verify(Math.abs(card.height - before) < 1, "reversal must not jump")
    wait(30)
    card.expanded = true
    tryVerify(() => Math.abs(card.height - 420) < 1, 1000)
    compare(test.width, 1120); compare(test.height, 620)
  }
  // Verify prepareCollapse handoff fades opacity monotonically with amount until hidden and reset.
  function test_collapseHandoff() {
    card.expanded = true; card.motion = true
    card.prepareCollapse(); card.expanded = false
    wait(80)
    // OutCubic drops rapidly in the first third of the 220ms collapse while staying monotonic.
    verify(card.amount > 0 && card.amount < 0.6, "OutCubic collapse should respond quickly")
    let previousOpacity = card.opacity
    for (let frame = 0; frame < 150 && card.amount > 0; frame++) {
      wait(10)
      verify(card.opacity <= previousOpacity + 0.001, "collapse handoff must not flash brighter")
      compare(card.opacity, card.amount)
      previousOpacity = card.opacity
    }
    compare(card.visible, false); compare(card.amount, 0); compare(card.opacity, 0)
    compare(card.width, 280); compare(card.x, 100)
  }
  // Verify an in-progress collapse ignores subsequent target bound changes.
  function test_collapseRetainsGeometry() {
    card.expanded = true; card.motion = true
    const beforeX = card.x, beforeWidth = card.width, beforeHeight = card.height
    card.prepareCollapse(); card.expanded = false
    // close() may change the requested content bounds.
    card.expandedX = 600
    card.expandedWidth = 320; card.expandedHeight = 200
    verify(Math.abs(card.x - beforeX) < 1, "retargeting content must not move the collapsing panel")
    verify(Math.abs(card.width - beforeWidth) < 1)
    verify(Math.abs(card.height - beforeHeight) < 1)
    tryVerify(() => !card.visible, 1500)
  }
  // Verify reopening mid-collapse preserves current height and finishes expanding smoothly.
  function test_partialCollapseReopens() {
    card.motion = true; card.expanded = true
    wait(80)
    const before = card.height
    card.prepareCollapse(); card.expanded = false
    verify(Math.abs(card.height - before) < 1)
    wait(30)
    const during = card.height
    card.expanded = true
    verify(Math.abs(card.height - during) < 1, "reopening must preserve current geometry")
    tryVerify(() => Math.abs(card.height - 420) < 1, 1500)
  }
  // Verify reopening a collapse whose target bounds changed starts from current geometry and reaches new bounds.
  function test_reopenRetargetedCollapse() {
    card.expanded = true; card.motion = true
    card.prepareCollapse(); card.expanded = false
    card.expandedX = 600; card.expandedWidth = 320; card.expandedHeight = 200
    wait(30)
    const beforeX = card.x, beforeWidth = card.width, beforeHeight = card.height
    card.expanded = true
    verify(Math.abs(card.x - beforeX) < 1)
    verify(Math.abs(card.width - beforeWidth) < 1)
    verify(Math.abs(card.height - beforeHeight) < 1)
    tryVerify(() => Math.abs(card.width - 320) < 1 && Math.abs(card.x - 600) < 1, 1500)
  }
  // Verify reopening near morph = 1 still animates to updated expandedWidth without snapping prematurely.
  function test_reopenNearExpandedEndpoint() {
    card.expanded = true; card.motion = true
    card.prepareCollapse(); card.expanded = false
    card.morph = 0.9995
    card.expandedWidth = 320
    const before = card.width
    card.expanded = true
    verify(Math.abs(card.width - before) < 1)
    tryCompare(card, "width", 320)
  }
  // Verify disabling motion mid-collapse immediately snaps the panel to compact geometry.
  function test_disableMotionDuringCollapse() {
    card.expanded = true; card.motion = true
    card.prepareCollapse(); card.expanded = false
    wait(30); card.motion = false
    compare(card.amount, 0)
    compare(card.width, 280); compare(card.x, 100)
  }
  // Verify disabling motion settles an in-flight resize and keeps it settled when motion is re-enabled.
  function test_briefMotionOverrideSettlesAnInFlightResize() {
    card.expanded = true; card.motion = true
    card.expandedWidth = 520
    wait(40)
    verify(card.width < 520)
    card.motion = false
    compare(card.width, 520)
    card.motion = true
    compare(card.width, 520)
    wait(30)
    compare(card.width, 520)
  }
  // Verify retargeting expandedWidth mid-expansion smoothly redirects without jumping.
  function test_categoryRetarget() {
    card.expanded = true; card.motion = true
    card.expandedWidth = 500; card.expandedHeight = 500
    wait(60)
    verify(card.width > 450 && card.width < 501)
    const before = card.width
    card.expandedWidth = 420
    verify(Math.abs(card.width - before) < 1)
    tryVerify(() => Math.abs(card.width - 420) < 1, 1000)
  }
}
