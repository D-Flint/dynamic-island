// Qt Quick test suite for HardwareClient IPC lifecycle, RGB throttling, snapshot merging, receipts, and telemetry polling.
import QtQuick
import QtTest
import "../.." as Island

TestCase {
  id: test
  name: "HardwareClient"
  width: 200; height: 200
  visible: true; when: windowShown

  property var client: null
  property var process: null
  property var telemetry: null
  property var telemetryTimer: null
  property var hardwareState: null
  property int curveReloadCount: 0
  property var importedCurves: []
  property int slashSettledCount: 0

  // Factory instantiating HardwareClient with short test intervals and signal counters.
  Component {
    id: clientComponent
    Island.HardwareClient {
      keyboardThrottleMs: 25
      telemetryIntervalMs: 60
      confirmTimeoutMs: 40
      tr: function(key) {
        const table = {
          hardwareCopied: "Copied!",
          hardwareCurveLoaded: "Curve loaded!",
          hardwarePresetSaved: "Saved: %1",
          hardwareSaved: "Saved backup!",
          hardwareFailed: "Bridge failed"
        }
        return table[key] || key
      }
      onCurveReloaded: test.curveReloadCount += 1
      onCurveImported: function(curve) {
        const next = test.importedCurves.slice()
        next.push(curve)
        test.importedCurves = next
      }
      onSlashSettled: test.slashSettledCount += 1
    }
  }

  // Helper builders and mock Process completion drivers for deterministic client testing.
  function makePoints(baseTemp) {
    const out = []
    for (let i = 0; i < 8; i++) out.push({temp: baseTemp + i * 8, pwm: 20 + i * 30})
    return out
  }

  // Create a fresh client instance with default ASUS hardware fixture state before each test.
  function init() {
    curveReloadCount = 0
    importedCurves = []
    slashSettledCount = 0
    hardwareState = {
      effect: "Breathe",
      effects: ["Static", "Breathe", "Pulse", "Rainbow cycle", "Rainbow wave"],
      rgb: [255, 0, 255],
      rgb2: [29, 84, 182],
      brightness: 3,
      speed: "High",
      activeProfile: "Balanced",
      profiles: {
        Balanced: {
          CPU: {enabled: false, points: makePoints(30)},
          GPU: {enabled: false, points: makePoints(35)}
        },
        Quiet: {
          CPU: {enabled: true, points: makePoints(32)}
        }
      },
      slash: {enabled: false, brightness: 128, mode: "Bounce", modes: ["Static", "Bounce"]},
      cpuTemp: 48,
      rpm: {CPU: 1400, GPU: 0}
    }
    client = clientComponent.createObject(test)
    verify(client !== null)
    process = findChild(client, "testHardwareProcess")
    telemetry = findChild(client, "hardware.telemetryRequest")
    telemetryTimer = findChild(client, "hardware.telemetryTimer")
    verify(process !== null && telemetry !== null && telemetryTimer !== null)
    verify(!process.running)
    verify(!telemetry.running)
    verify(!telemetryTimer.running)
  }

  // Tear down the HardwareClient instance cleanly after each test.
  function cleanup() {
    if (client) {
      client.destroy()
      client = null
      wait(0)
    }
  }

  function finishProcess(proc, payload, code = 0) {
    proc.stdout.text = typeof payload === "string" ? payload : JSON.stringify(payload)
    proc.running = false
    proc.exited(code, 0)
  }

  function readPayload(expectedAction) {
    tryCompare(process, "running", true)
    const payload = JSON.parse(process.command[2])
    if (expectedAction !== undefined) compare(payload.action, expectedAction)
    return payload
  }

  function activateAndSeed(stateOverride) {
    const initial = stateOverride || hardwareState
    client.active = true
    readPayload("status")
    compare(client.submitState("reload"), "idle")
    finishProcess(process, {ok: true, state: initial})
    compare(client.ready, true)
    compare(client.busy, false)
  }

  // Verify inactive guard, initial status read, reopen queueing, and stale brightness clearing.
  function test_initial_status_and_reopen_lifecycle() {
    // Inactive client starts no process; activation starts silent status read.
    compare(client.ready, false)
    compare(client.staticBrightness, 67)
    client.setColor(0, [10, 20, 30])
    verify(!client.keyboardQueued)

    activateAndSeed({
      effect: "Static",
      effects: ["Static", "Breathe"],
      rgb: [255, 0, 0],
      rgb2: [0, 0, 0],
      brightness: 3,
      brightnessPercent: 37,
      speed: "Med",
      activeProfile: "Balanced",
      profiles: hardwareState.profiles,
      slash: hardwareState.slash
    })
    compare(client.staticBrightness, 37)
    compare(client.submitState("reload"), "idle")
    compare(curveReloadCount, 1)

    // Reopening while busy does not start a duplicate status read or drop queued RGB.
    client.setColor(0, [0, 255, 0])
    verify(client.busy)
    client.active = false
    client.active = true
    verify(!process.running)
    const rgbPayload = readPayload("rgb")
    compare(rgbPayload.rgb, [0, 255, 0])
    finishProcess(process, {ok: true, state: {effect: "Static", rgb: [0, 255, 0], rgb2: [0, 0, 0], brightness: 3, brightnessPercent: 37, speed: "Med"}})

    // Reopening when idle triggers silent status and clears stale brightnessPercent on external change.
    client.active = false
    client.active = true
    readPayload("status")
    compare(client.submitState("reload"), "idle")
    finishProcess(process, {
      ok: true,
      state: {
        effect: "Static",
        effects: ["Static", "Breathe"],
        rgb: [94, 0, 47],
        rgb2: [0, 0, 0],
        brightness: 2,
        speed: "Med",
        activeProfile: "Balanced",
        profiles: hardwareState.profiles,
        slash: hardwareState.slash
      }
    })
    compare(client.rgb, [94, 0, 47])
    compare(client.selectedBrightnessPercent, -1)
    compare(client.staticBrightness, 67)
  }

  // Verify RGB channel edits coalesce, preserve in-flight drafts, and support retry after write failures.
  function test_rgb_throttle_queueing_and_retry() {
    activateAndSeed()
    compare(client.keyboardControlsEnabled, true)

    // Rapid edits coalesce into a single throttled RGB payload.
    client.editChannel(0, 0, 100)
    client.editChannel(0, 1, 150)
    client.setColor(1, [10, 20, 30])
    verify(client.keyboardQueued)
    verify(client.busy)
    verify(!process.running)

    const first = readPayload("rgb")
    compare(first.rgb, [100, 150, 255])
    compare(first.rgb2, [10, 20, 30])
    compare(client.keyboardControlsEnabled, true)
    compare(client.submitState("rgb"), "loading")

    // A newer edit while an RGB write is in flight stays queued and is not overwritten by old ack.
    client.editChannel(0, 2, 42)
    verify(client.keyboardQueued)
    finishProcess(process, {
      ok: true,
      state: {effect: "Breathe", rgb: [100, 150, 255], rgb2: [10, 20, 30], brightness: 3, speed: "High"}
    })
    compare(client.rgb, [100, 150, 42])

    const second = readPayload("rgb")
    compare(second.rgb, [100, 150, 42])
    finishProcess(process, {ok: false, error: "ASUS write failed"}, 1)
    compare(client.error, "ASUS write failed")
    compare(client.canRetryKeyboard, true)
    compare(client.submitState("rgb"), "idle")
    compare(client.rgb, [100, 150, 42])

    // Explicit applyKeyboard retries the preserved draft.
    client.applyKeyboard()
    const retry = readPayload("rgb")
    compare(retry, second)
    finishProcess(process, {
      ok: true,
      state: {effect: "Breathe", rgb: [100, 150, 42], rgb2: [10, 20, 30], brightness: 3, speed: "High"}
    })
    compare(client.error, "")
    compare(client.canRetryKeyboard, false)
  }

  // Verify brightness percent mapping between Static lighting and native animated effect levels.
  function test_static_to_animated_brightness_transitions() {
    activateAndSeed({
      effect: "Static",
      effects: ["Static", "Breathe"],
      rgb: [255, 0, 255],
      rgb2: [0, 0, 0],
      brightness: 2,
      speed: "Med",
      activeProfile: "Balanced",
      profiles: {}
    })
    // Native level 2 falls back to 67% until user picks a percentage.
    compare(client.selectedBrightnessPercent, -1)
    compare(client.staticBrightness, 67)

    // Choosing 0% sends brightness 0 and brightnessPercent 0.
    client.setStaticBrightness(0)
    const zeroPayload = readPayload("rgb")
    compare(zeroPayload.brightness, 0)
    compare(zeroPayload.brightnessPercent, 0)
    finishProcess(process, {ok: true, state: {effect: "Static", rgb: [255, 0, 255], rgb2: [0, 0, 0], brightness: 0, brightnessPercent: 0, speed: "Med"}})
    compare(client.staticBrightness, 0)

    // Choosing 37% sends brightness 3 and brightnessPercent 37.
    client.setStaticBrightness(37)
    const pctPayload = readPayload("rgb")
    compare(pctPayload.brightness, 3)
    compare(pctPayload.brightnessPercent, 37)
    finishProcess(process, {ok: true, state: {effect: "Static", rgb: [255, 0, 255], rgb2: [0, 0, 0], brightness: 3, brightnessPercent: 37, speed: "Med"}})
    compare(client.snapshot.brightnessPercent, 37)

    // Switching to an animation rounds 37% -> 1, drops brightnessPercent, and sends unscaled rgb.
    client.selectEffect("Breathe")
    const animPayload = readPayload("rgb")
    compare(animPayload.effect, "Breathe")
    compare(animPayload.brightness, 1)
    compare(animPayload.rgb, [255, 0, 255])
    verify(animPayload.brightnessPercent === undefined)
    finishProcess(process, {ok: true, state: {effect: "Breathe", rgb: [255, 0, 255], rgb2: [0, 0, 0], brightness: 1, speed: "Med"}})
    compare(client.selectedBrightnessPercent, -1)
    compare(client.snapshot.brightnessPercent, undefined)

    // Adjusting animated speed/brightness uses native values.
    client.setSpeed("Low")
    const speedPayload = readPayload("rgb")
    compare(speedPayload.speed, "Low")
    finishProcess(process, {ok: true, state: {effect: "Breathe", rgb: [255, 0, 255], rgb2: [0, 0, 0], brightness: 1, speed: "Low"}})

    // Switching back to Static restores native fallback percentage (33%) until chosen.
    client.selectEffect("Static")
    const staticAgain = readPayload("rgb")
    compare(staticAgain.effect, "Static")
    compare(staticAgain.brightness, 1)
    verify(staticAgain.brightnessPercent === undefined)
    finishProcess(process, {ok: true, state: {effect: "Static", rgb: [255, 0, 255], rgb2: [0, 0, 0], brightness: 1, speed: "Low"}})
    compare(client.staticBrightness, 33)
  }

  // Verify partial RGB, Slash, curve, and import replies update only their owned snapshot slices.
  function test_partial_snapshot_merging() {
    activateAndSeed({
      effect: "Static",
      effects: ["Static", "Breathe"],
      rgb: [255, 0, 255],
      rgb2: [29, 84, 182],
      brightness: 3,
      brightnessPercent: 50,
      speed: "High",
      activeProfile: "Balanced",
      profiles: hardwareState.profiles,
      slash: hardwareState.slash,
      cpuTemp: 50,
      rpm: {CPU: 1600, GPU: 0}
    })
    compare(curveReloadCount, 1)

    // RGB readback updates keyboard fields & clears brightnessPercent without touching Slash/fans/telemetry or emitting curveReloaded.
    client.selectEffect("Breathe")
    readPayload("rgb")
    finishProcess(process, {
      ok: true,
      state: {effect: "Breathe", rgb: [255, 0, 255], rgb2: [29, 84, 182], brightness: 2, speed: "High"}
    })
    compare(curveReloadCount, 1)
    compare(client.snapshot.brightnessPercent, undefined)
    compare(client.snapshot.slash, hardwareState.slash)
    compare(client.snapshot.profiles, hardwareState.profiles)
    compare(client.snapshot.cpuTemp, 50)
    compare(client.snapshot.rpm.CPU, 1600)

    // Slash readback updates only slash without emitting curveReloaded or clobbering keyboard state.
    client.setSlash("enabled", true, false)
    readPayload("slash")
    finishProcess(process, {
      ok: true,
      slash: {enabled: true, brightness: 128, mode: "Bounce", modes: ["Static", "Bounce"]}
    })
    compare(curveReloadCount, 1)
    compare(client.slash.enabled, true)
    compare(client.effect, "Breathe")
    compare(client.snapshot.profiles, hardwareState.profiles)

    // Curve and firmware updates replace snapshot and emit curveReloaded.
    client.applyCurve("Balanced", "CPU", makePoints(31), true)
    readPayload("curve")
    const updatedState = Object.assign({}, hardwareState, {effect: "Breathe", brightness: 2})
    finishProcess(process, {ok: true, state: updatedState, backup: "/tmp/b.json"})
    compare(curveReloadCount, 2)

    // Paste/load emit curveImported without replacing snapshot.
    const imported = {points: makePoints(25), enabled: true}
    client.transferCurve("paste", "Balanced", "CPU", makePoints(31), true)
    readPayload("paste")
    finishProcess(process, {ok: true, curve: imported})
    compare(importedCurves.length, 1)
    compare(importedCurves[0].points[0].temp, 25)
    compare(client.snapshot.activeProfile, "Balanced")
  }

  // Verify submitState transitions, confirmation timeouts, receipts, and error/deactivation cancellation.
  function test_unified_receipt_lifecycle_and_cancellation() {
    // Verify production confirmation durations.
    compare(client.confirmDuration("curve"), 1800)
    compare(client.confirmDuration("firmware"), 1800)
    compare(client.confirmDuration("reload"), 1400)
    compare(client.confirmDuration("copy"), 1400)
    compare(client.confirmDuration("paste"), 1400)
    compare(client.confirmDuration("save"), 1400)
    compare(client.confirmDuration("load"), 1400)
    compare(client.confirmDuration("slash.enabled"), 1200)
    compare(client.confirmDuration("slash.mode"), 1200)
    compare(client.confirmDuration("slash.brightness"), 1200)
    compare(client.confirmDuration("rgb"), 0)
    compare(client.confirmDuration(""), 0)

    activateAndSeed()

    // Explicit reload transitions idle -> loading -> success -> idle.
    client.reload()
    compare(client.submitState("reload"), "loading")
    readPayload("status")
    finishProcess(process, {ok: true, state: hardwareState})
    compare(client.submitState("reload"), "success")
    tryCompare(client, "confirmedKey", "", 500)
    compare(client.submitState("reload"), "idle")

    // Curve apply confirms + sets receipt; clearConfirmation cancels without touching pending.
    client.applyCurve("Balanced", "CPU", makePoints(30), false)
    compare(client.submitState("curve"), "loading")
    readPayload("curve")
    finishProcess(process, {ok: true, state: hardwareState, backup: "/tmp/curve.json"})
    compare(client.submitState("curve"), "success")
    compare(client.receipt, "Saved backup!")
    client.clearConfirmation()
    compare(client.submitState("curve"), "idle")

    // Copy -> immediate Save replaces confirmation cleanly and formats savedPath.
    client.transferCurve("copy", "Balanced", "CPU", makePoints(30), false)
    compare(client.submitState("copy"), "loading")
    readPayload("copy")
    finishProcess(process, {ok: true})
    compare(client.submitState("copy"), "success")
    compare(client.receipt, "Copied!")

    client.transferCurve("save", "Balanced", "CPU", makePoints(30), false)
    compare(client.submitState("copy"), "idle")
    compare(client.submitState("save"), "loading")
    readPayload("save")
    finishProcess(process, {ok: true, savedPath: "/tmp/Balanced-CPU.json"})
    compare(client.submitState("save"), "success")
    compare(client.receipt, "Saved: /tmp/Balanced-CPU.json")

    // Slash brightness instant step vs failure clears confirmation and emits slashSettled.
    client.setSlash("brightness", 150, true)
    compare(client.submitState("slash.brightness"), "loading")
    compare(client.confirmedInstant, true)
    compare(client.canRetryKeyboard, false)
    readPayload("slash")
    finishProcess(process, {ok: true, slash: {enabled: true, brightness: 150, mode: "Bounce", modes: ["Static", "Bounce"]}})
    compare(slashSettledCount, 1)
    compare(client.submitState("slash.brightness"), "success")
    compare(client.confirmedInstant, true)

    // Deactivating cancels active confirmation cleanly.
    client.active = false
    compare(client.submitState("slash.brightness"), "idle")
    compare(client.confirmedInstant, false)
    activateAndSeed()

    // Error response and malformed JSON cancel transient state and emit slashSettled on slash failure.
    client.setSlash("enabled", true, false)
    compare(client.submitState("slash.enabled"), "loading")
    readPayload("slash")
    finishProcess(process, {ok: false, error: "slash failed"}, 1)
    compare(slashSettledCount, 2)
    compare(client.submitState("slash.enabled"), "idle")
    compare(client.error, "slash failed")
    compare(client.canRetryKeyboard, false)

    client.restoreFirmware("Balanced", "CPU")
    compare(client.submitState("firmware"), "loading")
    readPayload("firmware")
    finishProcess(process, "not json", 1)
    compare(client.submitState("firmware"), "idle")
    compare(client.error, "Bridge failed")
  }

  // Verify fan telemetry polling only runs when active, ready, and demanded by the fans view.
  function test_telemetry_demand_gating() {
    // Telemetry stays off while inactive or before ready, even if telemetryDemand is true.
    client.telemetryDemand = true
    verify(!telemetryTimer.running && !telemetry.running)

    client.active = true
    readPayload("status")
    verify(!telemetryTimer.running && !telemetry.running)
    finishProcess(process, {ok: true, state: hardwareState})

    // Once active && ready && telemetryDemand, telemetryTimer triggers immediately,
    // even while a manual reload is in flight.
    tryCompare(telemetry, "running", true, 500)
    verify(telemetryTimer.running)
    compare(JSON.parse(telemetry.command[2]), {action: "telemetry"})
    finishProcess(telemetry, {ok: true, telemetry: {cpuTemp: 55.5, rpm: {CPU: 2100, GPU: 1800}}})
    compare(client.snapshot.cpuTemp, 55.5)
    compare(client.snapshot.rpm.CPU, 2100)
    compare(client.busy, false)
    compare(client.error, "")

    // Malformed telemetry replies are ignored without raising an error.
    tryCompare(telemetry, "running", true, 500)
    finishProcess(telemetry, "broken", 1)
    compare(client.snapshot.cpuTemp, 55.5)
    compare(client.error, "")

    // Dropping demand or deactivating stops polling immediately.
    client.telemetryDemand = false
    verify(!telemetryTimer.running)
    client.telemetryDemand = true
    verify(telemetryTimer.running)
    client.active = false
    verify(!telemetryTimer.running)
  }
}
