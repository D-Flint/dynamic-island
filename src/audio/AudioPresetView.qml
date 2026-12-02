// EasyEffects output preset carousel view for switching and reporting local presets in the audio panel.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell.Io
import qs.Commons

Column {
  id: view
  required property var hub
  spacing: 4

  // Preset list, active selection, async helper operation state, and status message selection.
  property var presets: []
  property string activePreset: ""
  property string operation: ""
  property string statusError: ""
  property string applyError: ""
  property bool refreshPending: false
  property string queuedPreset: ""
  property bool ready: false
  property bool showApplying: false
  readonly property bool motionActive: view.hub.motionEnabled
  readonly property string messageKey: operation === "apply" ? "audioApplying"
    : operation === "status" ? "audioLoading"
    : applyError || statusError || (presets.length === 0 ? "audioEmpty" : "")

  // Serialize status readbacks and preset switch requests to the EasyEffects helper process.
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

  // Refresh presets on reveal, stop carousel motion when hidden, and delay the "applying" label.
  onMotionActiveChanged: if (!motionActive) {
    audioMessageReveal.stop()
    audioPresetsMessage.opacity = 1
  }
  onVisibleChanged: {
    if (ready && visible) refresh()
    if (!visible) {
      presetStrip.interruptScroll()
      audioMessageReveal.stop()
      audioPresetsMessage.opacity = 1
    }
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
  // Subprocess running EasyEffectsPresets.py and parsing its JSON response into view state.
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

  // Section heading for the output presets carousel.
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
  // Wrapping three-slot horizontal preset carousel supporting drag, wheel, and keyboard selection.
  Item {
    id: presetStrip
    objectName: "audioPresetStrip"
    width: view.width
    height: 32
    visible: view.presets.length > 0
    // Carousel scroll position, drag/wheel tracking, and slot-width geometry.
    property real position: 0
    property real lastDragX: 0
    property real wheelTarget: NaN
    property string snapPreset: ""
    readonly property bool showScrollHints: view.presets.length > 1 && view.statusError !== "audioMissing"
    // Measure position in slots and reserve room for the hints outside the fading content.
    readonly property real slotWidth: Math.max(1, stripContent.width / 3)
    readonly property int cycleLength: Math.max(1, view.presets.length)
    readonly property bool scrolling: drag.active || wheelSettle.running || snap.running
    readonly property bool canSelect: visible && !view.refreshPending
      && view.operation !== "status" && view.statusError !== "audioMissing"

    // Circular slot wrapping, snap animation targets, and drag/wheel settling logic.
    function wrap(value) {
      return ((value % cycleLength) + cycleLength) % cycleLength
    }
    function distance(index) {
      return wrap(index - position + cycleLength / 2) - cycleLength / 2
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
      if (visible) position = Math.max(0, view.presets.indexOf(view.activePreset))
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
      moveTo(Math.round(position + slot.distance + offset), slot.modelData, animate)
    }
    function moveTo(target, name, animate) {
      snapPreset = name
      if (animate && view.hub.motionEnabled && Math.abs(target - position) * slotWidth > 0.5) {
        snap.from = position
        snap.to = target
        snap.start()
      }
      else {
        position = target
        finishSnap()
      }
    }
    function settleNearest() {
      if (!canSelect) return
      const center = Math.round(position)
      moveTo(center, view.presets[wrap(center)], true)
    }
    function scrollByWheel(pixels, angle) {
      if (!pixels && !angle) return
      const detents = !pixels && angle % 120 === 0
      const origin = detents && !isNaN(wheelTarget) ? wheelTarget : position
      interruptScroll()
      wheelSettle.restart()
      if (detents) {
        // Count ticks from the pending destination, then glide from the current frame.
        wheelTarget = Math.round(origin) - (angle / 120) % cycleLength
        moveTo(wheelTarget, view.presets[wrap(wheelTarget)], true)
      }
      else {
        // Preserve pixel scrolling for trackpads and fractional mouse-wheel steps.
        position = wrap(position - (pixels ? pixels / slotWidth : angle / 120))
      }
    }

    // Snap animation, reduced-motion completion, horizontal drag, and wheel/trackpad scrolling.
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
        const movement = (activeTranslation.x - presetStrip.lastDragX) / presetStrip.slotWidth
        presetStrip.position = presetStrip.wrap(presetStrip.position - movement)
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
    // Soft horizontal edge fade and virtualized preset buttons (with a mirror item when only two presets exist).
    Rectangle {
      id: edgeMask
      anchors.fill: stripContent
      visible: false
      layer.enabled: stripContent.layer.enabled
      gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0; color: "transparent" }
        GradientStop { position: 0.12; color: "white" }
        GradientStop { position: 0.88; color: "white" }
        GradientStop { position: 1; color: "transparent" }
      }
    }
    Item {
      id: stripContent
      anchors.fill: parent
      anchors.leftMargin: presetStrip.showScrollHints ? 16 : 0
      anchors.rightMargin: anchors.leftMargin
      clip: true
      // Mask the text and outlines together so the glass shows through at each edge.
      layer.enabled: visible && view.presets.length > 1 && GraphicsInfo.api !== GraphicsInfo.Software
      layer.effect: MultiEffect {
        maskEnabled: true
        maskSource: edgeMask
      }

      Repeater {
        model: view.presets
        delegate: Item {
          id: slot
          required property string modelData
          required property int index
          width: stripContent.width
          height: presetStrip.height
          readonly property real distance: presetStrip.distance(index)

          CarouselButton {
            objectName: "audioPreset." + slot.index
            host: slot
            selected: slot.modelData === view.activePreset
            checkable: true
            onActiveFocusChanged: {
              if (!activeFocus || !presetStrip.canSelect) return
              presetStrip.stopScrolling()
              presetStrip.position = slot.index
            }
          }
          Repeater {
            // Two presets share a neighbor on both sides. Only its real button takes focus.
            model: view.presets.length === 2 ? 1 : 0
            delegate: CarouselButton {
              objectName: "audioPresetCopy." + slot.index
              host: slot
              offset: slot.distance < 0 ? presetStrip.cycleLength : -presetStrip.cycleLength
              Accessible.ignored: true
              activeFocusOnTab: false
            }
          }
        }
      }
    }
    // Left/right scroll chevrons shown when more than one preset is available.
    ScrollHint {
      objectName: "audioPresetScrollLeft"
      anchors.left: parent.left
      text: "‹"
    }
    ScrollHint {
      objectName: "audioPresetScrollRight"
      anchors.right: parent.right
      text: "›"
    }
  }
  // Status and error feedback line below the carousel with a subtle reveal fade.
  Text {
    id: audioPresetsMessage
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
    NumberAnimation { id: audioMessageReveal; target: audioPresetsMessage; property: "opacity"; from: 0.6; to: 1; duration: Style.duration(160); easing.type: Easing.OutCubic }
    onVisibleChanged: {
      if (visible && view.visible && view.hub.motionEnabled) audioMessageReveal.restart()
      else { audioMessageReveal.stop(); opacity = 1 }
    }
  }

  // Decorative chevron hint component positioned beside the preset strip.
  component ScrollHint: Text {
    // The strip handles wheel and drag even when the pointer is over a chevron.
    anchors.verticalCenter: parent.verticalCenter
    width: 10
    horizontalAlignment: Text.AlignHCenter
    textFormat: Text.PlainText
    visible: presetStrip.showScrollHints
    color: view.hub.mutedInk
    font.family: Style.font.family
    font.pixelSize: 20
    Accessible.ignored: true
  }

  // Individual preset pill positioned along the carousel curve with edge opacity fade.
  component CarouselButton: IslandButton {
    id: presetButton
    required property Item host
    property real offset: 0
    readonly property real slotOffset: host ? host.distance + offset : 0
    // Fade the whole button to zero before its center crosses the three-slot window.
    readonly property real edgeOpacity: Math.max(0, Math.min(1, (1.5 - Math.abs(slotOffset)) / 0.4))
    hub: view.hub
    x: (host.width - width) / 2 + slotOffset * presetStrip.slotWidth
    width: Math.max(0, Math.min(presetStrip.slotWidth - 3, implicitWidth))
    height: implicitHeight
    opacity: edgeOpacity * (enabled ? 1 : 0.35)
    pointerEnabled: edgeOpacity > 0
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
