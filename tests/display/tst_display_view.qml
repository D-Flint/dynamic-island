// Qt Quick test suite for DisplayView arrangement dragging, keyboard nudging, refresh rates, and confirmation states.
import QtQuick
import QtTest
import "../.." as Island

TestCase {
  id: test
  name: "DisplayView"
  visible: true
  when: windowShown
  width: 440
  height: 650

  // Synthetic multi-monitor fixture and hub stub capturing emitted preview/revert actions.
  property var request: null
  property var fixture: [
    {name: "eDP-2", model: "Laptop", enabled: true, internal: true, mirror: "", x: -1000, y: 0, width: 2000, height: 1200, scale: 2, transform: 0, refreshMode: "2000x1200@60.000", refreshModes: ["2000x1200@60.00", "2000x1200@120.00"]},
    {name: "DP-3", model: "Portrait", enabled: true, internal: false, mirror: "", x: 0, y: 0, width: 1920, height: 1080, scale: 1, transform: 1},
    {name: "HDMI-A-1", model: "External", enabled: false, internal: false, mirror: "", x: 1080, y: 0, width: 1920, height: 1080, scale: 1, transform: 0}
  ]

  QtObject {
    id: hub
    property color ink: "white"
    property color accent: "white"
    property color mutedInk: "gray"
    property color hairline: "gray"
    property bool motionEnabled: false
    function tr(key) {
      const templates = {displayTile: "%1 %2 %3", displayRowOn: "%1 %2", displayRowOff: "%1 %2",
        displayPosition: "%1 %2", displayHz: "%1 Hz", displayConfirmCountdown: "%1", displayOverlap: "%1 %2"}
      return templates[key] || key
    }
    function revealFocus(item) {}
  }

  Island.DisplayView {
    id: view
    width: 416
    hub: hub
    status: ({})
    onRequest: (action, fields) => test.request = {action: action, fields: fields}
  }

  // Lookup helper for named child controls inside DisplayView.
  function button(name) {
    const item = findChild(view, name)
    verify(item, name)
    return item
  }

  // Reset display fixture, selection, and staged edits before each test.
  function init() {
    request = null
    view.status = {displays: fixture, generation: "first", pending: null}
    view.selectedName = "eDP-2"
    view.busy = false
    view.edits = {}
    wait(20)
    wait(0)
  }

  // Verify selecting a disabled output and toggling it on stages an enabled edit and shows its arrangement tile.
  function test_select_disabled_and_turn_on() {
    const select = button("displaySelect-HDMI-A-1")
    mouseClick(select, select.width / 2, select.height / 2)
    compare(view.selectedName, "HDMI-A-1")
    const toggle = button("displayToggle")
    mouseClick(toggle, toggle.width / 2, toggle.height / 2)
    compare(view.edits["HDMI-A-1"].enabled, true)
    verify(button("displayTile-HDMI-A-1").visible)
    verify(view.canApply)
  }

  // Verify dragging a display tile snaps cleanly without losing portrait orientation or valid gaps.
  function test_drag_snaps_and_preserves_gaps() {
    const tile = button("displayTile-eDP-2")
    const portrait = button("displayTile-DP-3")
    verify(portrait.height > portrait.width)
    const map = button("displayArrangementMap")
    const point = tile.mapToItem(map, tile.width / 2, tile.height / 2)
    mousePress(map, point.x, point.y)
    mouseMove(map, point.x - 17, point.y + 3)
    mouseRelease(map, point.x - 17, point.y + 3)
    verify(view.edits["eDP-2"].x < -1000)
    compare(view.edits["eDP-2"].y, 0)
    verify(view.canApply)
  }

  // Verify keyboard nudges detect overlaps, Shift+arrow steps by 1 px, and rotation edits enable preview apply.
  function test_nudge_detects_overlap_and_rotation_can_be_applied() {
    const tile = button("displayTile-eDP-2")
    tile.forceActiveFocus()
    keyClick(Qt.Key_Right)
    compare(view.edits["eDP-2"].x, -990)
    compare(view.conflict.length, 2)
    verify(!view.canApply)
    keyClick(Qt.Key_Left)
    keyClick(Qt.Key_Left, Qt.ShiftModifier)
    compare(view.edits["eDP-2"].x, -1001)
    const rotate = button("displayRotation-3")
    mouseClick(rotate, rotate.width / 2, rotate.height / 2)
    compare(view.edits["eDP-2"].transform, 3)
    const apply = button("displayApply")
    mouseClick(apply, apply.width / 2, apply.height / 2)
    compare(request.action, "preview")
    compare(request.fields.generation, "first")
  }

  // Verify keyboard refresh-rate selection stages and clears edits cleanly when reverting to the original mode.
  function test_refresh_rate_stages_from_keyboard() {
    const rates = button("displayRefreshRate")
    rates.forceActiveFocus()
    keyClick(Qt.Key_Return)
    verify(view.showRates)
    verify(button("displayRate-0").selected)
    button("displayRate-1").forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(view.edits["eDP-2"].refreshMode, "2000x1200@120.00")
    const apply = button("displayApply")
    mouseClick(apply, apply.width / 2, apply.height / 2)
    compare(request.fields.edits["eDP-2"].refreshMode, "2000x1200@120.00")
    button("displayRate-0").forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(view.edits["eDP-2"], undefined)
  }

  // Verify confirmation countdown ticks preserve button focus and Enter triggers revert with the pending token.
  function test_confirmation_keeps_focus_through_countdown() {
    view.busy = true
    view.status = {displays: fixture, generation: "second", pending: {token: "preview", seconds: 15}}
    view.busy = false
    const keep = button("displayKeep")
    tryCompare(keep, "activeFocus", true)
    const revert = button("displayRevert")
    revert.forceActiveFocus()
    view.status = {displays: fixture, generation: "second", pending: {token: "preview", seconds: 14}}
    wait(0)
    compare(revert.activeFocus, true)
    keyClick(Qt.Key_Return)
    compare(request.action, "revert")
    compare(request.fields.token, "preview")
  }

  // Verify Apply/Keep submitState progression from idle to loading to Applied receipt under reduced motion.
  function test_submitLoadingToSuccessAndReducedMotion() {
    const apply = button("displayApply")
    const keep = button("displayKeep")
    const spinner = button("displayApply.spinner")
    const successMark = button("displayApply.successMark")

    // Edit an output so Apply becomes enabled, then verify loading -> confirm -> success.
    button("displayRotation-3").forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(apply.submitState, "idle")
    mouseClick(apply, apply.width / 2, apply.height / 2)
    view.busy = true
    compare(apply.submitState, "loading")
    compare(spinner.opacity, 1)
    compare(spinner.scale, 1)

    view.status = {displays: fixture, generation: "second", pending: {token: "preview", seconds: 15}}
    view.busy = false
    tryCompare(keep, "activeFocus", true)
    keyClick(Qt.Key_Return)
    view.busy = true
    compare(keep.submitState, "loading")

    view.status = {displays: fixture, generation: "third", pending: null}
    view.busy = false
    compare(apply.submitState, "success")
    compare(apply.text, "displayApplied")
    compare(successMark.opacity, 1)
    compare(successMark.scale, 1)

    // Starting a new edit clears the transient Applied receipt back to idle immediately.
    button("displayRotation-1").forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(apply.submitState, "idle")
    compare(apply.text, "displayApply")
  }

  // Verify reverting a pending preview shows loading only on Revert and returns both buttons to idle afterward.
  function test_revertLoadingDoesNotSpinKeep() {
    const apply = button("displayApply")
    const keep = button("displayKeep")
    const revert = button("displayRevert")

    view.status = {displays: fixture, generation: "second", pending: {token: "preview", seconds: 15}}
    wait(0)
    mouseClick(revert, revert.width / 2, revert.height / 2)
    compare(request.action, "revert")
    view.busy = true
    compare(revert.submitState, "loading")
    compare(keep.submitState, "idle")

    view.status = {displays: fixture, generation: "first", pending: null}
    view.busy = false
    compare(revert.submitState, "idle")
    compare(apply.submitState, "idle")
  }
}
