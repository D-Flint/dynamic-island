import QtQuick
import QtTest
import "../.." as Island

TestCase {
  id: test
  name: "KeyboardColor"
  width: 440; height: 860
  visible: true; when: windowShown
  property var hardwareState
  QtObject {
    id: hub
    property color ink: "#f0f0f0"
    property color mutedInk: "#b7b7b7"
    property color accent: "#cacaca"
    property bool motionEnabled: false
    property bool instantPanelChange: false
    function tr(key) {
      const formats = {hardwareReadings: "CPU %1, %2 RPM", hardwareActiveProfile: "Profile %1",
        hardwareSelectedPoint: "Point %1 of %2", hardwarePointValue: "Point %1, %2°C, %3% fan duty", hardwarePickColorName: "Pick %1",
        hardwareEffectChoice: "Lighting effect, %1", hardwareSlashModeChoice: "Slash light animation, %1",
        hardwareResetColorName: "Reset %1", hardwarePickColor: "Edit color", hardwareResetColor: "Reset color",
        hardwarePercent: "%1%"}
      return formats[key] || key
    }
    function revealFocus(item) {}
    function withoutPanelMotion(fn) {
      instantPanelChange = true
      try { fn() } finally { instantPanelChange = false }
    }
  }
  Rectangle {
    color: "#161616"; anchors.fill: parent
    Island.HardwareView { id: view; x: 12; y: 12; width: 416; hub: hub }
  }
  function target(name) { return findChild(view, "hardware." + name) }
  function reply(state = hardwareState) {
    process.stdout.text = JSON.stringify({ok: true, state: state})
    process.running = false
    process.exited(0, 0)
  }
  property var process
  function init() {
    process = findChild(view, "testHardwareProcess")
    hardwareState = {
      effect: "Breathe", effects: ["Static", "Breathe", "Pulse", "Rainbow cycle", "Rainbow wave"],
      rgb: [255, 0, 255], rgb2: [29, 84, 182], brightness: 3, speed: "High",
      activeProfile: "Balanced", profiles: {}
    }
    view.section = "keyboard"
    view.effectChoicesOpen = false
    view.openColorPicker = -1
    view.send({action: "status"})
    reply()
    wait(0)
  }
  function cleanup() {
    if (process.running) reply()
    tryCompare(view, "busy", false)
    target("telemetryRequest").running = false
  }
  function readWrite() {
    tryCompare(process, "running", true)
    var payload = JSON.parse(process.command[2])
    compare(payload.action, "rgb")
    return payload
  }
  function apply(payload) {
    // The bridge drops verified percentage intent when a native write succeeds.
    delete hardwareState.brightnessPercent
    hardwareState = Object.assign({}, hardwareState, payload)
    const lighting = Object.assign({}, payload)
    delete lighting.action
    reply(lighting)
  }
  function enterHex(field, value, finish) {
    field.forceActiveFocus()
    keyClick(Qt.Key_A, Qt.ControlModifier)
    for (const character of value) keyClick(character)
    keyClick(finish)
  }
  function staticLighting(percent) {
    hardwareState.effect = "Static"
    hardwareState.brightnessPercent = percent
    view.loadState(hardwareState, "status")
  }
  function test_static_brightness_presets_and_exact_entry() {
    staticLighting(66)
    verify(!target("brightness.1").visible)
    const slider = target("brightness.slider")
    const field = target("brightness.percent.input")
    verify(waitForRendering(slider))
    for (const percent of [20, 40, 60, 80, 100]) {
      const preset = target("brightness.preset." + percent)
      mouseClick(preset)
      const payload = readWrite()
      compare(payload.brightnessPercent, percent)
      compare(payload.brightness, 3)
      apply(payload)
      compare(slider.value, percent)
      compare(field.text, String(percent))
      verify(preset.selected)
    }
    for (const percent of [37, 0, 100]) {
      enterHex(field, String(percent), Qt.Key_Return)
      const payload = readWrite()
      compare(payload.brightnessPercent, percent)
      compare(payload.brightness, percent ? 3 : 0)
      compare(payload.rgb, [255, 0, 255])
      apply(payload)
      compare(slider.value, percent)
      compare(target("picker.0.hex.input").text, "#FF00FF")
    }
    enterHex(field, "101", Qt.Key_Return)
    compare(field.text, "100")
    verify(!view.busy)
  }
  function test_static_brightness_drag_arrows_latest_edit_and_retry() {
    staticLighting(37)
    hardwareState.slash = {enabled: true, brightness: 128, mode: "Bounce"}
    hardwareState.profiles = {Balanced: {CPU: {enabled: false, points: [{temp: 30, pwm: 12}]}}}
    hardwareState.cpuTemp = 50
    hardwareState.rpm = {CPU: 1600}
    view.loadState(hardwareState, "status")
    view.curveDirty = true
    const slider = target("brightness.slider")
    verify(waitForRendering(slider))
    slider.forceActiveFocus()
    keyClick(Qt.Key_Right)
    const first = readWrite()
    compare(first.brightnessPercent, 38)

    mousePress(slider, slider.width * 0.38, slider.height / 2)
    mouseMove(slider, slider.width * 0.74, slider.height / 2)
    verify(slider.pressed && slider.enabled)
    const latest = view.staticBrightness
    verify(latest > 65)
    apply(first)
    compare(view.staticBrightness, latest)
    const second = readWrite()
    compare(second.brightnessPercent, latest)
    verify(slider.pressed)
    mouseRelease(slider, slider.width * 0.74, slider.height / 2)
    process.stdout.text = JSON.stringify({ok: false, error: "ASUS write failed"})
    process.running = false
    process.exited(1, 0)
    compare(view.error, "ASUS write failed")
    compare(view.staticBrightness, latest)
    const retryButton = target("applyRgb")
    verify(waitForRendering(retryButton))
    mouseClick(retryButton)
    const retry = readWrite()
    compare(retry, second)
    apply(retry)
    compare(view.error, "")
    verify(view.curveDirty)
    compare(view.slash, hardwareState.slash)
    compare(view.snapshot.profiles, hardwareState.profiles)
    compare(view.snapshot.cpuTemp, 50)
    compare(view.snapshot.rpm.CPU, 1600)
  }
  function test_static_brightness_effect_switch_and_reopen() {
    staticLighting(37)
    target("effect").activate()
    target("effect.Breathe").activate()
    const animated = readWrite()
    compare(animated.brightness, 1)
    compare(animated.rgb, [255, 0, 255])
    verify(animated.brightnessPercent === undefined)
    apply(animated)
    verify(target("brightness.1").selected)
    verify(!target("brightness.slider").visible)
    compare(view.snapshot.brightnessPercent, undefined)

    target("effect").activate()
    target("effect.Static").activate()
    apply(readWrite())
    compare(view.staticBrightness, 33)
    enterHex(target("brightness.percent.input"), "61", Qt.Key_Tab)
    apply(readWrite())
    compare(view.staticBrightness, 61)

    view.visible = false
    // External controller sets a native brightness and a new primary color.
    delete hardwareState.brightnessPercent
    hardwareState.brightness = 2
    hardwareState.rgb = [94, 0, 47]
    view.visible = true
    tryCompare(process, "running", true)
    compare(JSON.parse(process.command[2]).action, "status")
    reply()
    compare(view.staticBrightness, 67)
    compare(target("picker.0.hex.input").text, "#5E002F")
  }
  function test_tabs_keep_their_outline_without_a_fill() {
    const keyboard = target("keyboard")
    const fans = target("fans")
    view.forceActiveFocus()

    const inactiveOutline = String(fans.border.color)
    compare(keyboard.border.width, 1)
    compare(fans.border.width, 1)
    compare(target("slash").border.width, 1)
    compare(keyboard.border.color, hub.accent)
    verify(fans.border.color.a > 0)
    verify(inactiveOutline !== String(hub.accent))
    compare(keyboard.color.a, 0)

    // Hover and selection preserve the glass through the tab interior.
    mouseMove(fans)
    compare(fans.color.a, 0)
    mouseClick(fans)
    compare(view.section, "fans")
    compare(fans.color.a, 0)
    compare(fans.border.color, hub.accent)
    compare(String(keyboard.border.color), inactiveOutline)
    compare(keyboard.border.width, 1)

    keyboard.forceActiveFocus()
    compare(keyboard.border.color, hub.ink)
    keyClick(Qt.Key_Return)
    compare(view.section, "keyboard")
    compare(keyboard.color.a, 0)
  }
  function test_fan_telemetry_follows_visible_fans_tab() {
    const telemetry = target("telemetryRequest")
    const poll = target("telemetryTimer")
    verify(!poll.running && !telemetry.running)
    target("slash").activate()
    verify(!poll.running && !telemetry.running)

    // A sensor refresh can start as soon as Fans opens, even during Reload.
    view.send({action: "status"})
    target("fans").activate()
    tryCompare(telemetry, "running", true, 500)
    verify(process.running && poll.running)
    compare(JSON.parse(telemetry.command[2]), {action: "telemetry"})
    reply()
    telemetry.stdout.text = JSON.stringify({ok: true, telemetry: {cpuTemp: 52, rpm: {CPU: 1500}}})
    telemetry.running = false
    telemetry.exited(0, 0)
    compare(view.snapshot.cpuTemp, 52)
    compare(view.snapshot.rpm.CPU, 1500)

    view.visible = false
    verify(!poll.running)
    view.visible = true
    tryCompare(telemetry, "running", true, 500)
    target("keyboard").activate()
    verify(!poll.running)
  }
  function test_slash_controls_apply_only_the_selected_setting() {
    hardwareState.slash = {enabled: false, brightness: 128, mode: "Bounce", modes: ["Static", "Bounce"]}
    view.loadState(hardwareState, "status")
    view.curveDirty = true
    target("slash").activate()
    var power = target("slash.enabled")
    var brightness = target("slash.brightness")
    var mode = target("slash.mode")
    verify(power.visible)
    verify(!power.selected)
    verify(!brightness.enabled)
    verify(!mode.enabled)

    function acknowledge(setting, value) {
      tryCompare(process, "running", true)
      compare(JSON.parse(process.command[2]), {action: "slash", setting: setting, value: value})
      hardwareState.slash[setting] = value
      process.stdout.text = JSON.stringify({ok: true, slash: hardwareState.slash})
      process.running = false
      process.exited(0, 0)
    }

    power.forceActiveFocus()
    keyClick(Qt.Key_Return)
    acknowledge("enabled", true)
    verify(power.selected)

    brightness.forceActiveFocus()
    keyClick(Qt.Key_Right)
    acknowledge("brightness", 129)
    compare(brightness.value, 129)
    // The preview moves during a drag and the hardware write waits for release.
    verify(waitForRendering(brightness))
    mousePress(brightness, brightness.width / 2, brightness.height / 2)
    mouseMove(brightness, brightness.width * 0.7, brightness.height / 2)
    verify(!process.running)
    verify(brightness.value > 129)
    var chosen = brightness.value
    mouseRelease(brightness, brightness.width * 0.7, brightness.height / 2)
    acknowledge("brightness", chosen)
    compare(brightness.value, chosen)

    mode.activate()
    verify(target("slash.mode.Static").visible)
    target("slash.mode.Static").activate()
    acknowledge("mode", "Static")
    verify(!view.slashModesOpen)
    verify(view.curveDirty)
    compare(view.rgb, [255, 0, 255])
  }
  function test_slash_missing_hardware_leaves_other_sections_available() {
    target("slash").activate()
    verify(!target("slash.enabled").visible)
    target("keyboard").activate()
    verify(target("effect").visible)
    verify(!process.running)
  }
  function test_hex_reads_and_sets_both_colors() {
    var primary = target("picker.0.hex.input")
    var secondary = target("picker.1.hex.input")
    compare(primary.text, "#FF00FF")
    compare(secondary.text, "#1D54B6")

    target("pickColor.0").activate()
    enterHex(primary, "#1a2b3c", Qt.Key_Return)
    var first = readWrite()
    compare(first.rgb, [26, 43, 60])
    compare(first.rgb2, [29, 84, 182])
    compare(primary.text, "#1A2B3C")
    apply(first)

    target("pickColor.1").activate()
    enterHex(secondary, "00ff80", Qt.Key_Tab)
    var second = readWrite()
    compare(second.rgb, [26, 43, 60])
    compare(second.rgb2, [0, 255, 128])
    compare(secondary.text, "#00FF80")
    apply(second)

    // Invalid or canceled input keeps the active color and schedules no write.
    target("pickColor.0").activate()
    enterHex(primary, "#11223344", Qt.Key_Return)
    compare(primary.text, "#1A2B3C")
    enterHex(primary, "#12345", Qt.Key_Tab)
    compare(primary.text, "#1A2B3C")
    enterHex(primary, "#ABCDEF", Qt.Key_Escape)
    compare(primary.text, "#1A2B3C")
    verify(!view.busy)
  }
  function test_effect_choices_reveal_and_close_on_selection_or_escape() {
    var effect = target("effect")
    var pulse = target("effect.Pulse")
    verify(effect.visible)
    verify(!pulse.visible)
    effect.forceActiveFocus()
    keyClick(Qt.Key_Return)
    verify(pulse.visible)
    pulse.forceActiveFocus()
    keyClick(Qt.Key_Escape)
    verify(effect.activeFocus)
    verify(!pulse.visible)
    verify(!view.busy)

    keyClick(Qt.Key_Space)
    pulse.forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(view.effect, "Pulse")
    verify(effect.activeFocus)
    verify(!pulse.visible)
    apply(readWrite())
  }
  function test_custom_controls_follow_the_active_color_and_return_focus() {
    var pick = target("pickColor.0")
    var slider = target("slider.0.0")
    var hex = target("picker.0.hex.input")
    verify(!slider.visible && !hex.visible && !target("resetColor.0").visible)
    var collapsedHeight = view.implicitHeight
    var next = pick.nextItemInFocusChain()
    verify(next === target("picker.0.preset.red"))

    pick.activate()
    verify(slider.visible && hex.visible && target("resetColor.0").visible)
    verify(!target("picker.1.hex.input").visible)
    tryVerify(() => view.implicitHeight > collapsedHeight)
    target("color.0.0.input").forceActiveFocus()
    keyClick(Qt.Key_Escape)
    verify(pick.activeFocus)
    verify(!slider.visible)
    tryCompare(view, "implicitHeight", collapsedHeight)

    // Changing tabs clears the editor while retaining the two current colors.
    pick.activate()
    view.section = "fans"
    view.section = "keyboard"
    verify(!hex.visible && !slider.visible)
    compare(view.rgb, [255, 0, 255])
    compare(view.rgb2, [29, 84, 182])
  }
  function test_presets_are_available_without_opening_the_picker() {
    var magenta = target("picker.0.preset.magenta")
    var purple = target("picker.0.preset.purple")
    verify(!target("picker.0.plane").visible)
    verify(magenta.selected)
    verify(waitForRendering(purple))
    mouseClick(purple)
    compare(view.rgb, [128, 0, 255])
    compare(target("picker.0.hex.input").text, "#8000FF")
    verify(purple.selected)
    verify(!magenta.selected)
    verify(!target("picker.0.plane").visible)
    apply(readWrite())

    // The secondary palette uses the same choices and writes only that color.
    var white = target("picker.1.preset.white")
    white.forceActiveFocus()
    keyClick(Qt.Key_Space)
    var payload = readWrite()
    compare(payload.rgb, [128, 0, 255])
    compare(payload.rgb2, [255, 255, 255])
    verify(white.selected)
    apply(payload)
  }
  function test_pointer_picker_and_reset_preserve_neighbor_color() {
    var pick = target("pickColor.0")
    var reset = target("resetColor.0")
    mouseClick(pick)
    var plane = target("picker.0.plane")
    var hue = target("picker.0.hue")
    verify(plane.visible)
    verify(!target("picker.1.plane").visible)

    verify(waitForRendering(plane))
    mouseClick(hue, hue.width / 2, hue.height / 2)
    compare(hue.value, 180)
    mousePress(plane, plane.width / 2, plane.height / 2)
    compare(view.rgb, [64, 128, 128])
    compare(target("picker.0.hex.input").text, "#408080")
    // Exercise a newer pointer edit while the first RGB request is in flight.
    var first = readWrite()
    compare(first.rgb, [64, 128, 128])
    mouseMove(plane, plane.width - 1, 0)
    mouseRelease(plane, plane.width - 1, 0)
    var latest = view.rgb
    verify(latest[0] < 3 && latest[1] === 255 && latest[2] === 255)
    apply(first)
    compare(view.rgb, latest)
    apply(readWrite())
    compare(Number(target("color.0.1.input").text), 255)

    mouseClick(reset)
    var restored = readWrite()
    compare(restored.rgb, [255, 0, 0])
    compare(restored.rgb2, [29, 84, 182])
    compare(restored.effect, "Breathe")
    compare(restored.brightness, 3)
    compare(restored.speed, "High")
    apply(restored)
    compare(target("color.0.0.input").text, "255")
    compare(target("color.0.1.input").text, "0")
    compare(target("picker.0.hex.input").text, "#FF0000")
    verify(!reset.enabled)
  }
  function test_keyboard_picker_and_secondary_reset() {
    var pick = target("pickColor.1")
    target("pickColor.0").activate()
    pick.forceActiveFocus()
    keyClick(Qt.Key_Return)
    verify(!target("picker.0.plane").visible)
    var plane = target("picker.1.plane")
    verify(plane.visible)
    plane.forceActiveFocus()
    keyClick(Qt.Key_Up)
    var updated = readWrite()
    compare(updated.rgb, [255, 0, 255])
    verify(updated.rgb2[2] > 182)
    apply(updated)
    keyClick(Qt.Key_Escape)
    verify(!plane.visible)
    verify(pick.activeFocus)

    var reset = target("resetColor.1")
    keyClick(Qt.Key_Return)
    reset.forceActiveFocus()
    keyClick(Qt.Key_Space)
    var restored = readWrite()
    compare(restored.rgb2, [0, 0, 0])
    compare(restored.rgb, [255, 0, 255])
    apply(restored)
    verify(!reset.enabled)
  }
  function test_picker_tracks_numeric_rgb_and_closes_on_effect_change() {
    mouseClick(target("pickColor.0"))
    var picker = target("picker.0")
    var field = target("color.0.2.input")
    field.forceActiveFocus()
    keyClick(Qt.Key_A, Qt.ControlModifier)
    keyClick(Qt.Key_0)
    keyClick(Qt.Key_Tab)
    compare(picker.selectedColor.toString(), "#ff0000")
    compare(target("picker.0.hex.input").text, "#FF0000")
    compare(picker.hue, 0)
    apply(readWrite())

    view.effect = "Rainbow wave"
    compare(view.openColorPicker, -1)
    verify(!view.navigationTargets().targets["hardware.pickColor.0"])
    view.effect = "Pulse"
    verify(target("pickColor.0").visible)
    verify(!target("picker.0.plane").visible)
  }

  function test_curveApplyLoadingToSuccessAndReset() {
    hardwareState.profiles = {Balanced: {CPU: {enabled: false, points: [
      {temp: 30, pwm: 12}, {temp: 40, pwm: 25}, {temp: 50, pwm: 50}, {temp: 60, pwm: 80},
      {temp: 70, pwm: 110}, {temp: 80, pwm: 150}, {temp: 90, pwm: 200}, {temp: 100, pwm: 255}
    ]}}}
    view.send({action: "status"})
    reply()
    view.section = "fans"

    const applyCurve = target("applyCurve")
    const spinner = target("applyCurve.spinner")
    const successMark = target("applyCurve.successMark")
    compare(applyCurve.submitState, "idle")
    verify(waitForRendering(applyCurve))

    // Edit point 0 temperature so the curve becomes dirty, then submit and confirm success.
    view.editPoint(0, 35, 12)
    verify(applyCurve.enabled)
    applyCurve.forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(applyCurve.submitState, "loading")
    compare(applyCurve.text, "hardwareApplying")
    compare(spinner.opacity, 1)
    compare(spinner.scale, 1)

    process.stdout.text = JSON.stringify({ok: true, state: hardwareState, backup: "/tmp/backup.json"})
    process.running = false
    process.exited(0, 0)
    compare(applyCurve.submitState, "success")
    compare(applyCurve.text, "hardwareApplied")
    compare(successMark.opacity, 1)
    compare(successMark.scale, 1)

    // Further edits clear the success confirmation back to idle, and failed writes reset to idle.
    view.editPoint(0, 32, 12)
    compare(applyCurve.submitState, "idle")
    applyCurve.forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(applyCurve.submitState, "loading")
    process.stdout.text = JSON.stringify({ok: false, error: "write failed"})
    process.running = false
    process.exited(0, 0)
    compare(applyCurve.submitState, "idle")

    // Restore keyboard section and settle layout before the next test reads collapsedHeight.
    view.section = "keyboard"
    verify(waitForRendering(view))
  }

  function test_curveTransferCopySaveAndSlashFeedback() {
    hardwareState.slash = {enabled: false, brightness: 128, mode: "Bounce", modes: ["Static", "Bounce"]}
    hardwareState.profiles = {Balanced: {CPU: {enabled: false, points: [
      {temp: 30, pwm: 12}, {temp: 40, pwm: 25}, {temp: 50, pwm: 50}, {temp: 60, pwm: 80},
      {temp: 70, pwm: 110}, {temp: 80, pwm: 150}, {temp: 90, pwm: 200}, {temp: 100, pwm: 255}
    ]}}}
    view.send({action: "status"})
    reply()
    view.section = "fans"

    const copyBtn = target("copy")
    const saveBtn = target("save")
    const copyMark = target("copy.successMark")
    const saveMark = target("save.successMark")
    compare(copyBtn.submitState, "idle")
    verify(waitForRendering(copyBtn))

    // Copy transitions idle -> loading -> success with inline Copied confirmation.
    copyBtn.forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(copyBtn.submitState, "loading")
    process.stdout.text = JSON.stringify({ok: true})
    process.running = false
    process.exited(0, 0)
    compare(copyBtn.submitState, "success")
    compare(copyBtn.text, "hardwareTransferDone.copy")
    compare(copyMark.opacity, 1)

    // Repeat transfer immediately without waiting for the confirmation timer to expire.
    verify(saveBtn.enabled)
    saveBtn.forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(copyBtn.submitState, "idle")
    compare(saveBtn.submitState, "loading")
    process.stdout.text = JSON.stringify({ok: true, savedPath: "/tmp/Balanced-CPU.json"})
    process.running = false
    process.exited(0, 0)
    compare(saveBtn.submitState, "success")
    compare(saveBtn.text, "hardwareTransferDone.save")
    compare(saveMark.opacity, 1)

    // Slash power and mode buttons confirm inline and reset on section switch or failure.
    view.section = "slash"
    compare(saveBtn.submitState, "idle")
    const slashPower = target("slash.enabled")
    const slashMode = target("slash.mode")
    slashPower.forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(slashPower.submitState, "loading")
    hardwareState.slash.enabled = true
    process.stdout.text = JSON.stringify({ok: true, slash: hardwareState.slash})
    process.running = false
    process.exited(0, 0)
    compare(slashPower.submitState, "success")

    slashMode.activate()
    target("slash.mode.Static").activate()
    compare(slashPower.submitState, "idle")
    compare(slashMode.submitState, "loading")
    process.stdout.text = JSON.stringify({ok: false, error: "slash failed"})
    process.running = false
    process.exited(0, 0)
    compare(slashMode.submitState, "idle")

    view.error = ""
    view.receipt = ""
    view.section = "keyboard"
    verify(waitForRendering(view))
  }

  function test_reloadBiosAndSlashBrightnessFeedback() {
    hardwareState.slash = {enabled: true, brightness: 128, mode: "Bounce", modes: ["Static", "Bounce"]}
    hardwareState.profiles = {Balanced: {CPU: {enabled: true, points: [
      {temp: 30, pwm: 12}, {temp: 40, pwm: 25}, {temp: 50, pwm: 50}, {temp: 60, pwm: 80},
      {temp: 70, pwm: 110}, {temp: 80, pwm: 150}, {temp: 90, pwm: 200}, {temp: 100, pwm: 255}
    ]}}}
    const reload = target("reload")
    compare(reload.submitState, "idle")

    // Automatic status sync on open keeps Reload idle; explicit Reload shows loading -> success.
    view.send({action: "status"})
    compare(reload.submitState, "idle")
    reply()
    compare(reload.submitState, "idle")

    mouseClick(reload)
    compare(reload.submitState, "loading")
    reply()
    compare(reload.submitState, "success")

    // Failure resets Reload back to idle cleanly.
    mouseClick(reload)
    compare(reload.submitState, "loading")
    process.stdout.text = JSON.stringify({ok: false, error: "reload failed"})
    process.running = false
    process.exited(0, 0)
    compare(reload.submitState, "idle")

    // BIOS restore confirms inline and clears on further curve edits or failure.
    view.section = "fans"
    const bios = target("bios")
    verify(waitForRendering(bios))
    compare(bios.submitState, "idle")
    bios.forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(bios.submitState, "loading")
    compare(bios.text, "hardwareApplying")
    process.stdout.text = JSON.stringify({ok: true, state: hardwareState, backup: "/tmp/bios-backup.json"})
    process.running = false
    process.exited(0, 0)
    compare(bios.submitState, "success")
    compare(bios.text, "hardwareBiosRestored")

    view.editPoint(0, 35, 12)
    compare(bios.submitState, "idle")
    bios.forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(bios.submitState, "loading")
    process.stdout.text = JSON.stringify({ok: false, error: "bios failed"})
    process.running = false
    process.exited(0, 0)
    compare(bios.submitState, "idle")

    // Slash brightness writes confirm via the fixed-slot checkmark and clear on section switch/failure.
    view.section = "slash"
    const brightness = target("slash.brightness")
    const confirmed = target("slash.brightness.confirmed")
    verify(waitForRendering(brightness))
    compare(confirmed.visible, false)
    brightness.forceActiveFocus()
    keyClick(Qt.Key_Right)
    tryCompare(process, "running", true)
    compare(JSON.parse(process.command[2]), {action: "slash", setting: "brightness", value: 129})
    hardwareState.slash.brightness = 129
    process.stdout.text = JSON.stringify({ok: true, slash: hardwareState.slash})
    process.running = false
    process.exited(0, 0)
    compare(confirmed.opacity, 1)
    compare(confirmed.visible, true)

    view.section = "keyboard"
    compare(confirmed.visible, false)
    view.error = ""
    view.receipt = ""
    verify(waitForRendering(view))
  }
}
