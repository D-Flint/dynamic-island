pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import qs.Commons

Column {
  id: view
  required property var hub
  spacing: 4

  property var presets: []
  property string activePreset: ""
  property string operation: ""
  property string statusError: ""
  property string applyError: ""
  property bool refreshPending: false
  property string queuedPreset: ""
  property bool ready: false
  property bool showApplying: false
  readonly property string messageKey: operation === "apply" ? "audioApplying"
    : operation === "status" ? "audioLoading"
    : applyError || statusError || (presets.length === 0 ? "audioEmpty" : "")

  function send(action, name) {
    operation = action
    const helper = decodeURIComponent(Qt.resolvedUrl("EasyEffectsPresets.py").toString().replace(/^file:\/\//, ""))
    request.command = ["python3", helper, action].concat(action === "apply" ? ["--", name] : [])
    request.running = true
  }
  function refresh() {
    // A revisit during a switch waits for readback before refreshing its rows.
    refreshPending = true
    applyError = ""
    flushRequests()
  }
  function flushRequests() {
    if (!visible || operation) return
    if (refreshPending) {
      refreshPending = false
      send("status")
    }
    else if (queuedPreset) {
      const name = queuedPreset
      queuedPreset = ""
      if (presets.includes(name) && name !== activePreset && statusError !== "audioMissing")
        send("apply", name)
    }
  }
  function selectPreset(name) {
    applyError = ""
    // Replace any queued choice when the carousel settles again during readback.
    queuedPreset = name
    flushRequests()
  }
  function finish(result) {
    const reading = operation === "status"
    const errors = {missing: "audioMissing", timeout: "audioTimeout",
      statusFailed: "audioStatusFailed", applyFailed: "audioApplyFailed"}
    const error = result.error ? errors[result.error] || (reading ? "audioStatusFailed" : "audioApplyFailed") : ""
    // Keep existing delegates, and their keyboard focus, when names are unchanged.
    if (reading && Array.isArray(result.presets) && JSON.stringify(result.presets) !== JSON.stringify(presets))
      presets = result.presets
    if (typeof result.active === "string") activePreset = result.active
    if (reading) {
      statusError = error
      presetStrip.centerActive()
    }
    else {
      applyError = error
      if (!error) statusError = ""
      if (error && !queuedPreset && !presetStrip.scrolling && !refreshPending)
        presetStrip.centerActive()
    }
    operation = ""
    Qt.callLater(flushRequests)
  }

  onVisibleChanged: {
    if (ready && visible) refresh()
    if (!visible) presetStrip.interruptScroll()
  }
  onOperationChanged: showApplying = false
  Timer {
    // Local switches usually finish before the extra status line would be useful.
    interval: 250
    running: view.visible && view.operation === "apply"
    onTriggered: view.showApplying = true
  }
  Component.onCompleted: {
    ready = true
    if (visible) refresh()
  }
  Process {
    id: request
    objectName: "audioPresetsRequest"
    stdout: StdioCollector {}
    onExited: function(exitCode, exitStatus) {
      let result
      try { result = JSON.parse(stdout.text) } catch (e) {}
      view.finish(result || {error: view.operation === "status" ? "statusFailed" : "applyFailed"})
    }
  }

  Text {
    width: parent.width
    bottomPadding: 4
    text: view.hub.tr("audioOutputPresets")
    textFormat: Text.PlainText
    color: view.hub.ink
    font.family: Style.font.family
    font.pixelSize: 14
    font.bold: true
    wrapMode: Text.Wrap
  }
  Item {
    id: presetStrip
    objectName: "audioPresetStrip"
    width: view.width
    height: presetRow.implicitHeight
    visible: view.presets.length > 0
    clip: true
    property real position: 0
    property real lastDragX: 0
    property real wheelTarget: NaN
    property string snapPreset: ""
    readonly property real cycleWidth: presetRow.implicitWidth + presetRow.spacing
    readonly property bool scrolling: drag.active || wheelSettle.running || snap.running
    readonly property bool canSelect: visible && !view.refreshPending
      && view.operation !== "status" && view.statusError !== "audioMissing"
    readonly property int extraCopies: view.presets.length > 1 ? Math.ceil(width / (2 * cycleWidth)) : 0

    function wrap(value) {
      return ((value % cycleWidth) + cycleWidth) % cycleWidth
    }
    function distance(center, origin) {
      return wrap(center - origin + cycleWidth / 2) - cycleWidth / 2
    }
    function stopScrolling() {
      wheelSettle.stop()
      snap.stop()
      snapPreset = ""
      wheelTarget = NaN
    }
    function interruptScroll() {
      stopScrolling()
      view.queuedPreset = ""
    }
    function centerActive() {
      if (!visible) return
      presetRow.forceLayout()
      const slot = presetButtons.itemAt(Math.max(0, view.presets.indexOf(view.activePreset)))
      if (slot) position = slot.center
    }
    function finishSnap() {
      if (wheelSettle.running) return
      position = wrap(position)
      wheelTarget = NaN
      const name = snapPreset
      snapPreset = ""
      if (name && canSelect) view.selectPreset(name)
    }
    function settle(slot, offset, animate) {
      moveTo(position + slot.distance + offset, slot.modelData, animate)
    }
    function moveTo(target, name, animate) {
      snapPreset = name
      if (animate && view.hub.motionEnabled && Math.abs(target - position) > 0.5) {
        snap.from = position
        snap.to = target
        snap.start()
      }
      else {
        position = target
        finishSnap()
      }
    }
    function nearestSlot(origin) {
      let nearest = presetButtons.itemAt(0)
      for (let index = 1; index < presetButtons.count; index++) {
        const slot = presetButtons.itemAt(index)
        if (Math.abs(distance(slot.center, origin)) < Math.abs(distance(nearest.center, origin))) nearest = slot
      }
      return nearest
    }
    function settleNearest() {
      if (!canSelect) return
      const nearest = nearestSlot(position)
      if (nearest) settle(nearest, 0, true)
    }
    function scrollByWheel(pixels, angle) {
      if (!pixels && !angle) return
      const detents = !pixels && angle % 120 === 0
      const origin = detents && !isNaN(wheelTarget) ? wheelTarget : position
      interruptScroll()
      wheelSettle.restart()
      if (detents) {
        // Count ticks from the pending destination, then glide from the current frame.
        const count = presetButtons.count
        const start = nearestSlot(origin)
        const steps = (-angle / 120) % count
        const index = start.index + steps
        const next = presetButtons.itemAt(((index % count) + count) % count)
        const advance = steps < 0 ? -wrap(start.center - next.center) : wrap(next.center - start.center)
        wheelTarget = origin + distance(start.center, origin) + advance
        moveTo(wheelTarget, next.modelData, true)
      }
      else {
        // Preserve pixel scrolling for trackpads and fractional mouse-wheel steps.
        position = wrap(position - (pixels || angle * cycleWidth / (120 * presetButtons.count)))
      }
    }

    Timer {
      id: wheelSettle
      interval: 140
      // Trackpad momentum arrives as wheel events too. Wait for the last event.
      onTriggered: if (!snap.running) presetStrip.settleNearest()
    }
    NumberAnimation {
      id: snap
      target: presetStrip
      property: "position"
      duration: Style.duration(160)
      easing.type: Easing.OutCubic
      onFinished: presetStrip.finishSnap()
    }
    Connections {
      target: view.hub
      function onMotionEnabledChanged() {
        if (!view.hub.motionEnabled && snap.running) snap.complete()
      }
    }
    DragHandler {
      id: drag
      target: null
      enabled: presetStrip.canSelect && view.presets.length > 1
      yAxis.enabled: false
      onActiveChanged: {
        if (active) {
          presetStrip.interruptScroll()
          presetStrip.lastDragX = 0
        }
        else presetStrip.settleNearest()
      }
      onActiveTranslationChanged: {
        if (!active) return
        presetStrip.position = presetStrip.wrap(presetStrip.position - (activeTranslation.x - presetStrip.lastDragX))
        presetStrip.lastDragX = activeTranslation.x
      }
    }
    MouseArea {
      anchors.fill: parent
      z: 1
      enabled: presetStrip.canSelect && view.presets.length > 1
      acceptedButtons: Qt.NoButton
      onWheel: function(event) {
        const pixels = event.pixelDelta
        const angle = event.angleDelta
        const pixelDelta = Math.abs(pixels.x) > Math.abs(pixels.y) ? pixels.x : pixels.y
        const angleDelta = Math.abs(angle.x) > Math.abs(angle.y) ? angle.x : angle.y
        // Wayland wheels can include a pixel delta alongside a discrete tick.
        const wheelTick = event.phase === Qt.NoScrollPhase && angleDelta && angleDelta % 120 === 0
        presetStrip.scrollByWheel(wheelTick ? 0 : pixelDelta, angleDelta)
      }
    }
    Row {
      id: presetRow
      spacing: 6
      onPositioningComplete: if (!presetStrip.scrolling && !view.queuedPreset && !view.operation)
        presetStrip.centerActive()

      Repeater {
        id: presetButtons
        model: view.presets
        delegate: Item {
          id: slot
          required property string modelData
          required property int index
          width: Math.min(presetStrip.width, Math.max(34, label.advanceWidth + 22))
          height: button.implicitHeight
          readonly property real center: x + width / 2
          readonly property real distance: presetStrip.distance(center, presetStrip.position)

          TextMetrics {
            id: label
            text: slot.modelData
            font.family: Style.font.family
            font.pixelSize: button.textSize
            // Use the selected weight for sizing so readback never shifts the strip.
            font.bold: true
          }

          // Wrap each real button around the center. Copies fill viewport edges
          // on short lists while the real button keeps its keyboard identity.
          CarouselButton {
            id: button
            objectName: "audioPreset." + slot.index
            host: slot
            selected: slot.modelData === view.activePreset
            checkable: true
            onActiveFocusChanged: {
              if (!activeFocus || !presetStrip.canSelect) return
              presetStrip.stopScrolling()
              presetStrip.position = slot.center
            }
          }
          Repeater {
            model: 2 * presetStrip.extraCopies
            delegate: CarouselButton {
              required property int index
              host: slot
              offset: (index < presetStrip.extraCopies ? -index - 1 : index - presetStrip.extraCopies + 1) * presetStrip.cycleWidth
              Accessible.ignored: true
              activeFocusOnTab: false
            }
          }
        }
      }
    }
  }
  Text {
    objectName: "audioPresetsMessage"
    width: parent.width
    // Keep the carousel in place when feedback appears or disappears.
    visible: text.length > 0 && (view.operation !== "apply" || view.showApplying)
    text: view.messageKey ? view.hub.tr(view.messageKey) : ""
    textFormat: Text.PlainText
    color: view.hub.mutedInk
    font.family: Style.font.family
    font.pixelSize: 12
    wrapMode: Text.Wrap
  }

  component CarouselButton: IslandButton {
    id: presetButton
    required property Item host
    property real offset: 0
    hub: view.hub
    x: host ? presetStrip.width / 2 + host.distance - host.center + offset : 0
    width: host ? host.width : 0
    height: implicitHeight
    text: host ? host.modelData : ""
    enabled: view.statusError !== "audioMissing"
    instantActivation: true
    onClicked: {
      if (!presetStrip.canSelect) return
      presetStrip.interruptScroll()
      presetStrip.settle(host, offset, !activeFocus)
    }
  }
}
