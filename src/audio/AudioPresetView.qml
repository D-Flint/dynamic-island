pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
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
  property bool ready: false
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
    flushRefresh()
  }
  function flushRefresh() {
    if (!visible || !refreshPending || operation) return
    refreshPending = false
    send("status")
  }
  function selectPreset(name) {
    if (operation || statusError === "audioMissing") return
    applyError = ""
    send("apply", name)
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
      Qt.callLater(presetStrip.revealSelection)
    }
    else {
      applyError = error
      if (!error) statusError = ""
    }
    operation = ""
    Qt.callLater(flushRefresh)
  }

  onVisibleChanged: if (ready && visible) refresh()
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
  Text {
    objectName: "audioPresetsMessage"
    width: parent.width
    visible: text.length > 0
    text: view.messageKey ? view.hub.tr(view.messageKey) : ""
    textFormat: Text.PlainText
    color: view.hub.mutedInk
    font.family: Style.font.family
    font.pixelSize: 12
    wrapMode: Text.Wrap
  }
  Flickable {
    id: presetStrip
    objectName: "audioPresetStrip"
    width: view.width
    height: presetRow.implicitHeight + (overflow ? 7 : 0)
    visible: view.presets.length > 0
    contentWidth: presetRow.implicitWidth
    contentHeight: height
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    flickableDirection: Flickable.HorizontalFlick
    maximumFlickVelocity: view.hub.motionEnabled ? 2500 : 0
    readonly property real scrollLimit: Math.max(0, contentWidth - width)
    readonly property bool overflow: scrollLimit > 0

    function scrollTo(position) {
      cancelFlick()
      contentX = Math.max(0, Math.min(scrollLimit, position))
    }
    function reveal(button) {
      if (button.x < contentX) scrollTo(button.x)
      else if (button.x + button.width > contentX + width) scrollTo(button.x + button.width - width)
    }
    function revealSelection() {
      if (!visible) return
      // After refresh, bring the confirmed preset into view even at the far end.
      presetRow.forceLayout()
      const selected = presetButtons.itemAt(view.presets.indexOf(view.activePreset))
      if (selected) reveal(selected)
      else scrollTo(0)
    }

    MouseArea {
      parent: presetStrip
      anchors.fill: parent
      z: 1
      enabled: presetStrip.overflow
      acceptedButtons: Qt.NoButton
      scrollGestureEnabled: false
      // Map a conventional mouse wheel to horizontal scrolling over the strip.
      // Horizontal touchpad events and drags use the Flickable directly.
      onWheel: function(event) {
        const delta = event.pixelDelta.y || event.angleDelta.y * 0.8
        if (delta) presetStrip.scrollTo(presetStrip.contentX - delta)
        else event.accepted = false
      }
    }
    Controls.ScrollBar.horizontal: Controls.ScrollBar {
      policy: presetStrip.overflow ? Controls.ScrollBar.AlwaysOn : Controls.ScrollBar.AlwaysOff
      height: 7
      topPadding: 4
      contentItem: Rectangle { implicitHeight: 3; radius: 1; color: "#929292" }
      background: Item {}
    }

    Row {
      id: presetRow
      spacing: 6
      Repeater {
        id: presetButtons
        model: view.presets
        delegate: IslandButton {
          id: button
          required property string modelData
          required property int index
          objectName: "audioPreset." + index
          hub: view.hub
          width: Math.min(presetStrip.width, implicitWidth)
          height: implicitHeight
          text: modelData
          checkable: true
          selected: modelData === view.activePreset
          enabled: view.statusError !== "audioMissing"
          instantActivation: true
          onActiveFocusChanged: if (activeFocus) presetStrip.reveal(button)
          // Keep focus on the preset while selectPreset serializes activation.
          onClicked: view.selectPreset(modelData)
        }
      }
    }
  }
}
