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
  function init() { card.motion = false; card.expanded = false; card.hoverExpansion = false; card.expandedWidth = 450; card.expandedHeight = 420; wait(20) }
  function test_reducedMotion() {
    card.expanded = true
    compare(card.width, 450); compare(card.height, 420); compare(card.x, 335)
    card.expanded = false
    compare(card.width, 280); compare(card.height, 44)
  }
  function test_hoverExpansion() {
    card.hoverExpansion = true; card.motion = true; card.expanded = true
    wait(80)
    verify(card.morph > 0 && card.morph < 1)
    const before = card.morph
    card.expanded = false
    verify(Math.abs(card.morph - before) < 0.01, "hover reversal must not jump")
    tryVerify(() => card.morph < 0.01, 1500)
  }
  function test_interruptedSpring() {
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
