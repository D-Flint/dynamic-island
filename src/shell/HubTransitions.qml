import QtQuick

QtObject {
  id: hub

  enum Mode { Closed, Preview, FocusedPreview, Explicit }

  // Focus and ownership differ when a header action is used in a preview.
  // One mode lets promotion keep the surface open without a collapse frame.
  property int mode: HubTransitions.Closed
  readonly property bool isOpen: mode !== HubTransitions.Closed
  readonly property bool isPreview: mode === HubTransitions.Preview || mode === HubTransitions.FocusedPreview
  readonly property bool isFocused: mode === HubTransitions.FocusedPreview || mode === HubTransitions.Explicit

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
  signal closeRequested()

  function showPreview() { mode = HubTransitions.Preview }

  function focus(keepPreview) {
    mode = keepPreview === true && isPreview ? HubTransitions.FocusedPreview : HubTransitions.Explicit
  }

  function close() {
    enterTimer.stop()
    exitTimer.stop()
    pendingCategory = ""
    mode = HubTransitions.Closed
  }

  function pillEntered(category, dragging) {
    exitTimer.stop()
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
      pointerOccupied()
    } else exitTimer.restart()
  }

  function outputChanged() {
    // A pending preview uses the previous output's pointer coordinates too.
    enterTimer.stop()
    exitTimer.stop()
    pendingCategory = ""
    if (isPreview && !closeProtected) closeRequested()
  }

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
      hub.pointerDeparted()
      if (hub.isPreview && !hub.closeProtected) hub.closeRequested()
    }
  }
}
