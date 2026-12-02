// Qt Quick test suite for HubTransitions open/preview/focus/dismissal state machine and close guards.
import QtQuick
import QtTest
import "../.." as Island

TestCase {
  name: "HubTransitions"

  Island.HubTransitions {
    id: hub
    onCloseRequested: hub.close()
  }

  // Signal spies tracking state transitions and close requests across test scenarios.
  SignalSpy { id: openChanges; target: hub; signalName: "isOpenChanged" }
  SignalSpy { id: activeViews; target: hub; signalName: "activeViewChanged" }
  SignalSpy { id: previews; target: hub; signalName: "previewRequested" }
  SignalSpy { id: departed; target: hub; signalName: "pointerDeparted" }
  SignalSpy { id: closingSpy; target: hub; signalName: "closing" }
  SignalSpy { id: closes; target: hub; signalName: "closeRequested" }

  // Reset transition state and clear all signal spies before each test case.
  function init() {
    // Clear protection before closing so reset always succeeds even after held tests.
    hub.closeProtected = false
    hub.pointerInside = false
    hub.openView("agents", false)
    hub.close()
    openChanges.clear(); activeViews.clear(); previews.clear()
    departed.clear(); closingSpy.clear(); closes.clear()
  }

  // Verify focusing a header control inside a hover preview preserves pointer-departure dismissal.
  function test_header_focus_keeps_preview_dismissal() {
    hub.pointerInside = true
    compare(hub.openPreview("agents"), true)
    compare(hub.activeView, "agents")
    compare(hub.isFocused, false)
    hub.focus(true)
    compare(hub.isFocused, true)
    compare(hub.isPreview, true)
    compare(openChanges.count, 1)
    hub.pointerInside = false
    closes.wait()
    compare(departed.count, 1)
    compare(hub.isOpen, false)
    compare(hub.activeView, "")
  }

  // Verify late pointer exits do not dismiss a reoccupied preview or an explicitly focused hub.
  function test_late_exit_cannot_close_reoccupied_or_explicit_hub() {
    compare(hub.openPreview("music"), true)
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
    compare(hub.activeView, "music")
    compare(closes.count, 0)
  }

  // Verify monitor/output changes cancel pending hover timers and close unprotected open previews.
  function test_screen_change_cancels_pending_or_open_preview() {
    hub.pillEntered("clock", false)
    hub.outputChanged()
    compare(hub.hovered, false)
    wait(210)
    compare(previews.count, 0)
    hub.pillEntered("clock", false)
    previews.wait()
    compare(previews.signalArguments[0][0], "clock")
    compare(hub.openPreview("agents"), true)
    hub.outputChanged()
    compare(closes.count, 1)
    compare(hub.isOpen, false)
    compare(hub.activeView, "")
  }

  // Verify closeProtected holds a display preview open across output changes until protection lifts.
  function test_display_hold_protects_preview_until_released() {
    compare(hub.openPreview("displays"), true)
    hub.closeProtected = true
    hub.outputChanged()
    hub.syncPointer()
    departed.wait()
    compare(closes.count, 0)
    compare(hub.isPreview, true)
    compare(hub.activeView, "displays")
    hub.closeProtected = false
    hub.syncPointer()
    closes.wait()
    compare(hub.isOpen, false)

    hub.focus(false)
    hub.outputChanged()
    compare(hub.isOpen, true)
    compare(hub.activeView, "displays")
  }

  // Verify display confirmation rounds keep hover preview dismissal intact once closeProtected clears.
  function test_display_confirmation_preserves_hover_preview_dismissal() {
    hub.pointerInside = true
    compare(hub.openPreview("displays"), true)
    hub.focus(true)
    compare(hub.isFocused, true)
    compare(hub.isPreview, true)

    hub.closeProtected = true
    compare(hub.openView("displays", hub.isPreview), true)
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

  // Verify a protected preview whose pointer already left closes as soon as closeProtected clears.
  function test_unfocused_preview_confirmation_closes_when_pointer_already_left() {
    hub.pointerInside = true
    compare(hub.openPreview("displays"), true)

    hub.closeProtected = true
    compare(hub.openView("displays", hub.isPreview), true)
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

  // Verify opening displays while protected from a closed state promotes to an explicit open without auto-dismissal.
  function test_closed_confirmation_opens_explicitly() {
    hub.closeProtected = true
    compare(hub.openView("displays", hub.isPreview), true)
    compare(hub.isFocused, true)
    compare(hub.isPreview, false)
    compare(hub.activeView, "displays")

    hub.closeProtected = false
    hub.pointerInside = false
    wait(320)
    compare(hub.isOpen, true)
    compare(closes.count, 0)
  }

  // Verify switching between activity, utility, timer-setup, and invalid views preserves single activeView and lastActivityCategory.
  function test_cross_view_transitions_keep_single_active_view() {
    const categories = ["agents", "music", "timer", "audio", "hardware", "displays"]
    for (let i = 0; i < categories.length; i++) {
      const view = categories[i]
      compare(hub.openView(view, false), true)
      compare(hub.isOpen, true)
      compare(hub.isFocused, true)
      compare(hub.isPreview, false)
      compare(hub.activeView, view)
      compare(hub.lastActivityCategory, view)
    }

    // Utility views and timer setup replace activeView without overwriting lastActivityCategory.
    compare(hub.openView("music", false), true)
    compare(hub.lastActivityCategory, "music")

    const utilities = ["notifications", "configuration", "overflow"]
    for (let i = 0; i < utilities.length; i++) {
      compare(hub.openView(utilities[i], false), true)
      compare(hub.activeView, utilities[i])
      compare(hub.lastActivityCategory, "music")
    }

    // Timer setup reuses the "timer" view while preserving the previous activity category.
    compare(hub.openView("timer", false, false), true)
    compare(hub.activeView, "timer")
    compare(hub.lastActivityCategory, "music")

    // Invalid view names are rejected without mutating current state.
    compare(hub.openView("nonexistent", false), false)
    compare(hub.openPreview("nonexistent"), false)
    compare(hub.activeView, "timer")

    // Closing clears activeView while retaining lastActivityCategory for reopening.
    compare(hub.close(), true)
    compare(hub.isOpen, false)
    compare(hub.activeView, "")
    compare(hub.lastActivityCategory, "music")

    hub.focus(false)
    compare(hub.isOpen, true)
    compare(hub.activeView, "music")

    compare(hub.close(), true)
    compare(hub.openPreview(), true)
    compare(hub.isPreview, true)
    compare(hub.activeView, "music")
  }

  // Verify navigating across header tabs within a hover preview keeps preview dismissal active.
  function test_header_navigation_across_views_preserves_preview_dismissal() {
    hub.pointerInside = true
    compare(hub.openPreview("agents"), true)
    compare(openChanges.count, 1)

    const views = ["audio", "hardware", "displays", "configuration", "notifications"]
    for (let i = 0; i < views.length; i++) {
      compare(hub.openView(views[i], true), true)
      compare(hub.isOpen, true)
      compare(hub.isFocused, true)
      compare(hub.isPreview, true)
      compare(hub.activeView, views[i])
    }

    // Opening timer setup from configuration inside a hover preview also keeps dismissal.
    compare(hub.openView("timer", true, false), true)
    compare(hub.isFocused, true)
    compare(hub.isPreview, true)
    compare(hub.activeView, "timer")
    compare(hub.lastActivityCategory, "displays")
    compare(openChanges.count, 1)

    hub.pointerInside = false
    closes.wait()
    compare(departed.count, 1)
    compare(closingSpy.count, 1)
    compare(hub.isOpen, false)
    compare(hub.activeView, "")
  }

  // Verify close() refuses to close while closeProtected is true and resumes expected behavior when lifted.
  function test_close_enforces_close_protected_internally() {
    hub.pointerInside = true
    compare(hub.openPreview("displays"), true)
    compare(hub.hovered, true)
    hub.closeProtected = true

    compare(hub.close(), false)
    compare(closingSpy.count, 0)
    compare(hub.isOpen, true)
    compare(hub.isPreview, true)
    compare(hub.activeView, "displays")
    compare(hub.hovered, true)

    // Lifting protection while pointer is still inside keeps the preview open,
    // and direct close() succeeds afterward.
    hub.closeProtected = false
    wait(320)
    compare(hub.isOpen, true)
    compare(hub.close(), true)
    compare(closingSpy.count, 1)
    compare(hub.isOpen, false)
    compare(hub.activeView, "")

    // Lifting protection after pointer departure closes the preview without extra movement.
    hub.pointerInside = true
    compare(hub.openPreview("displays"), true)
    hub.focus(true)
    hub.closeProtected = true
    hub.pointerInside = false
    departed.wait()
    compare(hub.close(), false)
    compare(hub.isOpen, true)
    hub.closeProtected = false
    closes.wait()
    compare(hub.isOpen, false)
    compare(hub.activeView, "")
  }

  // Verify outputChanged cancels pending/active previews unless protected or explicitly opened.
  function test_output_change_cancels_pending_and_active_previews_unless_protected() {
    // Pending hover entry cancels and clears latched hover on output change.
    hub.pillEntered("music", false)
    compare(hub.hovered, true)
    hub.outputChanged()
    compare(hub.hovered, false)
    wait(210)
    compare(previews.count, 0)

    // Active unfocused and focused previews both close on output change when unprotected.
    compare(hub.openPreview("music"), true)
    hub.outputChanged()
    compare(closes.count, 1)
    compare(hub.isOpen, false)

    hub.pointerInside = true
    compare(hub.openPreview("agents"), true)
    hub.focus(true)
    hub.outputChanged()
    compare(closes.count, 2)
    compare(hub.isOpen, false)

    // Protected preview survives output change until protection lifts.
    hub.pointerInside = true
    compare(hub.openPreview("displays"), true)
    hub.focus(true)
    hub.closeProtected = true
    hub.pointerInside = false
    hub.outputChanged()
    compare(closes.count, 2)
    compare(hub.isOpen, true)
    compare(hub.activeView, "displays")
    closes.clear()
    hub.closeProtected = false
    closes.wait()
    compare(closes.count, 1)
    compare(hub.isOpen, false)

    // Explicit opens survive output change.
    compare(hub.openView("configuration", false), true)
    hub.outputChanged()
    compare(closes.count, 1)
    compare(hub.isOpen, true)
    compare(hub.activeView, "configuration")
  }
}
