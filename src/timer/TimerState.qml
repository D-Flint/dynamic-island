import QtQuick
import Quickshell
import Quickshell.Io

// One local timer. A persisted wall-clock deadline survives shell restarts and
// suspend; ticks only refresh the presentation, never subtract from a counter.
Item {
  id: timer
  required property var hub
  // Persisted phase/deadline fields and derived display, progress fraction, and end-time properties.
  property bool ready: false
  property bool storageFailed: false
  property string phase: "idle"
  property real deadline: 0
  property real pausedMilliseconds: 0
  property int totalSeconds: 1500
  property int minutes: 25
  property string label: ""
  property real clock: Date.now()
  readonly property bool active: phase === "running" || phase === "paused"
  readonly property bool paused: phase === "paused"
  readonly property real remainingMilliseconds: phase === "running" ? Math.max(0, deadline - clock) : paused ? pausedMilliseconds : 0
  readonly property int remainingSeconds: Math.ceil(remainingMilliseconds / 1000)
  readonly property real fraction: Math.max(0, Math.min(1, remainingMilliseconds / (totalSeconds * 1000)))
  readonly property string displayTime: formatTime(remainingSeconds)
  readonly property string endTime: phase === "running" ? new Date(deadline).toLocaleTimeString(Qt.locale(hub.timerLocale), "HH:mm") : ""
  // Time formatting, control-character label sanitization, and JSON state persistence.
  function formatTime(seconds) {
    var s = Math.max(0, Math.ceil(seconds))
    var h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60
    function pad(n) { return n < 10 ? "0" + n : String(n) }
    return h ? h + ":" + pad(m) + ":" + pad(s % 60) : Math.floor(s / 60) + ":" + pad(s % 60)
  }
  function cleanLabel(value) {
    return typeof value === "string" ? value.replace(/[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]/g, " ").slice(0, 60).trim() : ""
  }
  function save() {
    stateFile.setText(JSON.stringify({version: 1, phase: phase, deadline: deadline,
      pausedMilliseconds: pausedMilliseconds, totalSeconds: totalSeconds,
      minutes: minutes, label: label}) + "\n")
  }
  // State machine transitions for configuring, starting, pausing, resuming, canceling, and completing.
  function setMinutes(value) {
    if (!ready || active || !isFinite(value)) return false
    minutes = Math.round(Math.max(1, Math.min(1440, value)))
    save(); return true
  }
  function setLabel(value) {
    if (!ready || active) return
    label = cleanLabel(value); save()
  }
  function start() {
    if (!ready || active) return false
    totalSeconds = minutes * 60; clock = Date.now()
    pausedMilliseconds = 0; deadline = clock + totalSeconds * 1000
    phase = "running"; save(); return true
  }
  function pause() {
    if (phase !== "running") return false
    clock = Date.now()
    if (clock >= deadline) { complete(); return false }
    pausedMilliseconds = deadline - clock; deadline = 0
    phase = "paused"; save(); return true
  }
  function resume() {
    if (!paused) return false
    clock = Date.now(); deadline = clock + pausedMilliseconds
    pausedMilliseconds = 0; phase = "running"; save(); return true
  }
  function cancel() {
    if (!active) return false
    phase = "idle"; deadline = 0; pausedMilliseconds = 0; save(); return true
  }
  function complete() {
    if (phase !== "running") return
    phase = "completed"; deadline = 0; pausedMilliseconds = 0
    // Persist the completed receipt before dispatch, so reloads do not repeat it.
    save()
    notification.command = ["notify-send", "--app-name=Dynamic Island", "--icon=alarm-symbolic",
      "--urgency=normal", "--", hub.tr("timerFinished"), label || hub.tr("timerFinishedBody")]
    notification.running = true
  }
  // Periodic clock refresh while running and desktop notification runner on completion.
  Timer {
    interval: 250; repeat: true; running: timer.ready && timer.phase === "running"
    onTriggered: { timer.clock = Date.now(); if (timer.clock >= timer.deadline) timer.complete() }
  }
  Process { id: notification }
  // Load and validate persisted timer JSON on startup and write atomic state updates.
  FileView {
    id: stateFile
    path: Quickshell.env("HOME") + "/.local/state/omarchy/island-timer.json"
    atomicWrites: true; printErrors: false
    onSaveFailed: timer.storageFailed = true
    onSaved: timer.storageFailed = false
    onLoaded: {
      if (timer.ready) return
      try {
        var s = JSON.parse(text())
        if (s.version === 1) {
          if (typeof s.minutes === "number" && isFinite(s.minutes)) timer.minutes = Math.round(Math.max(1, Math.min(1440, s.minutes)))
          timer.label = timer.cleanLabel(s.label)
          if (typeof s.totalSeconds === "number" && isFinite(s.totalSeconds) && s.totalSeconds >= 60 && s.totalSeconds <= 86400) {
            timer.totalSeconds = Math.round(s.totalSeconds)
            if (s.phase === "running" && typeof s.deadline === "number" && isFinite(s.deadline) && s.deadline > 0 && s.deadline <= Date.now() + 86400000) {
              timer.deadline = s.deadline; timer.phase = "running"
            } else if (s.phase === "paused" && typeof s.pausedMilliseconds === "number" && isFinite(s.pausedMilliseconds) && s.pausedMilliseconds > 0 && s.pausedMilliseconds <= timer.totalSeconds * 1000) {
              timer.pausedMilliseconds = s.pausedMilliseconds; timer.phase = "paused"
            } else if (s.phase === "completed") timer.phase = "completed"
          }
        }
      } catch (e) { /* Missing/invalid saved data leaves the timer inactive. */ }
      timer.clock = Date.now(); timer.ready = true
      if (timer.phase === "running" && timer.clock >= timer.deadline) timer.complete()
    }
    onLoadFailed: timer.ready = true
  }
}
