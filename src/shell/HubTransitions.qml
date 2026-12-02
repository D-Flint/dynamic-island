// State machine coordinating Dynamic Island hub expansion modes, hover dwell timers, and close protection.
import QtQuick

QtObject {
  id: hub

  // Hub lifetime modes and valid target view names.
  enum Mode { Closed, Preview, FocusedPreview, Explicit }

  readonly property var validViews: ["agents", "music", "timer", "audio", "hardware", "displays", "notifications", "configuration", "overflow"]
  readonly property var categoryViews: ["agents", "music", "timer", "audio", "hardware", "displays"]

  // Keep lifetime mode, active view, and latched hover state private so callers
  // cannot desynchronize which view is open from why the hub is open.
  property QtObject internal: QtObject {
    id: stateStore
    property int mode: HubTransitions.Closed
    property string activeView: ""
    property string lastActivityCategory: "agents"
    property bool hovered: false
  }

  // Focus and ownership differ when a header action is used in a preview.
  // One mode lets promotion keep the surface open without a collapse frame.
  readonly property int mode: stateStore.mode
  readonly property bool isOpen: mode !== HubTransitions.Closed
  readonly property bool isPreview: mode === HubTransitions.Preview || mode === HubTransitions.FocusedPreview
  readonly property bool isFocused: mode === HubTransitions.FocusedPreview || mode === HubTransitions.Explicit
  readonly property string activeView: stateStore.activeView
  readonly property string lastActivityCategory: stateStore.lastActivityCategory
  readonly property bool hovered: stateStore.hovered

  // External policy gates (preview eligibility, display-hold close protection, pointer occupancy) and transition signals.
  property bool previewAllowed: true
  property bool closeProtected: false
  // Re-evaluate pointer occupancy when protection lifts so a preview whose
  // pointer left during a display confirmation closes without extra movement.
  onCloseProtectedChanged: if (!closeProtected && isPreview) syncPointer()
  property bool pointerInside: false
  // Observe the combined binding after it changes. A handler on one input
  // can otherwise run before the binding has received that input's new value.
  onPointerInsideChanged: syncPointer()
  property string pendingCategory: ""

  signal previewRequested(string category)
  signal pointerOccupied()
  signal pointerDeparted()
  // Emitted before mode/activeView clear so the surface can snapshot collapse geometry.
  signal closing()
  signal closeRequested()

  // State transitions between closed, hover preview, focused preview, and explicit views.
  function isValidView(view) {
    return typeof view === "string" && validViews.indexOf(view) >= 0
  }

  function isCategoryView(view) {
    return typeof view === "string" && categoryViews.indexOf(view) >= 0
  }

  function openPreview(view) {
    const target = view ? view : stateStore.lastActivityCategory
    if (!isValidView(target)) return false
    if (isCategoryView(target)) stateStore.lastActivityCategory = target
    // Assign the target view before opening so observers see a consistent frame.
    stateStore.activeView = target
    stateStore.mode = HubTransitions.Preview
    return true
  }

  function openView(view, keepPreview, rememberCategory) {
    if (!isValidView(view)) return false
    const remember = rememberCategory === undefined ? isCategoryView(view) : (rememberCategory === true && isCategoryView(view))
    if (remember) stateStore.lastActivityCategory = view
    stateStore.activeView = view
    stateStore.mode = keepPreview === true && isPreview ? HubTransitions.FocusedPreview : HubTransitions.Explicit
    return true
  }

  function focus(keepPreview) {
    // Preserve the invariant that an open hub always has a canonical active view.
    if (!stateStore.activeView) stateStore.activeView = stateStore.lastActivityCategory
    stateStore.mode = keepPreview === true && isPreview ? HubTransitions.FocusedPreview : HubTransitions.Explicit
  }

  function close() {
    // Enforce close protection at the state-machine boundary so callers cannot bypass it.
    if (closeProtected) return false
    if (isOpen) closing()
    enterTimer.stop()
    exitTimer.stop()
    pendingCategory = ""
    stateStore.hovered = false
    stateStore.activeView = ""
    stateStore.mode = HubTransitions.Closed
    return true
  }

  // Pointer hover tracking across compact pills, expanded surface, and display output changes.
  function pillEntered(category, dragging) {
    exitTimer.stop()
    stateStore.hovered = true
    pendingCategory = category
    if (!dragging) enterTimer.restart()
  }

  function pillLeft(category) {
    if (pendingCategory === category) enterTimer.stop()
  }

  function cancelPreviewEntry() { enterTimer.stop() }

  function syncPointer() {
    if (pointerInside) {
      exitTimer.stop()
      stateStore.hovered = true
      pointerOccupied()
    } else exitTimer.restart()
  }

  function outputChanged() {
    // A pending preview uses the previous output's pointer coordinates too.
    enterTimer.stop()
    exitTimer.stop()
    pendingCategory = ""
    stateStore.hovered = false
    if (isPreview && !closeProtected) closeRequested()
  }

  // Hover dwell timers that delay preview opening and allow pointer travel from pill to expanded card.
  property Timer enter: Timer {
    id: enterTimer
    interval: 180
    onTriggered: if (hub.previewAllowed) hub.previewRequested(hub.pendingCategory)
  }

  property Timer exit: Timer {
    id: exitTimer
    interval: 280
    onTriggered: {
      // A late compact exit is harmless when the expanded surface is occupied.
      if (hub.pointerInside) { hub.syncPointer(); return }
      stateStore.hovered = false
      hub.pointerDeparted()
      if (hub.isPreview && !hub.closeProtected) hub.closeRequested()
    }
  }
}
