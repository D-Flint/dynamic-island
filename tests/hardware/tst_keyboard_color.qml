// Qt Quick test suite for HardwareView keyboard lighting controls, color picker, fan curves, and slash feedback.
import QtQuick
import QtTest
import "../.." as Island

TestCase {
  id: test
  name: "KeyboardColor"
  width: 440; height: 860
  visible: true; when: windowShown

  property var hardwareState
  property var fakeClient: null
  property var view: null

  // Hub stub providing theme colors, translation templates, and synchronous panel switches.
  QtObject {
    id: testHub
    property color ink: "#f0f0f0"
    property color mutedInk: "#b7b7b7"
    property color accent: "#cacaca"
    property bool motionEnabled: false
    property bool instantPanelChange: false
    function tr(key) {
      const formats = {
        hardwareReadings: "CPU %1, %2 RPM",
        hardwareActiveProfile: "Profile %1",
        hardwareSelectedPoint: "Point %1 of %2",
        hardwarePointValue: "Point %1, %2°C, %3% fan duty",
        hardwarePointTemp: "Point %1 temp",
        hardwarePointDuty: "Point %1 duty",
        hardwarePickColorName: "Pick %1",
        hardwareEffectChoice: "Lighting effect, %1",
        hardwareSlashModeChoice: "Slash light animation, %1",
        hardwareResetColorName: "Reset %1",
        hardwarePickColor: "Edit color",
        hardwareResetColor: "Reset color",
        hardwarePresetSaved: "Preset saved: %1",
        hardwarePercent: "%1%"
      }
      return formats[key] || key
    }
    function revealFocus(item) {}
    function withoutPanelMotion(fn) {
      instantPanelChange = true
      try { fn() } finally { instantPanelChange = false }
    }
  }

  // Mock HardwareClient recording UI actions and simulating confirmation/snapshot state without processes.
  Component {
    id: fakeClientComponent
    QtObject {
      id: stub
      property bool active: false
      property bool telemetryDemand: false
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
      property int selectedBrightnessPercent: -1
      readonly property int staticBrightness: selectedBrightnessPercent >= 0
        ? selectedBrightnessPercent : Math.round(brightness * 100 / 3)
      property string speed: "Med"
      property bool busy: false
      property bool keyboardControlsEnabled: true
      property bool canRetryKeyboard: false
      property string pendingKey: ""
      property string confirmedKey: ""
      property bool confirmedInstant: false
      property var calls: []

      signal curveReloaded()
      signal curveImported(var curve)
      signal slashSettled()

      function submitState(key) {
        var pending = pendingKey
        var confirmed = confirmedKey
        return pending === key ? "loading" : confirmed === key ? "success" : "idle"
      }
      function clearConfirmation() {
        confirmedKey = ""
        confirmedInstant = false
      }
      function clearTransient() {
        clearConfirmation()
        pendingKey = ""
      }
      function record(name, args) {
        var next = calls.slice()
        next.push(Object.assign({action: name}, args || {}))
        calls = next
      }
      function seed(state, action) {
        snapshot = Object.assign({}, state)
        ready = true
        effect = state.effect
        rgb = state.rgb
        rgb2 = state.rgb2
        brightness = state.brightness
        speed = state.speed
        selectedBrightnessPercent = state.brightnessPercent ?? -1
        if (action === "status" || action === "curve" || action === "firmware") curveReloaded()
      }
      function reload() {
        clearTransient()
        pendingKey = "reload"
        busy = true
        record("reload")
      }
      function applyKeyboard() {
        record("applyKeyboard")
      }
      function setStaticBrightness(percent) {
        if (selectedBrightnessPercent === percent) return
        selectedBrightnessPercent = percent
        brightness = percent > 0 ? 3 : 0
        record("setStaticBrightness", {percent: percent})
      }
      function selectEffect(nextEffect) {
        if (effect === nextEffect) return
        if (effect === "Static" && selectedBrightnessPercent >= 0) {
          brightness = Math.round(selectedBrightnessPercent * 3 / 100)
          selectedBrightnessPercent = -1
        }
        effect = nextEffect
        record("selectEffect", {effect: nextEffect})
      }
      function setBrightness(level) {
        if (brightness === level) return
        brightness = level
        record("setBrightness", {brightness: level})
      }
      function setSpeed(nextSpeed) {
        if (speed === nextSpeed) return
        speed = nextSpeed
        record("setSpeed", {speed: nextSpeed})
      }
      function setColor(index, channels) {
        var prev = index === 0 ? rgb : rgb2
        if (prev.every(function(v, i) { return v === channels[i] })) return
        if (index === 0) rgb = channels
        else rgb2 = channels
        record("setColor", {index: index, channels: channels})
      }
      function editChannel(index, channel, value) {
        var channels = (index === 0 ? rgb : rgb2).slice()
        channels[channel] = value
        setColor(index, channels)
      }
      function setSlash(setting, value, instant) {
        clearTransient()
        pendingKey = "slash." + setting
        confirmedInstant = !!instant
        busy = true
        record("setSlash", {setting: setting, value: value, instant: !!instant})
      }
      function applyCurve(profile, fan, points, enabled) {
        clearTransient()
        pendingKey = "curve"
        busy = true
        record("applyCurve", {profile: profile, fan: fan, points: points, enabled: enabled})
      }
      function restoreFirmware(profile, fan) {
        clearTransient()
        pendingKey = "firmware"
        busy = true
        record("restoreFirmware", {profile: profile, fan: fan})
      }
      function transferCurve(action, profile, fan, points, enabled) {
        clearTransient()
        pendingKey = action
        busy = true
        record("transferCurve", {transfer: action, profile: profile, fan: fan, points: points, enabled: enabled})
      }
    }
  }

  // Host container and HardwareView factory wired to the fake client.
  Rectangle {
    id: host
    color: "#161616"
    anchors.fill: parent
  }

  Component {
    id: viewComponent
    Island.HardwareView {
      x: 12; y: 12; width: 416
      hub: testHub
      client: test.fakeClient
    }
  }

  // Lookup and input helpers for targeting controls, asserting calls, and typing into fields.
  function target(name) { return findChild(view, "hardware." + name) }

  function lastCall() {
    verify(fakeClient.calls.length > 0)
    return fakeClient.calls[fakeClient.calls.length - 1]
  }

  function enterText(field, value, finish) {
    field.forceActiveFocus()
    keyClick(Qt.Key_A, Qt.ControlModifier)
    for (const character of value) keyClick(character)
    keyClick(finish)
  }

  function staticLighting(percent) {
    hardwareState.effect = "Static"
    hardwareState.brightnessPercent = percent
    fakeClient.seed(hardwareState, "status")
  }

  // Seed default hardware state and verify the built-in HardwareClient stays dormant when injected.
  function init() {
    hardwareState = {
      effect: "Breathe",
      effects: ["Static", "Breathe", "Pulse", "Rainbow cycle", "Rainbow wave"],
      rgb: [255, 0, 255],
      rgb2: [29, 84, 182],
      brightness: 3,
      speed: "High",
      activeProfile: "Balanced",
      profiles: {}
    }
    fakeClient = fakeClientComponent.createObject(test)
    verify(fakeClient !== null)
    fakeClient.seed(hardwareState, "status")
    view = viewComponent.createObject(host)
    verify(view !== null)
    // Injected client keeps the built-in default HardwareClient dormant.
    const defaultProcess = findChild(view, "testHardwareProcess")
    verify(defaultProcess !== null && !defaultProcess.running && defaultProcess.command.length === 0)
    wait(0)
  }

  // Destroy HardwareView before fakeClient to avoid binding warnings during teardown.
  function cleanup() {
    if (view) { view.destroy(); view = null; wait(0) }
    if (fakeClient) { fakeClient.destroy(); fakeClient = null }
  }

  // Verify static brightness presets, exact numeric entry, and out-of-range clamping at 100%.
  function test_static_brightness_presets_and_exact_entry() {
    staticLighting(66)
    verify(!target("brightness.1").visible)
    const slider = target("brightness.slider")
    const field = target("brightness.percent.input")
    verify(waitForRendering(slider))

    for (const percent of [20, 40, 60, 80, 100]) {
      const preset = target("brightness.preset." + percent)
      mouseClick(preset)
      compare(lastCall(), {action: "setStaticBrightness", percent: percent})
      compare(slider.value, percent)
      compare(field.text, String(percent))
      verify(preset.selected)
    }

    for (const percent of [37, 0, 100]) {
      enterText(field, String(percent), Qt.Key_Return)
      compare(lastCall(), {action: "setStaticBrightness", percent: percent})
      compare(slider.value, percent)
      compare(target("picker.0.hex.input").text, "#FF00FF")
    }

    const beforeCount = fakeClient.calls.length
    enterText(field, "101", Qt.Key_Return)
    compare(field.text, "100")
    compare(fakeClient.calls.length, beforeCount)
  }

  // Verify static brightness arrow steps, pointer drag during busy RGB writes, and retry button recovery.
  function test_static_brightness_drag_arrows_and_retry_button() {
    staticLighting(37)
    const slider = target("brightness.slider")
    verify(waitForRendering(slider))
    slider.forceActiveFocus()
    keyClick(Qt.Key_Right)
    compare(lastCall(), {action: "setStaticBrightness", percent: 38})

    // Pointer drag stays enabled while RGB writes keep keyboardControlsEnabled true.
    fakeClient.busy = true
    fakeClient.keyboardControlsEnabled = true
    mousePress(slider, slider.width * 0.38, slider.height / 2)
    mouseMove(slider, slider.width * 0.74, slider.height / 2)
    verify(slider.pressed && slider.enabled)
    verify(view.staticBrightness > 65)
    compare(lastCall().percent, view.staticBrightness)
    mouseRelease(slider, slider.width * 0.74, slider.height / 2)

    // Retry button shows on keyboard errors and invokes applyKeyboard().
    fakeClient.busy = false
    fakeClient.error = "ASUS write failed"
    fakeClient.canRetryKeyboard = true
    const retryButton = target("applyRgb")
    verify(waitForRendering(retryButton))
    mouseClick(retryButton)
    compare(lastCall().action, "applyKeyboard")
  }

  // Verify switching between Static and animated effects updates brightness controls and syncs bindings.
  function test_static_brightness_effect_switch_and_binding() {
    staticLighting(37)
    target("effect").activate()
    target("effect.Breathe").activate()
    compare(lastCall(), {action: "selectEffect", effect: "Breathe"})
    compare(fakeClient.brightness, 1)
    verify(target("brightness.1").selected)
    verify(!target("brightness.slider").visible)

    target("effect").activate()
    target("effect.Static").activate()
    compare(lastCall(), {action: "selectEffect", effect: "Static"})
    compare(view.staticBrightness, 33)

    enterText(target("brightness.percent.input"), "61", Qt.Key_Tab)
    compare(view.staticBrightness, 61)
  }

  // Verify section tabs keep outline-only styling across selection, hover, and focus transitions.
  function test_tabs_keep_their_outline_without_a_fill() {
    const keyboard = target("keyboard")
    const fans = target("fans")
    view.forceActiveFocus()

    const inactiveOutline = String(fans.border.color)
    compare(keyboard.border.width, 1)
    compare(fans.border.width, 1)
    compare(target("slash").border.width, 1)
    compare(keyboard.border.color, testHub.accent)
    verify(fans.border.color.a > 0)
    verify(inactiveOutline !== String(testHub.accent))
    compare(keyboard.color.a, 0)

    mouseMove(fans)
    compare(fans.color.a, 0)
    mouseClick(fans)
    compare(view.section, "fans")
    compare(fans.color.a, 0)
    compare(fans.border.color, testHub.accent)
    compare(String(keyboard.border.color), inactiveOutline)
    compare(keyboard.border.width, 1)

    keyboard.forceActiveFocus()
    compare(keyboard.border.color, testHub.ink)
    keyClick(Qt.Key_Return)
    compare(view.section, "keyboard")
    compare(keyboard.color.a, 0)
  }

  // Verify telemetryDemand activates only while HardwareView is visible on the fans tab.
  function test_fan_telemetry_demand_follows_visible_fans_tab() {
    verify(fakeClient.active)
    verify(!fakeClient.telemetryDemand)
    target("slash").activate()
    verify(!fakeClient.telemetryDemand)

    target("fans").activate()
    verify(fakeClient.telemetryDemand)
    fakeClient.snapshot = Object.assign({}, fakeClient.snapshot, {cpuTemp: 52, rpm: {CPU: 1500}})
    verify(findChild(view, "hardware.fans") !== null)

    view.visible = false
    verify(!fakeClient.active)
    verify(!fakeClient.telemetryDemand)
    view.visible = true
    verify(fakeClient.active)
    verify(fakeClient.telemetryDemand)
    target("keyboard").activate()
    verify(!fakeClient.telemetryDemand)
  }

  // Verify Slash power, brightness slider/drag, and mode selector dispatch only the changed setting.
  function test_slash_controls_apply_only_the_selected_setting() {
    hardwareState.slash = {enabled: false, brightness: 128, mode: "Bounce", modes: ["Static", "Bounce"]}
    fakeClient.seed(hardwareState, "status")
    target("slash").activate()
    const power = target("slash.enabled")
    const brightness = target("slash.brightness")
    const mode = target("slash.mode")
    verify(power.visible)
    verify(!power.selected)
    verify(!brightness.enabled)
    verify(!mode.enabled)

    function finishSlash(setting, value) {
      hardwareState.slash[setting] = value
      fakeClient.snapshot = Object.assign({}, fakeClient.snapshot, {slash: Object.assign({}, hardwareState.slash)})
      fakeClient.pendingKey = ""
      fakeClient.confirmedKey = "slash." + setting
      fakeClient.busy = false
      fakeClient.slashSettled()
    }

    power.forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(lastCall(), {action: "setSlash", setting: "enabled", value: true, instant: false})
    finishSlash("enabled", true)
    verify(power.selected)

    brightness.forceActiveFocus()
    keyClick(Qt.Key_Right)
    compare(lastCall(), {action: "setSlash", setting: "brightness", value: 129, instant: false})
    finishSlash("brightness", 129)
    compare(brightness.value, 129)

    // Drag moves preview freely and dispatches setSlash on release with instant = false.
    const countBeforeDrag = fakeClient.calls.length
    verify(waitForRendering(brightness))
    mousePress(brightness, brightness.width / 2, brightness.height / 2)
    mouseMove(brightness, brightness.width * 0.7, brightness.height / 2)
    compare(fakeClient.calls.length, countBeforeDrag)
    verify(brightness.value > 129)
    const chosen = brightness.value
    mouseRelease(brightness, brightness.width * 0.7, brightness.height / 2)
    compare(lastCall(), {action: "setSlash", setting: "brightness", value: chosen, instant: false})
    finishSlash("brightness", chosen)
    compare(brightness.value, chosen)

    mode.activate()
    verify(target("slash.mode.Static").visible)
    target("slash.mode.Static").activate()
    compare(lastCall(), {action: "setSlash", setting: "mode", value: "Static", instant: false})
    finishSlash("mode", "Static")
    verify(!view.slashModesOpen)
    compare(view.rgb, [255, 0, 255])
  }

  // Verify absent Slash hardware hides Slash controls without affecting keyboard or fan sections.
  function test_slash_missing_hardware_leaves_other_sections_available() {
    target("slash").activate()
    verify(!target("slash.enabled").visible)
    target("keyboard").activate()
    verify(target("effect").visible)
    compare(fakeClient.calls.length, 0)
  }

  // Verify hex inputs update both keyboard color channels and reject invalid or cancelled edits.
  function test_hex_reads_and_sets_both_colors() {
    const primary = target("picker.0.hex.input")
    const secondary = target("picker.1.hex.input")
    compare(primary.text, "#FF00FF")
    compare(secondary.text, "#1D54B6")

    target("pickColor.0").activate()
    enterText(primary, "#1a2b3c", Qt.Key_Return)
    compare(lastCall(), {action: "setColor", index: 0, channels: [26, 43, 60]})
    compare(primary.text, "#1A2B3C")

    target("pickColor.1").activate()
    enterText(secondary, "00ff80", Qt.Key_Tab)
    compare(lastCall(), {action: "setColor", index: 1, channels: [0, 255, 128]})
    compare(secondary.text, "#00FF80")

    // Invalid or canceled input keeps the active color and emits no client call.
    const count = fakeClient.calls.length
    target("pickColor.0").activate()
    enterText(primary, "#11223344", Qt.Key_Return)
    compare(primary.text, "#1A2B3C")
    enterText(primary, "#12345", Qt.Key_Tab)
    compare(primary.text, "#1A2B3C")
    enterText(primary, "#ABCDEF", Qt.Key_Escape)
    compare(primary.text, "#1A2B3C")
    compare(fakeClient.calls.length, count)
  }

  // Verify lighting effect chooser opens on activation and restores focus on Escape or selection.
  function test_effect_choices_reveal_and_close_on_selection_or_escape() {
    const effect = target("effect")
    const pulse = target("effect.Pulse")
    verify(effect.visible)
    verify(!pulse.visible)
    effect.forceActiveFocus()
    keyClick(Qt.Key_Return)
    verify(pulse.visible)
    pulse.forceActiveFocus()
    keyClick(Qt.Key_Escape)
    verify(effect.activeFocus)
    verify(!pulse.visible)
    compare(fakeClient.calls.length, 0)

    keyClick(Qt.Key_Space)
    pulse.forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(view.effect, "Pulse")
    verify(effect.activeFocus)
    verify(!pulse.visible)
    compare(lastCall(), {action: "selectEffect", effect: "Pulse"})
  }

  // Verify custom color sliders/hex inputs toggle per channel, return focus on Escape, and close on tab switch.
  function test_custom_controls_follow_the_active_color_and_return_focus() {
    const pick = target("pickColor.0")
    const slider = target("slider.0.0")
    const hex = target("picker.0.hex.input")
    verify(!slider.visible && !hex.visible && !target("resetColor.0").visible)
    const collapsedHeight = view.implicitHeight
    const next = pick.nextItemInFocusChain()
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

  // Verify swatch color presets work directly without expanding the full color picker.
  function test_presets_are_available_without_opening_the_picker() {
    const magenta = target("picker.0.preset.magenta")
    const purple = target("picker.0.preset.purple")
    verify(!target("picker.0.plane").visible)
    verify(magenta.selected)
    verify(waitForRendering(purple))
    mouseClick(purple)
    compare(view.rgb, [128, 0, 255])
    compare(target("picker.0.hex.input").text, "#8000FF")
    verify(purple.selected)
    verify(!magenta.selected)
    verify(!target("picker.0.plane").visible)
    compare(lastCall(), {action: "setColor", index: 0, channels: [128, 0, 255]})

    const white = target("picker.1.preset.white")
    white.forceActiveFocus()
    keyClick(Qt.Key_Space)
    compare(lastCall(), {action: "setColor", index: 1, channels: [255, 255, 255]})
    verify(white.selected)
  }

  // Verify hue/plane pointer drags and primary color reset leave the secondary color untouched.
  function test_pointer_picker_and_reset_preserve_neighbor_color() {
    const pick = target("pickColor.0")
    const reset = target("resetColor.0")
    mouseClick(pick)
    const plane = target("picker.0.plane")
    const hue = target("picker.0.hue")
    verify(plane.visible)
    verify(!target("picker.1.plane").visible)

    verify(waitForRendering(plane))
    mouseClick(hue, hue.width / 2, hue.height / 2)
    compare(hue.value, 180)
    mousePress(plane, plane.width / 2, plane.height / 2)
    compare(view.rgb, [64, 128, 128])
    compare(target("picker.0.hex.input").text, "#408080")
    mouseMove(plane, plane.width - 1, 0)
    mouseRelease(plane, plane.width - 1, 0)
    verify(view.rgb[0] < 3 && view.rgb[1] === 255 && view.rgb[2] === 255)
    compare(Number(target("color.0.1.input").text), 255)

    mouseClick(reset)
    compare(lastCall(), {action: "setColor", index: 0, channels: [255, 0, 0]})
    compare(target("color.0.0.input").text, "255")
    compare(target("color.0.1.input").text, "0")
    compare(target("picker.0.hex.input").text, "#FF0000")
    verify(!reset.enabled)
    compare(view.rgb2, [29, 84, 182])
  }

  // Verify keyboard navigation inside the secondary color picker and resetting back to black.
  function test_keyboard_picker_and_secondary_reset() {
    const pick = target("pickColor.1")
    target("pickColor.0").activate()
    pick.forceActiveFocus()
    keyClick(Qt.Key_Return)
    verify(!target("picker.0.plane").visible)
    const plane = target("picker.1.plane")
    verify(plane.visible)
    plane.forceActiveFocus()
    keyClick(Qt.Key_Up)
    verify(lastCall().index === 1 && lastCall().channels[2] > 182)
    keyClick(Qt.Key_Escape)
    verify(!plane.visible)
    verify(pick.activeFocus)

    const reset = target("resetColor.1")
    keyClick(Qt.Key_Return)
    reset.forceActiveFocus()
    keyClick(Qt.Key_Space)
    compare(lastCall(), {action: "setColor", index: 1, channels: [0, 0, 0]})
    compare(view.rgb, [255, 0, 255])
    verify(!reset.enabled)
  }

  // Verify numeric RGB edits sync the picker plane/hex and non-color effects hide color pickers.
  function test_picker_tracks_numeric_rgb_and_closes_on_effect_change() {
    mouseClick(target("pickColor.0"))
    const picker = target("picker.0")
    const field = target("color.0.2.input")
    field.forceActiveFocus()
    keyClick(Qt.Key_A, Qt.ControlModifier)
    keyClick(Qt.Key_0)
    keyClick(Qt.Key_Tab)
    compare(picker.selectedColor.toString(), "#ff0000")
    compare(target("picker.0.hex.input").text, "#FF0000")
    compare(picker.hue, 0)

    fakeClient.effect = "Rainbow wave"
    compare(view.openColorPicker, -1)
    verify(!view.navigationTargets().targets["hardware.pickColor.0"])
    fakeClient.effect = "Pulse"
    verify(target("pickColor.0").visible)
    verify(!target("picker.0.plane").visible)
  }

  // Verify fan curve Apply progresses idle -> loading -> success and clears confirmation on further edits.
  function test_curveApplyLoadingToSuccessAndReset() {
    hardwareState.profiles = {Balanced: {CPU: {enabled: false, points: [
      {temp: 30, pwm: 12}, {temp: 40, pwm: 25}, {temp: 50, pwm: 50}, {temp: 60, pwm: 80},
      {temp: 70, pwm: 110}, {temp: 80, pwm: 150}, {temp: 90, pwm: 200}, {temp: 100, pwm: 255}
    ]}}}
    fakeClient.seed(hardwareState, "status")
    view.section = "fans"

    const applyCurve = target("applyCurve")
    const spinner = target("applyCurve.spinner")
    const successMark = target("applyCurve.successMark")
    compare(applyCurve.submitState, "idle")
    verify(waitForRendering(applyCurve))

    view.editPoint(0, 35, 12)
    verify(applyCurve.enabled)
    applyCurve.forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(lastCall().action, "applyCurve")
    compare(applyCurve.submitState, "loading")
    compare(applyCurve.text, "hardwareApplying")
    compare(spinner.opacity, 1)
    compare(spinner.scale, 1)

    fakeClient.pendingKey = ""
    fakeClient.busy = false
    fakeClient.seed(hardwareState, "curve")
    fakeClient.confirmedKey = "curve"
    compare(applyCurve.submitState, "success")
    compare(applyCurve.text, "hardwareApplied")
    compare(successMark.opacity, 1)
    compare(successMark.scale, 1)

    // Further edits clear confirmation back to idle via client.clearConfirmation().
    view.editPoint(0, 32, 12)
    compare(applyCurve.submitState, "idle")
    compare(fakeClient.confirmedKey, "")
  }

  // Verify curve copy/save and Slash toggles transition submit states cleanly and cancel across tabs.
  function test_curveTransferCopySaveAndSlashFeedback() {
    hardwareState.slash = {enabled: false, brightness: 128, mode: "Bounce", modes: ["Static", "Bounce"]}
    hardwareState.profiles = {Balanced: {CPU: {enabled: false, points: [
      {temp: 30, pwm: 12}, {temp: 40, pwm: 25}, {temp: 50, pwm: 50}, {temp: 60, pwm: 80},
      {temp: 70, pwm: 110}, {temp: 80, pwm: 150}, {temp: 90, pwm: 200}, {temp: 100, pwm: 255}
    ]}}}
    fakeClient.seed(hardwareState, "status")
    view.section = "fans"

    const copyBtn = target("copy")
    const saveBtn = target("save")
    const copyMark = target("copy.successMark")
    const saveMark = target("save.successMark")
    compare(copyBtn.submitState, "idle")
    verify(waitForRendering(copyBtn))

    copyBtn.forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(lastCall().transfer, "copy")
    compare(copyBtn.submitState, "loading")
    fakeClient.pendingKey = ""
    fakeClient.busy = false
    fakeClient.confirmedKey = "copy"
    compare(copyBtn.submitState, "success")
    compare(copyBtn.text, "hardwareTransferDone.copy")
    compare(copyMark.opacity, 1)

    verify(saveBtn.enabled)
    saveBtn.forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(lastCall().transfer, "save")
    compare(copyBtn.submitState, "idle")
    compare(saveBtn.submitState, "loading")
    fakeClient.pendingKey = ""
    fakeClient.busy = false
    fakeClient.confirmedKey = "save"
    compare(saveBtn.submitState, "success")
    compare(saveBtn.text, "hardwareTransferDone.save")
    compare(saveMark.opacity, 1)

    view.section = "slash"
    compare(saveBtn.submitState, "idle")
    const slashPower = target("slash.enabled")
    const slashMode = target("slash.mode")
    slashPower.forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(slashPower.submitState, "loading")
    hardwareState.slash.enabled = true
    fakeClient.snapshot = Object.assign({}, fakeClient.snapshot, {slash: hardwareState.slash})
    fakeClient.pendingKey = ""
    fakeClient.busy = false
    fakeClient.confirmedKey = "slash.enabled"
    compare(slashPower.submitState, "success")

    slashMode.activate()
    target("slash.mode.Static").activate()
    compare(slashPower.submitState, "idle")
    compare(slashMode.submitState, "loading")
    fakeClient.clearTransient()
    fakeClient.busy = false
    compare(slashMode.submitState, "idle")
  }

  // Verify reload, BIOS restore, and Slash brightness confirmation indicators and reset triggers.
  function test_reloadBiosAndSlashBrightnessFeedback() {
    hardwareState.slash = {enabled: true, brightness: 128, mode: "Bounce", modes: ["Static", "Bounce"]}
    hardwareState.profiles = {Balanced: {CPU: {enabled: true, points: [
      {temp: 30, pwm: 12}, {temp: 40, pwm: 25}, {temp: 50, pwm: 50}, {temp: 60, pwm: 80},
      {temp: 70, pwm: 110}, {temp: 80, pwm: 150}, {temp: 90, pwm: 200}, {temp: 100, pwm: 255}
    ]}}}
    fakeClient.seed(hardwareState, "status")

    const reload = target("reload")
    compare(reload.submitState, "idle")
    mouseClick(reload)
    compare(lastCall().action, "reload")
    compare(reload.submitState, "loading")
    fakeClient.pendingKey = ""
    fakeClient.busy = false
    fakeClient.confirmedKey = "reload"
    compare(reload.submitState, "success")

    view.section = "fans"
    const bios = target("bios")
    verify(waitForRendering(bios))
    compare(bios.submitState, "idle")
    bios.forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(lastCall().action, "restoreFirmware")
    compare(bios.submitState, "loading")
    compare(bios.text, "hardwareApplying")
    fakeClient.pendingKey = ""
    fakeClient.busy = false
    fakeClient.seed(hardwareState, "firmware")
    fakeClient.confirmedKey = "firmware"
    compare(bios.submitState, "success")
    compare(bios.text, "hardwareBiosRestored")

    view.editPoint(0, 35, 12)
    compare(bios.submitState, "idle")

    // Slash brightness writes confirm via the fixed-slot checkmark and clear on section switch.
    view.section = "slash"
    const brightness = target("slash.brightness")
    const confirmed = target("slash.brightness.confirmed")
    verify(waitForRendering(brightness))
    compare(confirmed.visible, false)
    brightness.forceActiveFocus()
    keyClick(Qt.Key_Right)
    compare(lastCall(), {action: "setSlash", setting: "brightness", value: 129, instant: false})
    hardwareState.slash.brightness = 129
    fakeClient.snapshot = Object.assign({}, fakeClient.snapshot, {slash: hardwareState.slash})
    fakeClient.pendingKey = ""
    fakeClient.busy = false
    fakeClient.confirmedKey = "slash.brightness"
    fakeClient.slashSettled()
    compare(confirmed.opacity, 1)
    compare(confirmed.visible, true)

    view.section = "keyboard"
    compare(confirmed.visible, false)
  }

  // Verify navigationTargets() exposes the expected diagnostic and automation fields.
  function test_navigation_targets_shape_preserved() {
    hardwareState.slash = {enabled: true, brightness: 128, mode: "Bounce", modes: ["Static", "Bounce"]}
    hardwareState.profiles = {Balanced: {CPU: {enabled: false, points: [
      {temp: 30, pwm: 12}, {temp: 40, pwm: 25}, {temp: 50, pwm: 50}, {temp: 60, pwm: 80},
      {temp: 70, pwm: 110}, {temp: 80, pwm: 150}, {temp: 90, pwm: 200}, {temp: 100, pwm: 255}
    ]}}}
    staticLighting(45)
    const nav = view.navigationTargets()
    compare(nav.section, "keyboard")
    compare(nav.ready, true)
    compare(nav.busy, false)
    compare(nav.error, "")
    compare(nav.receipt, "")
    compare(nav.profile, "Balanced")
    compare(nav.fan, "CPU")
    compare(nav.curveDirty, false)
    compare(nav.points.length, 8)
    compare(nav.selectedPoint, 0)
    compare(nav.effect, "Static")
    compare(nav.rgb, [255, 0, 255])
    compare(nav.rgb2, [29, 84, 182])
    compare(nav.brightness, 3)
    compare(nav.brightnessPercent, 45)
    compare(nav.snapshot.activeProfile, "Balanced")
    verify(typeof nav.origin.x === "number" && typeof nav.origin.y === "number")
    verify("hardware.reload" in nav.targets)
  }
}
