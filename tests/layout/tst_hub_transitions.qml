import QtQuick
import QtTest
import "../.." as Island

TestCase {
  name: "HubTransitions"

  Island.HubTransitions {
    id: hub
    onCloseRequested: hub.close()
  }

  SignalSpy { id: openChanges; target: hub; signalName: "isOpenChanged" }
  SignalSpy { id: previews; target: hub; signalName: "previewRequested" }
  SignalSpy { id: departed; target: hub; signalName: "pointerDeparted" }
  SignalSpy { id: closes; target: hub; signalName: "closeRequested" }

  function init() {
    hub.pointerInside = false; hub.close(); hub.closeProtected = false
    openChanges.clear(); previews.clear(); departed.clear(); closes.clear()
  }

  function test_header_focus_keeps_preview_dismissal() {
    hub.pointerInside = true
    hub.showPreview()
    compare(hub.isFocused, false)
    hub.focus(true)
    compare(hub.isFocused, true)
    compare(hub.isPreview, true)
    compare(openChanges.count, 1)
    hub.pointerInside = false
    closes.wait()
    compare(departed.count, 1)
    compare(hub.isOpen, false)
  }

  function test_late_exit_cannot_close_reoccupied_or_explicit_hub() {
    hub.showPreview()
    hub.syncPointer()
    // The compact exit can arrive before the expanded hit area owns the pointer.
    hub.pointerInside = true
    wait(320)
    compare(departed.count, 0)
    hub.pointerInside = false
    hub.syncPointer()
    hub.focus(false)
    departed.wait()
    compare(openChanges.count, 1)
    compare(hub.isOpen, true)
    compare(hub.isPreview, false)
    compare(closes.count, 0)
  }

  function test_screen_change_cancels_pending_or_open_preview() {
    hub.pillEntered("clock", false)
    hub.outputChanged()
    wait(210)
    compare(previews.count, 0)
    hub.pillEntered("clock", false)
    previews.wait()
    compare(previews.signalArguments[0][0], "clock")
    hub.showPreview()
    hub.outputChanged()
    compare(closes.count, 1)
    compare(hub.isOpen, false)
  }

  function test_display_hold_protects_preview_until_released() {
    hub.showPreview()
    hub.closeProtected = true
    hub.outputChanged()
    hub.syncPointer()
    departed.wait()
    compare(closes.count, 0)
    compare(hub.isPreview, true)
    hub.closeProtected = false
    hub.syncPointer()
    closes.wait()
    compare(hub.isOpen, false)

    hub.focus(false)
    hub.outputChanged()
    compare(hub.isOpen, true)
  }

  function test_display_confirmation_preserves_hover_preview_dismissal() {
    hub.pointerInside = true
    hub.showPreview()
    hub.focus(true)
    compare(hub.isFocused, true)
    compare(hub.isPreview, true)

    hub.closeProtected = true
    hub.focus(hub.isPreview)
    compare(hub.isFocused, true)
    compare(hub.isPreview, true)

    hub.closeProtected = false
    wait(320)
    compare(hub.isOpen, true)
    compare(closes.count, 0)

    hub.pointerInside = false
    closes.wait()
    compare(hub.isOpen, false)
  }

  function test_unfocused_preview_confirmation_closes_when_pointer_already_left() {
    hub.pointerInside = true
    hub.showPreview()

    hub.closeProtected = true
    hub.focus(hub.isPreview)
    compare(hub.isFocused, true)
    compare(hub.isPreview, true)

    hub.pointerInside = false
    departed.wait()
    compare(closes.count, 0)
    compare(hub.isOpen, true)

    hub.closeProtected = false
    closes.wait()
    compare(hub.isOpen, false)
  }

  function test_closed_confirmation_opens_explicitly() {
    hub.closeProtected = true
    hub.focus(hub.isPreview)
    compare(hub.isFocused, true)
    compare(hub.isPreview, false)

    hub.closeProtected = false
    hub.pointerInside = false
    wait(320)
    compare(hub.isOpen, true)
    compare(closes.count, 0)
  }
}
