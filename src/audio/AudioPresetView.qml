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
    if (reading) statusError = error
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
  Repeater {
    model: view.presets
    delegate: IslandButton {
      id: row
      required property string modelData
      required property int index
      objectName: "audioPreset." + index
      hub: view.hub
      width: view.width - 5
      height: implicitHeight
      text: modelData
      textAlignment: Text.AlignLeft
      checkable: true
      selected: modelData === view.activePreset
      enabled: view.statusError !== "audioMissing"
      instantActivation: true
      // Keep focus on a busy row while selectPreset serializes activation.
      onClicked: view.selectPreset(modelData)
    }
  }
}
