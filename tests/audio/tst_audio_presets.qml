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

  function init() {
    view = createTemporaryObject(fixture, test)
    verify(view)
    request = findChild(view, "audioPresetsRequest")
    verify(request)
    verify(request.running)
    compare(request.command[2], "status")
  }
  function row(index) { return findChild(view, "audioPreset." + index) }
  function reply(result) {
    // The collector delivers JSON before the process exit, as Quickshell does.
    request.stdout.text = JSON.stringify(result)
    request.running = false
    request.exited(0, 0)
  }

  function test_keyboard_switch_waits_for_confirmation_and_keeps_focus() {
    const markup = "<b>Clear Bass"
    reply({presets: [markup, "Warm"], active: "Warm"})
    const first = row(0)
    const second = row(1)
    compare(first.children[0].textFormat, Text.PlainText)
    compare(first.accessibleName, markup)
    verify(second.selected)

    audioTab.forceActiveFocus()
    keyClick(Qt.Key_Tab)
    tryCompare(first, "activeFocus", true)
    compare(testHub.revealedItem, first)
    keyClick(Qt.Key_Return)
    compare(request.command.slice(2), ["apply", "--", markup])
    compare(view.messageKey, "audioApplying")
    verify(second.selected)
    verify(!first.selected)

    keyClick(Qt.Key_Tab)
    tryCompare(second, "activeFocus", true)
    keyClick(Qt.Key_Space)
    compare(request.command[4], markup)
    reply({active: markup})
    verify(first.selected)
    verify(!second.selected)
    verify(view.visible)
    verify(second.activeFocus)
    compare(view.messageKey, "")
  }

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
