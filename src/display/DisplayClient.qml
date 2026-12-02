import QtQuick
import Quickshell.Io

// IPC bridge to DisplayController.py: polls display inventory, serializes
// layout actions, queues mutations during reads, and exposes preview state.
Item {
  id: client

  // ---- Connection & preview state ----
  property bool watching: false
  property bool initialized: false
  property string operation: ""
  property var queued: null
  property var status: ({displays: [], generation: "", pending: null})
  property string error: ""
  readonly property bool confirming: !!status.pending
  readonly property bool busy: !!queued || (operation !== "" && operation !== "inventory")
  readonly property bool holding: confirming || busy

  // ---- IPC request dispatch ----
  // Sends an action to DisplayController.py, queueing non-inventory actions
  // if a background inventory poll is already in flight.
  function send(action, fields) {
    if (operation) {
      // A user action arriving during a read should run as soon as it ends.
      if (operation === "inventory" && action !== "inventory")
        queued = {action: action, fields: fields}
      return
    }
    const helper = decodeURIComponent(Qt.resolvedUrl("DisplayController.py").toString().replace(/^file:\/\//, ""))
    operation = action
    request.command = ["python3", helper, "request", JSON.stringify(Object.assign({action: action}, fields))]
    request.running = true
  }

  // ---- Polling & lifecycle ----
  // Keep watching during confirmation even if this window is temporarily
  // unmapped while Wayland removes the output hosting it.
  Timer {
    interval: 500
    repeat: true
    running: client.watching || client.holding
    onTriggered: client.send("inventory")
  }
  onWatchingChanged: if (watching && initialized) send("inventory")
  Component.onCompleted: {
    initialized = true
    // A restarted shell can reattach to an independently running preview.
    send("inventory")
  }

  // ---- Helper process reply handler ----
  Process {
    id: request
    stdout: StdioCollector {}
    onExited: {
      let reply
      try { reply = JSON.parse(stdout.text) } catch (e) { reply = {} }
      if (Array.isArray(reply.displays))
        client.status = reply
      if (reply.error || !Array.isArray(reply.displays))
        client.error = reply.error || "Display controller is unavailable."
      else if (client.operation !== "inventory" || client.error === "Display controller is unavailable.")
        client.error = ""
      client.operation = ""
      if (client.queued) {
        client.send(client.queued.action, client.queued.fields)
        client.queued = null
      }
    }
  }
}
