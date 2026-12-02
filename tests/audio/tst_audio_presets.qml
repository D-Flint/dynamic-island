// Qt Quick test suite for AudioPresetView carousel geometry, preset switching, wheel/drag queuing, and feedback states.
import QtQuick
import QtTest
import "../.." as Island

TestCase {
  id: test
  name: "AudioPresets"
  width: 440; height: 380
  visible: true; when: windowShown

  property var view
  property var request
  // Minimal hub stub, adjacent tab control, and AudioPresetView factory for focus/motion isolation.
  QtObject {
    id: testHub
    property color ink: "#f6f6f6"
    property color mutedInk: "#a2a2a2"
    property color accent: "#cacaca"
    property bool motionEnabled: false
    property Item revealedItem: null
    function tr(key) { return key }
    function withoutPanelMotion(change) { change() }
    function revealFocus(item) { revealedItem = item }
  }
  Island.IslandButton { id: audioTab; hub: testHub; text: "Audio" }
  Component {
    id: fixture
    Island.AudioPresetView { width: 416; x: 12; y: 44; hub: testHub }
  }

  // Create a fresh AudioPresetView and verify it opens with an initial status query.
  function init() {
    testHub.motionEnabled = false
    view = createTemporaryObject(fixture, test)
    verify(view)
    request = findChild(view, "audioPresetsRequest")
    verify(request)
    verify(request.running)
    compare(request.command[2], "status")
  }
  // Strip geometry helpers, wheel simulation, and mock Process stdout delivery.
  function row(index) { return findChild(view, "audioPreset." + index) }
  function strip() { return findChild(view, "audioPresetStrip") }
  function midpoint(index) {
    const button = row(index)
    return button.mapToItem(strip(), button.width / 2, button.height / 2).x
  }
  function verifyCentered(index) {
    tryVerify(() => Math.abs(midpoint(index) - strip().width / 2) < 0.5)
  }
  function visiblePresets() {
    const names = []
    for (let index = 0; index < view.presets.length; index++) {
      const button = row(index)
      if (button.opacity > 0) names.push(button.text)
    }
    return names
  }
  function wheel(steps, horizontal) {
    const area = strip()
    const angle = -steps * 120
    mouseWheel(area, area.width / 2, 16, horizontal ? angle : 0, horizontal ? 0 : angle, Qt.NoButton)
  }
  function reply(result) {
    // The collector delivers JSON before the process exit, as Quickshell does.
    request.stdout.text = JSON.stringify(result)
    request.running = false
    request.exited(0, 0)
    view.forceLayout()
    wait(0)
  }

  // Verify keyboard tabbing and preset activation await helper confirmation while preserving focus and plain text.
  function test_keyboard_switch_waits_for_confirmation_and_keeps_focus() {
    const markup = "<b>Clear Bass"
    reply({presets: [markup, "Warm"], active: "Warm"})
    const first = row(0)
    const second = row(1)
    compare(first.children[0].textFormat, Text.PlainText)
    compare(first.accessibleName, markup)
    verify(second.selected)

    audioTab.forceActiveFocus()
    // Confirming the pending apply updates selection without stealing focus from the next tabbed preset.
    keyClick(Qt.Key_Tab)
    tryCompare(first, "activeFocus", true)
    compare(testHub.revealedItem, first)
    keyClick(Qt.Key_Return)
    compare(request.command.slice(2), ["apply", "--", markup])
    compare(view.messageKey, "audioApplying")
    verify(second.selected)
    verify(!first.selected)

    // Confirming the pending apply updates selection without stealing focus from the next tabbed preset.
    keyClick(Qt.Key_Tab)
    tryCompare(second, "activeFocus", true)
    compare(request.command[4], markup)
    reply({active: markup})
    verify(first.selected)
    verify(!second.selected)
    verify(view.visible)
    verify(second.activeFocus)
    compare(view.messageKey, "")
    keyClick(Qt.Key_Space)
    compare(request.command[4], "Warm")
    reply({active: "Warm"})
    verify(second.selected)
  }

  // Verify hiding and reopening the view triggers a fresh status read and updates presets.
  function test_reopen_refreshes_list_and_uses_new_readback() {
    reply({presets: ["Clear Bass", "Warm"], active: "Warm"})
    view.visible = false
    view.visible = true
    tryCompare(request, "running", true)
    compare(request.command[2], "status")
    reply({presets: ["Clear Bass", "Voice"], active: "Voice"})
    compare(row(1).text, "Voice")
    verify(row(1).selected)
  }

  // Verify carousel centers the active preset, keeps a single tab stop per preset, and avoids redundant apply calls.
  function test_carousel_centers_selection_and_keeps_one_tab_stop_per_preset() {
    const presets = ["Clear Bass", "Clear Music", "G14 Speaker Trial", "Laptop", "Warm", "Warm Voice"]
    reply({presets: presets, active: "Warm Voice"})
    const first = row(0)
    const last = row(presets.length - 1)
    verifyCentered(presets.length - 1)
    verify(last.selected)
    verify(!request.running)

    audioTab.forceActiveFocus()
    // Confirming the pending apply updates selection without stealing focus from the next tabbed preset.
    keyClick(Qt.Key_Tab)
    tryCompare(first, "activeFocus", true)
    verifyCentered(0)
    for (let index = 1; index < presets.length; index++) keyClick(Qt.Key_Tab)
    tryCompare(last, "activeFocus", true)
    verifyCentered(presets.length - 1)
    keyClick(Qt.Key_Return)
    verify(!request.running)
    // Confirming the pending apply updates selection without stealing focus from the next tabbed preset.
    keyClick(Qt.Key_Tab)
    tryCompare(audioTab, "activeFocus", true)
  }

  // Verify the three-slot carousel fades outer items across the wrap seam and remains centered on resize.
  function test_three_slot_window_fades_each_side_across_the_seam() {
    const presets = ["Clear Bass", "Clear Music", "G14 Speaker Trial", "Laptop", "Warm", "Warm Voice"]
    reply({presets: presets, active: presets[0]})
    const area = strip()
    verifyCentered(0)
    compare(visiblePresets(), [presets[0], presets[1], presets[5]])
    fuzzyCompare(midpoint(1) - midpoint(0), (area.width - 32) / 3, 0.5)
    fuzzyCompare(midpoint(0) - midpoint(5), (area.width - 32) / 3, 0.5)

    // Sample the handoff around a half-slot as the last preset leaves and the next enters.
    area.position = 0.3
    verify(row(5).opacity > 0 && row(5).opacity < 1)
    compare(row(2).opacity, 0)
    compare(row(2).pointerEnabled, false)
    area.position = 0.5
    compare(visiblePresets(), [presets[0], presets[1]])
    area.position = 0.7
    compare(row(5).opacity, 0)
    verify(row(2).opacity > 0 && row(2).opacity < 1)
    compare(visiblePresets(), presets.slice(0, 3))

    area.position = 1
    view.width = 288
    verifyCentered(1)
    compare(visiblePresets(), presets.slice(0, 3))
  }

  // Verify 1- and 2-item preset lists populate only needed slots without exposing duplicate clones to tab focus.
  function test_short_lists_fill_only_the_available_slots() {
    reply({presets: ["Clear Bass", "Warm"], active: "Warm"})
    verifyCentered(1)
    const copy = findChild(view, "audioPresetCopy.0")
    verify(copy.opacity > 0)
    verify(!copy.activeFocusOnTab)
    compare(findChild(view, "audioPresetCopy.1").opacity, 0)

    view.visible = false
    view.visible = true
    reply({presets: ["Warm"], active: "Warm"})
    verifyCentered(0)
    compare(visiblePresets(), ["Warm"])
    verify(!findChild(view, "audioPresetCopy.0"))
  }

  // Verify scroll hint chevrons appear only with multiple presets and pass wheel/click input to the carousel.
  function test_scroll_hints_only_show_for_multiple_presets_and_pass_input() {
    const left = findChild(view, "audioPresetScrollLeft")
    const right = findChild(view, "audioPresetScrollRight")
    verify(!left.visible && !right.visible)

    reply({presets: ["Warm"], active: "Warm"})
    verify(!left.visible && !right.visible)
    view.visible = false
    view.visible = true
    tryCompare(request, "running", true)
    reply({presets: ["Warm", "Normal"], active: "Warm"})
    verify(left.visible && right.visible)

    // Wheel events over the hints still reach the carousel, and clicks pass without selecting.
    const area = strip()
    const leftX = left.x + left.width / 2
    const rightX = right.x + right.width / 2
    mouseClick(area, leftX, 16)
    verify(!request.running)
    mouseWheel(area, leftX, 16, 0, 120, Qt.NoButton)
    tryCompare(request, "running", true)
    compare(request.command[4], "Normal")
    reply({active: "Normal"})
    mouseWheel(area, rightX, 16, 0, -120, Qt.NoButton)
    tryCompare(request, "running", true)
    compare(request.command[4], "Warm")
    reply({active: "Warm"})
  }

  // Verify wheel gestures wrap across both ends and commit only the final settled preset.
  function test_wheel_wraps_both_ways_and_commits_only_after_settling() {
    const presets = ["Clear Bass", "Clear Music", "G14 Speaker Trial", "Laptop", "Warm", "Warm Voice"]
    reply({presets: presets, active: presets[0]})
    verifyCentered(0)
    wheel(-1, false)
    verify(!request.running)
    verify(row(0).selected)
    tryCompare(request, "running", true)
    compare(request.command[4], presets[5])
    verifyCentered(5)
    reply({active: presets[5]})
    verify(row(5).selected)

    wheel(1, true)
    tryCompare(request, "running", true)
    compare(request.command[4], presets[0])
    verifyCentered(0)
    reply({active: presets[0]})

    // A full turn crossing the seam must never load the passing presets.
    wheel(9, false)
    wheel(3, false)
    verify(!request.running)
    tryCompare(strip(), "scrolling", false)
    verifyCentered(0)
    verify(!request.running)
  }

  // Verify horizontal drag applies the nearest slot and clicking a neighbor centers and applies it.
  function test_drag_applies_nearest_preset_and_click_centers_a_neighbor() {
    const presets = ["Preset 1", "Preset 2", "Preset 3"]
    reply({presets: presets, active: presets[0]})
    verifyCentered(0)
    const area = strip()
    const step = area.slotWidth
    mouseDrag(area, area.width / 2, 16, step + 15, 0, Qt.LeftButton)
    tryCompare(request, "running", true)
    compare(request.command[4], presets[2])
    verifyCentered(2)
    reply({active: presets[2]})

    mouseClick(area, midpoint(0), 16)
    tryCompare(request, "running", true)
    compare(request.command[4], presets[0])
    verifyCentered(0)
    reply({active: presets[0]})
  }

  // Verify queued preset changes while an apply is in flight coalesce to only the latest settled preset.
  function test_slow_apply_only_sends_the_latest_settled_preset() {
    const presets = ["Preset 1", "Preset 2", "Preset 3", "Preset 4"]
    reply({presets: presets, active: presets[0]})
    verifyCentered(0)
    wheel(1, false)
    tryCompare(request, "running", true)
    compare(request.command[4], presets[1])
    wheel(1, false)
    tryCompare(view, "queuedPreset", presets[2])
    wheel(1, false)
    tryCompare(view, "queuedPreset", presets[3])
    compare(request.command[4], presets[1])
    reply({active: presets[1]})
    tryCompare(request, "running", true)
    compare(request.command[4], presets[3])
    verifyCentered(3)
    reply({active: presets[3]})
  }

  // Verify failed apply responses revert selection to the last confirmed preset and display the error key.
  function test_apply_error_reselects_the_confirmed_preset() {
    reply({presets: ["Preset 1", "Preset 2"], active: "Preset 1"})
    verifyCentered(0)
    wheel(1, true)
    tryCompare(request, "running", true)
    verifyCentered(1)
    reply({error: "timeout"})
    verifyCentered(0)
    compare(view.messageKey, "audioTimeout")
    verify(row(0).selected)
  }

  // Verify a wheel gesture interrupts an in-progress click snap before the clicked preset is applied.
  function test_wheel_interrupts_an_in_progress_click_snap() {
    testHub.motionEnabled = true
    const presets = ["Preset 1", "Preset 2", "Preset 3", "Preset 4"]
    reply({presets: presets, active: presets[0]})
    verifyCentered(0)
    const area = strip()
    mouseClick(area, midpoint(1), 16)
    verify(area.scrolling)
    verify(!request.running)

    // A new wheel gesture replaces the snap before it can load the clicked name.
    wheel(-1, false)
    tryCompare(area, "scrolling", false)
    verifyCentered(3)
    tryCompare(request, "running", true)
    compare(request.command[4], presets[3])
    reply({active: presets[3]})
  }

  // Verify animated wheel ticks accumulate smoothly and slow-apply feedback never shifts the strip position.
  function test_animated_wheel_accumulates_ticks_and_keeps_feedback_below_the_strip() {
    testHub.motionEnabled = true
    const presets = ["Preset 1", "Preset 2", "Preset 3", "Preset 4"]
    reply({presets: presets, active: presets[0]})
    verifyCentered(0)
    const area = strip()
    const stripY = area.y
    const stripCenter = area.width / 2
    const targetStart = midpoint(1)
    const feedback = findChild(view, "audioPresetsMessage")
    wheel(1, false)
    verify(midpoint(1) > stripCenter)
    tryVerify(() => midpoint(1) < targetStart)
    wheel(1, false)
    wheel(1, false)
    verify(!request.running)
    tryCompare(request, "running", true)
    compare(request.command[4], presets[3])
    verifyCentered(3)

    // Fast readbacks never make the control jump, and slow feedback sits below it.
    verify(!feedback.visible)
    compare(area.y, stripY)
    tryCompare(feedback, "visible", true)
    tryVerify(() => feedback.y >= area.y + area.height)
    compare(area.y, stripY)
    reply({active: presets[3]})
    verify(!feedback.visible)
    compare(area.y, stripY)
  }

  // Verify closing and reopening during an in-flight apply queues a follow-up status check and keeps error feedback.
  function test_reopen_during_switch_queues_status_and_preserves_feedback() {
    reply({presets: ["Clear Bass", "Warm"], active: "Warm"})
    row(0).forceActiveFocus()
    keyClick(Qt.Key_Space)
    view.visible = false
    view.visible = true
    compare(request.command[2], "apply")
    reply({error: "timeout"})
    tryCompare(request, "running", true)
    compare(request.command[2], "status")
    reply({presets: ["Clear Bass", "Warm"], active: "Warm"})
    compare(view.messageKey, "audioTimeout")
    verify(row(1).selected)
  }

  // Verify empty list, missing backend, and applyFailed states disable interaction or surface appropriate error keys.
  function test_empty_missing_and_failed_feedback() {
    reply({presets: [], active: ""})
    compare(view.messageKey, "audioEmpty")
    view.visible = false
    view.visible = true
    reply({presets: ["Warm"], active: "", error: "missing"})
    compare(view.messageKey, "audioMissing")
    verify(!row(0).enabled)

    view.visible = false
    view.visible = true
    reply({presets: ["Warm"], active: ""})
    verify(row(0).enabled)
    mouseClick(row(0))
    reply({active: "", error: "applyFailed"})
    compare(view.messageKey, "audioApplyFailed")
    verify(!row(0).selected)
  }
}
