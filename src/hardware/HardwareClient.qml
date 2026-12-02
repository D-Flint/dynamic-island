import QtQuick
import Quickshell.Io

// Hardware bridge client: owns Hardware.py process orchestration, 80 ms RGB
// throttling, Static-vs-animated brightness translation, partial snapshot
// merging, telemetry polling demand, and unified action-receipt state.
Item {
  id: client
  // Keep invisible and zero-sized so hosting a default client inside
  // HardwareView's Column adds no spacing and stays out of navigationTargets().
  visible: false
  width: 0
  height: 0

  // ---- Inputs & configuration ----
  property bool active: false
  property bool telemetryDemand: false
  property var tr: function(key) { return key }
  property int keyboardThrottleMs: 80
  property int telemetryIntervalMs: 3000
  // Overrides production confirmation hold durations when > 0 for fast tests.
  property int confirmTimeoutMs: 0
  // Prevents duplicate status reads across Binding setup and Component.onCompleted.
  property bool initialized: false

  // ---- Public state ----
  readonly property string helperPath: decodeURIComponent(Qt.resolvedUrl("Hardware.py").toString().replace(/^file:\/\//, ""))
  property var snapshot: ({})
  property bool ready: false
  property string error: ""
  property string receipt: ""
  readonly property var slash: snapshot.slash
  readonly property var defaultColors: [[255, 0, 0], [0, 0, 0]]
  property string effect: "Static"
  property var rgb: defaultColors[0]
  property var rgb2: defaultColors[1]
  property int brightness: 2
  // Native readback has only four levels (0/33/67/100) until the user picks a percentage.
  property int selectedBrightnessPercent: -1
  readonly property int staticBrightness: selectedBrightnessPercent >= 0
    ? selectedBrightnessPercent : Math.round(brightness * 100 / 3)
  property string speed: "Med"
  property bool keyboardQueued: false
  property string pendingAction: "status"
  property string pendingKey: ""
  property string confirmedKey: ""
  property bool confirmedInstant: false
  readonly property bool requestRunning: request.running
  readonly property bool busy: request.running || keyboardQueued
  // Keep pointer capture and keyboard editing alive during RGB writes.
  readonly property bool keyboardControlsEnabled: !request.running || pendingAction === "rgb"
  readonly property bool canRetryKeyboard: !!error && pendingAction !== "slash"

  // Notify the view when snapshots reload, curves are imported, or Slash writes settle.
  signal curveReloaded()
  signal curveImported(var curve)
  // Emitted after every Slash request settles so the view restores slider bindings.
  signal slashSettled()

  // ---- Unified transient action-receipt state machine ----
  // Single timer replaces per-feature confirmation timers without blocking repeat actions.
  Timer {
    id: confirmTimer
    onTriggered: {
      client.confirmedKey = ""
      client.confirmedInstant = false
    }
  }

  // Per-action inline checkmark hold durations and reactive submitState/reset helpers.
  function confirmDuration(key) {
    if (key === "curve" || key === "firmware") return 1800
    if (key === "reload" || key === "copy" || key === "paste" || key === "save" || key === "load") return 1400
    if (key === "slash.enabled" || key === "slash.mode" || key === "slash.brightness") return 1200
    return 0
  }

  function submitState(key) {
    // Unconditionally read all three properties so QV4 tracks every dependency.
    var running = request.running
    var pending = pendingKey
    var confirmed = confirmedKey
    return running && pending === key ? "loading"
      : confirmed === key ? "success" : "idle"
  }

  function clearConfirmation() {
    confirmTimer.stop()
    confirmedKey = ""
    confirmedInstant = false
  }

  function clearTransient() {
    clearConfirmation()
    pendingKey = ""
  }

  // ---- Helpers & intents ----
  // Localization formatting and partial-vs-full snapshot projection from Hardware.py output.
  function translate(key, arg) {
    var text = tr ? tr(key) : key
    if (arg !== undefined) return text.indexOf("%1") >= 0 ? text.arg(arg) : text
    return text
  }

  function applyState(value, action) {
    // Keyboard writes return verified keyboard fields only; keep Slash, fan
    // profiles, and telemetry intact while dropping cleared Static percentage intent.
    if (action === "rgb") {
      var next = Object.assign({}, snapshot, value)
      if (value.brightnessPercent === undefined) delete next.brightnessPercent
      snapshot = next
    } else {
      snapshot = value
    }
    ready = true
    // Applying one feature must not overwrite an active keyboard draft.
    if ((action === "status" || action === "rgb") && !keyboardQueued) {
      effect = value.effect
      rgb = value.rgb
      rgb2 = value.rgb2
      brightness = value.brightness
      speed = value.speed
      selectedBrightnessPercent = value.brightnessPercent ?? -1
    }
    if (action === "status" || action === "curve" || action === "firmware") {
      curveReloaded()
    }
  }

  // Serialized command dispatch to Hardware.py plus explicit/implicit status reads.
  function send(payload, key, instant) {
    if (request.running) return
    error = ""
    receipt = ""
    clearTransient()
    pendingAction = payload.action
    pendingKey = key || ""
    confirmedInstant = !!instant
    request.command = ["python3", helperPath, JSON.stringify(payload)]
    request.running = true
  }

  function refresh() {
    send({action: "status"}, "", false)
  }

  function reload() {
    send({action: "status"}, "reload", false)
  }

  // Throttled keyboard RGB, effect, speed, and Static-vs-animated brightness queue.
  function queueKeyboard() {
    if (!ready) return
    keyboardQueued = true
    // Throttle rather than debounce so continuous drags keep writing live.
    if (!keyboardUpdate.running) keyboardUpdate.start()
  }

  function flushKeyboard() {
    if (!keyboardQueued || request.running) return
    keyboardQueued = false
    var payload = {
      action: "rgb",
      effect: effect,
      rgb: rgb,
      rgb2: rgb2,
      brightness: brightness,
      speed: speed
    }
    if (effect === "Static" && selectedBrightnessPercent >= 0) {
      payload.brightnessPercent = selectedBrightnessPercent
    }
    send(payload, "rgb", false)
  }

  function applyKeyboard() {
    queueKeyboard()
  }

  function setStaticBrightness(percent) {
    if (selectedBrightnessPercent === percent) return
    selectedBrightnessPercent = percent
    brightness = percent > 0 ? 3 : 0
    queueKeyboard()
  }

  function selectEffect(nextEffect) {
    if (effect === nextEffect) return
    if (effect === "Static" && selectedBrightnessPercent >= 0) {
      // Animated effects use native 0-3 levels and the unscaled picker color.
      brightness = Math.round(selectedBrightnessPercent * 3 / 100)
      selectedBrightnessPercent = -1
    }
    effect = nextEffect
    queueKeyboard()
  }

  function setBrightness(level) {
    if (brightness === level) return
    brightness = level
    queueKeyboard()
  }

  function setSpeed(nextSpeed) {
    if (speed === nextSpeed) return
    speed = nextSpeed
    queueKeyboard()
  }

  function colorChannels(index) {
    return index === 0 ? rgb : rgb2
  }

  function setColor(index, channels) {
    var previous = colorChannels(index)
    if (previous.every(function(value, channel) { return value === channels[channel] })) return
    if (index === 0) rgb = channels
    else rgb2 = channels
    queueKeyboard()
  }

  function editChannel(index, channel, value) {
    var channels = colorChannels(index).slice()
    channels[channel] = value
    setColor(index, channels)
  }

  // Direct one-shot hardware write intents for Slash lid light and fan curves.
  function setSlash(setting, value, instant) {
    if (slash && !busy && slash[setting] !== value) {
      send({action: "slash", setting: setting, value: value}, "slash." + setting, !!instant)
    }
  }

  function applyCurve(profile, fan, points, enabled) {
    send({action: "curve", profile: profile, fan: fan, points: points, enabled: enabled}, "curve", false)
  }

  function restoreFirmware(profile, fan) {
    send({action: "firmware", profile: profile, fan: fan}, "firmware", false)
  }

  function transferCurve(action, profile, fan, points, enabled) {
    send({action: action, profile: profile, fan: fan, points: points, enabled: enabled}, action, false)
  }

  // ---- Lifecycle & processes ----
  // Gate initial status loading on panel activation and throttle live keyboard writes at 80 ms.
  onActiveChanged: {
    if (!initialized) return
    if (!active) clearTransient()
    else if (!busy) refresh()
  }

  Component.onCompleted: {
    initialized = true
    if (active) refresh()
  }

  Timer {
    id: keyboardUpdate
    interval: client.keyboardThrottleMs
    onTriggered: client.flushKeyboard()
  }

  // Main serialized Hardware.py process runner handling JSON results, confirmations, and errors.
  Process {
    id: request
    // Keep default test objectName ("testHardwareProcess") intact for offline tests.
    stdout: StdioCollector {}
    stderr: StdioCollector {}
    onExited: function(exitCode, exitStatus) {
      var finishedAction = client.pendingAction
      var finishedKey = client.pendingKey
      try {
        var result = JSON.parse(stdout.text)
        if (!result.ok) {
          client.clearTransient()
          client.error = result.error
          return
        }
        // Apply state before confirmation so view curveReloaded/curveImported
        // handlers cannot clear the new confirmation key.
        if (result.state) client.applyState(result.state, finishedAction)
        if (result.slash) client.snapshot = Object.assign({}, client.snapshot, {slash: result.slash})
        if (result.curve) client.curveImported(result.curve)

        client.pendingKey = ""
        var duration = client.confirmDuration(finishedKey)
        if (duration > 0) {
          client.confirmedKey = finishedKey
          confirmTimer.interval = client.confirmTimeoutMs > 0 ? client.confirmTimeoutMs : duration
          confirmTimer.restart()
        } else {
          client.confirmedKey = ""
          client.confirmedInstant = false
        }

        if (finishedAction === "copy") client.receipt = client.translate("hardwareCopied")
        if (finishedAction === "paste" || finishedAction === "load") client.receipt = client.translate("hardwareCurveLoaded")
        if (result.savedPath) client.receipt = client.translate("hardwarePresetSaved", result.savedPath)
        if (result.backup && finishedAction !== "rgb") client.receipt = client.translate("hardwareSaved")
      } catch (e) {
        client.clearTransient()
        client.error = client.translate("hardwareFailed")
      } finally {
        client.pendingKey = ""
        if (finishedAction === "slash") client.slashSettled()
        // Acknowledging an older write must not discard newer slider values.
        Qt.callLater(function() { if (!keyboardUpdate.running) client.flushKeyboard() })
      }
    }
  }

  // Sensor reads must not disable fields, interrupt a drag, or block Apply.
  // This process only reads sysfs; ASUS writes remain serialized in request.
  Process {
    id: telemetryRequest
    objectName: "hardware.telemetryRequest"
    command: ["python3", client.helperPath, '{"action":"telemetry"}']
    stdout: StdioCollector {}
    onExited: {
      try {
        var result = JSON.parse(stdout.text)
        if (result.ok && result.telemetry) {
          client.snapshot = Object.assign({}, client.snapshot, result.telemetry)
        }
      } catch (e) {}
    }
  }

  Timer {
    // Fans is the sole consumer. Read immediately on entry, then while visible.
    id: telemetryTimer
    objectName: "hardware.telemetryTimer"
    interval: client.telemetryIntervalMs
    repeat: true
    triggeredOnStart: true
    running: client.active && client.ready && client.telemetryDemand
    onTriggered: if (!telemetryRequest.running) telemetryRequest.running = true
  }
}
