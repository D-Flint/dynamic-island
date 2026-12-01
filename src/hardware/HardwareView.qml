pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import Quickshell.Io
import qs.Commons

Column {
  id: view
  required property var hub
  spacing: 12
  property string section: "keyboard"
  property var snapshot: ({})
  property bool ready: false
  property string error: ""
  property string receipt: ""
  property string pendingAction: "status"
  property string profile: ""
  property string fan: "CPU"
  property var points: []
  property int selectedPoint: 0
  readonly property var point: points[selectedPoint]
  readonly property bool curveHasEdits: curveDirty || tempField.pending || dutyField.pending
  property bool curveEnabled: false
  property bool curveDirty: false
  property string effect: "Static"
  readonly property var defaultColors: [[255, 0, 0], [0, 0, 0]]
  property var rgb: defaultColors[0]
  property var rgb2: defaultColors[1]
  property bool effectChoicesOpen: false
  property int openColorPicker: -1
  property int brightness: 2
  // A native readback has only four levels until the user chooses a percentage.
  property int selectedBrightnessPercent: -1
  readonly property int staticBrightness: selectedBrightnessPercent >= 0
    ? selectedBrightnessPercent : Math.round(brightness * 100 / 3)
  property string speed: "Med"
  property bool keyboardQueued: false
  property string curveSubmitState: "idle"
  property string biosSubmitState: "idle"
  property bool manualReload: false
  property bool reloadConfirmed: false
  property bool instantSlashBrightness: false
  property string transferConfirmedAction: ""
  property string pendingSlashSetting: ""
  property string confirmedSlashSetting: ""
  readonly property bool motionActive: view.hub.motionEnabled
  readonly property var slash: snapshot.slash
  property bool slashModesOpen: false
  readonly property bool busy: request.running || keyboardQueued
  readonly property var currentFans: snapshot.profiles && snapshot.profiles[profile] ? Object.keys(snapshot.profiles[profile]) : []

  Timer { id: curveSuccessTimer; interval: 1800; onTriggered: view.curveSubmitState = "idle" }
  // Clear transient BIOS restore, manual reload, transfer, and Slash receipts without blocking repeat actions.
  Timer { id: biosSuccessTimer; interval: 1800; onTriggered: view.biosSubmitState = "idle" }
  Timer { id: reloadConfirmTimer; interval: 1400; onTriggered: view.reloadConfirmed = false }
  Timer { id: transferConfirmTimer; interval: 1400; onTriggered: view.transferConfirmedAction = "" }
  Timer { id: slashConfirmTimer; interval: 1200; onTriggered: { view.confirmedSlashSetting = ""; view.instantSlashBrightness = false } }
  onMotionActiveChanged: if (!motionActive) {
    errorReveal.stop(); errorCaption.opacity = 1
    receiptReveal.stop(); receiptCaption.opacity = 1
  }
  onCurveDirtyChanged: if (curveDirty) {
    curveSuccessTimer.stop(); curveSubmitState = "idle"
    biosSuccessTimer.stop(); biosSubmitState = "idle"
  }

  function loadCurve() {
    var curve = snapshot.profiles && snapshot.profiles[profile] ? snapshot.profiles[profile][fan] : null
    points = curve ? curve.points.map(function(p) { return {temp: p.temp, pwm: p.pwm} }) : []
    curveEnabled = curve ? curve.enabled : false
    selectedPoint = 0
    tempField.reset()
    dutyField.reset()
    curveDirty = false
    biosSuccessTimer.stop()
    biosSubmitState = "idle"
    transferConfirmTimer.stop()
    transferConfirmedAction = ""
  }
  function loadState(value, action) {
    // A keyboard write returns verified keyboard fields only. Keep the other
    // sections' snapshot data and drop any now-cleared Static brightness intent.
    if (action === "rgb") {
      var next = Object.assign({}, snapshot, value)
      if (value.brightnessPercent === undefined) delete next.brightnessPercent
      snapshot = next
    } else snapshot = value
    ready = true
    if (!profile) profile = value.activeProfile
    // Applying one feature must not overwrite another feature's draft.
    // Explicit Reload/reopening uses "status" and reloads all features.
    if ((action === "status" || action === "rgb") && !keyboardQueued) {
      effect = value.effect; rgb = value.rgb; rgb2 = value.rgb2
      brightness = value.brightness; speed = value.speed
      selectedBrightnessPercent = value.brightnessPercent ?? -1
    }
    if (action === "status" || action === "curve" || action === "firmware") loadCurve()
  }
  function send(payload) {
    if (request.running) return
    if (payload.action === "curve") {
      curveSuccessTimer.stop()
      curveSubmitState = "loading"
    } else if (payload.action !== "telemetry") {
      curveSuccessTimer.stop()
      curveSubmitState = "idle"
    }
    if (payload.action === "firmware") {
      biosSuccessTimer.stop()
      biosSubmitState = "loading"
    } else if (payload.action !== "telemetry") {
      biosSuccessTimer.stop()
      biosSubmitState = "idle"
    }
    if (payload.action !== "telemetry") {
      error = ""
      receipt = ""
      reloadConfirmTimer.stop()
      reloadConfirmed = false
      if (payload.action !== "status") manualReload = false
      if (payload.action !== "slash" || payload.setting !== "brightness") instantSlashBrightness = false
      transferConfirmTimer.stop()
      slashConfirmTimer.stop()
      transferConfirmedAction = ""
      confirmedSlashSetting = ""
      pendingSlashSetting = payload.action === "slash" ? (payload.setting || "") : ""
    }
    pendingAction = payload.action
    request.command = ["python3", decodeURIComponent(Qt.resolvedUrl("Hardware.py").toString().replace(/^file:\/\//, "")), JSON.stringify(payload)]
    request.running = true
  }
  function setSlash(setting, value) {
    if (slash && !busy && slash[setting] !== value)
      send({action: "slash", setting: setting, value: value})
  }
  function queueKeyboard() {
    if (!ready) return
    keyboardQueued = true
    // Throttle, rather than debounce: keep applying during a continuous drag.
    if (!keyboardUpdate.running) keyboardUpdate.start()
  }
  function flushKeyboard() {
    if (!keyboardQueued || request.running) return
    keyboardQueued = false
    var payload = {action: "rgb", effect: effect, rgb: rgb, rgb2: rgb2, brightness: brightness, speed: speed}
    if (effect === "Static" && selectedBrightnessPercent >= 0)
      payload.brightnessPercent = selectedBrightnessPercent
    send(payload)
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
      // Animations use native levels and the color already held by the picker.
      brightness = Math.round(selectedBrightnessPercent * 3 / 100)
      selectedBrightnessPercent = -1
    }
    effect = nextEffect
    queueKeyboard()
  }
  function pointBound(index, key, direction) {
    var neighbor = points[index + direction]
    if (neighbor) return neighbor[key]
    if (key === "temp") return direction < 0 ? 20 : 100
    return direction < 0 ? 0 : 255
  }
  function editPoint(index, temp, pwm) {
    var previous = points[index]
    if (!previous) return
    temp = Math.max(pointBound(index, "temp", -1), Math.min(pointBound(index, "temp", 1), temp))
    pwm = Math.max(pointBound(index, "pwm", -1), Math.min(pointBound(index, "pwm", 1), pwm))
    if (previous.temp === temp && previous.pwm === pwm) return

    var next = points.slice()
    next[index] = {temp: temp, pwm: pwm}
    points = next
    curveDirty = true
  }
  function dutyPercent(pwm) { return Math.round(pwm * 100 / 255) }
  function commitPointFields() {
    tempField.commit()
    dutyField.commit()
  }
  function selectPoint(index) {
    if (selectedPoint === index) return
    commitPointFields()
    selectedPoint = index
  }
  function transferCurve(action) {
    commitPointFields()
    if (action === "curve" && !curveDirty) return
    send({action: action, profile: profile, fan: fan, points: points, enabled: curveEnabled})
  }
  function colorChannels(index) { return index === 0 ? rgb : rgb2 }
  function setColor(index, channels) {
    var previous = colorChannels(index)
    if (previous.every((value, channel) => value === channels[channel])) return
    // Send one complete color through the same live queue as edits to one channel.
    if (index === 0) rgb = channels
    else rgb2 = channels
    queueKeyboard()
  }
  function editChannel(index, channel, value) {
    var channels = colorChannels(index).slice()
    channels[channel] = value
    setColor(index, channels)
  }
  function navigationTargets() {
    var origin = view.mapToItem(null, 0, 0)
    var targets = {}
    function collect(item) {
      if (item.objectName && item.visible) {
        var p = item.mapToItem(null, item.width / 2, item.height / 2)
        targets[item.objectName] = {x: p.x, y: p.y, width: item.width, height: item.height,
          enabled: item.enabled, pressed: item.pressed === true}
      }
      if (item.children) for (var i = 0; i < item.children.length; i++) collect(item.children[i])
    }
    collect(view)
    return {section: section, ready: ready, busy: busy, error: error, receipt: receipt,
      profile: profile, fan: fan, curveDirty: curveDirty, points: points, selectedPoint: selectedPoint,
      effect: effect, rgb: rgb, rgb2: rgb2, brightness: brightness,
      brightnessPercent: effect === "Static" ? staticBrightness : null, snapshot: snapshot,
      origin: {x: origin.x, y: origin.y}, targets: targets}
  }
  onEffectChanged: openColorPicker = -1
  onSectionChanged: {
    effectChoicesOpen = false
    openColorPicker = -1
    slashModesOpen = false
    curveSuccessTimer.stop()
    curveSubmitState = "idle"
    biosSuccessTimer.stop()
    biosSubmitState = "idle"
    transferConfirmTimer.stop()
    slashConfirmTimer.stop()
    transferConfirmedAction = ""
    pendingSlashSetting = ""
    confirmedSlashSetting = ""
    instantSlashBrightness = false
  }
  onVisibleChanged: {
    if (!visible) {
      effectChoicesOpen = false
      openColorPicker = -1
      slashModesOpen = false
      curveSuccessTimer.stop()
      curveSubmitState = "idle"
      biosSuccessTimer.stop()
      biosSubmitState = "idle"
      reloadConfirmTimer.stop()
      manualReload = false
      reloadConfirmed = false
      transferConfirmTimer.stop()
      slashConfirmTimer.stop()
      transferConfirmedAction = ""
      pendingSlashSetting = ""
      confirmedSlashSetting = ""
      instantSlashBrightness = false
      errorReveal.stop(); errorCaption.opacity = 1
      receiptReveal.stop(); receiptCaption.opacity = 1
    }
    else if (!busy) send({action: "status"})
  }
  Component.onCompleted: if (visible) send({action: "status"})
  Timer { id: keyboardUpdate; interval: 80; onTriggered: view.flushKeyboard() }
  Process {
    id: request
    stdout: StdioCollector {}
    stderr: StdioCollector {}
    onExited: function(exitCode, exitStatus) {
      try {
        var result = JSON.parse(stdout.text)
        if (!result.ok) {
          curveSuccessTimer.stop(); view.curveSubmitState = "idle"
          biosSuccessTimer.stop(); view.biosSubmitState = "idle"
          reloadConfirmTimer.stop(); view.reloadConfirmed = false; view.manualReload = false
          transferConfirmTimer.stop(); view.transferConfirmedAction = ""
          slashConfirmTimer.stop(); view.confirmedSlashSetting = ""; view.instantSlashBrightness = false
          view.error = result.error; return
        }
        if (result.state) view.loadState(result.state, view.pendingAction)
        if (result.slash) view.snapshot = Object.assign({}, view.snapshot, {slash: result.slash})
        if (result.curve) {
          view.points = result.curve.points
          view.curveEnabled = result.curve.enabled
          view.curveDirty = true
        }
        if (view.pendingAction === "curve") {
          view.curveSubmitState = "success"
          curveSuccessTimer.restart()
        }
        if (view.pendingAction === "firmware") {
          view.biosSubmitState = "success"
          biosSuccessTimer.restart()
        }
        if (view.pendingAction === "status" && view.manualReload) {
          view.reloadConfirmed = true
          reloadConfirmTimer.restart()
        }
        if (["copy", "paste", "save", "load"].indexOf(view.pendingAction) >= 0) {
          view.transferConfirmedAction = view.pendingAction
          transferConfirmTimer.restart()
        }
        if (view.pendingAction === "slash" && (view.pendingSlashSetting === "enabled" || view.pendingSlashSetting === "mode" || view.pendingSlashSetting === "brightness")) {
          view.confirmedSlashSetting = view.pendingSlashSetting
          slashConfirmTimer.restart()
        }
        if (view.pendingAction === "copy") view.receipt = view.hub.tr("hardwareCopied")
        if (view.pendingAction === "paste" || view.pendingAction === "load") view.receipt = view.hub.tr("hardwareCurveLoaded")
        if (result.savedPath) view.receipt = view.hub.tr("hardwarePresetSaved").arg(result.savedPath)
        if (result.backup && view.pendingAction !== "rgb") view.receipt = view.hub.tr("hardwareSaved")
      } catch (e) {
        curveSuccessTimer.stop(); view.curveSubmitState = "idle"
        biosSuccessTimer.stop(); view.biosSubmitState = "idle"
        reloadConfirmTimer.stop(); view.reloadConfirmed = false; view.manualReload = false
        transferConfirmTimer.stop(); view.transferConfirmedAction = ""
        slashConfirmTimer.stop(); view.confirmedSlashSetting = ""; view.instantSlashBrightness = false
        view.error = view.hub.tr("hardwareFailed")
      }
      finally {
        view.pendingSlashSetting = ""
        if (view.pendingAction === "status") view.manualReload = false
        if (view.pendingAction === "slash") slashBrightness.reset()
        // Acknowledging an older write must not discard newer slider values.
        Qt.callLater(function() { if (!keyboardUpdate.running) view.flushKeyboard() })
      }
    }
  }
  // Sensor reads must not disable fields, interrupt a drag or consume Apply.
  // This process only reads sysfs; ASUS writes remain serialized in request.
  Process {
    id: telemetryRequest
    objectName: "hardware.telemetryRequest"
    command: ["python3", decodeURIComponent(Qt.resolvedUrl("Hardware.py").toString().replace(/^file:\/\//, "")), '{"action":"telemetry"}']
    stdout: StdioCollector {}
    onExited: {
      try {
        var result = JSON.parse(stdout.text)
        if (result.ok && result.telemetry) view.snapshot = Object.assign({}, view.snapshot, result.telemetry)
      } catch (e) {}
    }
  }
  Timer {
    // Fans is the sole consumer. Read immediately on entry, then while visible.
    objectName: "hardware.telemetryTimer"
    interval: 3000; repeat: true; triggeredOnStart: true
    running: view.visible && view.ready && view.section === "fans"
    onTriggered: if (!telemetryRequest.running) telemetryRequest.running = true
  }

  component Caption: Text {
    color: view.hub.ink; font.family: Style.font.family; font.pixelSize: 12
    textFormat: Text.PlainText
  }
  component Field: Rectangle {
    id: field
    property int value: 0
    property int minimum: 0
    property int maximum: 255
    property string label: ""
    property bool commitOnFinish: false
    readonly property bool pending: commitOnFinish && input.acceptableInput && Number(input.text) !== value
    function commit() {
      if (pending) edited(Number(input.text))
      reset()
    }
    function reset() {
      input.text = Qt.binding(function() { return String(field.value) })
    }
    signal edited(int number)
    width: 64; height: 32; radius: 8; color: "#1c1c1c"
    border.width: input.activeFocus ? 1 : 0; border.color: view.hub.ink
    TextInput {
      id: input; objectName: field.objectName ? field.objectName + ".input" : ""
      anchors.fill: parent; anchors.margins: 5
      text: String(field.value); color: view.hub.ink
      font.family: Style.font.family; font.pixelSize: 12; font.features: {"tnum": 1}
      horizontalAlignment: TextInput.AlignHCenter; verticalAlignment: TextInput.AlignVCenter
      selectionColor: "#cacaca"; selectedTextColor: "#090909"
      validator: IntValidator { bottom: field.minimum; top: field.maximum }
      activeFocusOnTab: true; selectByMouse: true; Accessible.name: field.label
      onActiveFocusChanged: if (activeFocus) view.hub.revealFocus(this)
      onTextEdited: if (!field.commitOnFinish && acceptableInput) field.edited(Number(text))
      onEditingFinished: field.commit()
      Keys.onReturnPressed: { field.commit(); focus = false }
    }
  }
  component Slider: Controls.Slider {
    id: slider
    from: 0; to: 255; stepSize: 1; height: 32
    activeFocusOnTab: true
    onActiveFocusChanged: if (activeFocus) view.hub.revealFocus(this)
    background: Rectangle {
      x: slider.leftPadding; y: (slider.height - height) / 2
      width: slider.availableWidth; height: 3; radius: 2; color: "#505050"
      Rectangle { width: slider.visualPosition * parent.width; height: parent.height; radius: 2; color: "#cacaca" }
    }
    handle: Rectangle {
      x: slider.leftPadding + slider.visualPosition * (slider.availableWidth - width)
      y: (slider.height - height) / 2
      width: 14; height: 14; radius: 7; color: "#f6f6f6"
      border.width: slider.activeFocus ? 2 : 0; border.color: "#606060"
    }
  }

  component HardwareTab: IslandButton {
    hub: view.hub
    width: (parent.width - parent.spacing * 2) / 3
    // Keep the Hardware sections identifiable as one group at rest.
    outlined: true
    checkable: true
  }

  Row {
    width: parent.width; spacing: 8
    Caption { width: parent.width - 100; text: view.hub.tr("hardware"); font.pixelSize: 18; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
    // Keep automatic tab-open status reads silent while explicit Reload confirms completion inline.
    IslandButton {
      objectName: "hardware.reload"
      hub: view.hub
      width: 92
      text: view.hub.tr("hardwareReload")
      enabled: !view.busy
      submitState: request.running && view.pendingAction === "status" && view.manualReload ? "loading"
        : view.reloadConfirmed ? "success" : "idle"
      onClicked: {
        view.manualReload = true
        view.send({action: "status"})
      }
    }
  }
  Row {
    width: parent.width; spacing: 8
    HardwareTab {
      objectName: "hardware.keyboard"
      text: view.hub.tr("hardwareKeyboard")
      selected: view.section === "keyboard"
      onClicked: view.section = "keyboard"
    }
    HardwareTab {
      objectName: "hardware.slash"
      text: view.hub.tr("hardwareSlash")
      selected: view.section === "slash"
      onClicked: view.section = "slash"
    }
    HardwareTab {
      objectName: "hardware.fans"
      text: view.hub.tr("hardwareFans")
      selected: view.section === "fans"
      onClicked: view.section = "fans"
    }
  }
  Caption {
    id: errorCaption
    width: parent.width; visible: !!view.error; text: view.error
    wrapMode: Text.Wrap; color: view.hub.ink; Accessible.role: Accessible.AlertMessage
    NumberAnimation { id: errorReveal; target: errorCaption; property: "opacity"; from: 0.6; to: 1; duration: Style.duration(160); easing.type: Easing.OutCubic }
    onTextChanged: {
      if (errorCaption.text && view.visible && view.hub.motionEnabled) errorReveal.restart()
      else { errorReveal.stop(); opacity = 1 }
    }
  }
  Caption { visible: !view.ready && !view.error; text: view.hub.tr("hardwareLoading") }
  Caption {
    id: receiptCaption
    width: parent.width; visible: !!view.receipt; text: view.receipt; wrapMode: Text.Wrap
    NumberAnimation { id: receiptReveal; target: receiptCaption; property: "opacity"; from: 0.6; to: 1; duration: Style.duration(160); easing.type: Easing.OutCubic }
    onTextChanged: {
      if (receiptCaption.text && view.visible && view.hub.motionEnabled) receiptReveal.restart()
      else { receiptReveal.stop(); opacity = 1 }
    }
  }

  Column {
    width: parent.width; spacing: 12; visible: view.ready && view.section === "keyboard"
    // Keep pointer capture and keyboard editing alive during RGB writes.
    enabled: !request.running || view.pendingAction === "rgb"
    Column {
      width: parent.width; spacing: 6
      // Reveal the alternatives inline so they share the hub's scroll and focus handling.
      Keys.onEscapePressed: function(event) {
        if (!view.effectChoicesOpen) { event.accepted = false; return }
        view.hub.withoutPanelMotion(function() {
          view.effectChoicesOpen = false
          effectControl.forceActiveFocus()
        })
      }
      RowLayout {
        width: parent.width; spacing: 8
        Caption {
          Layout.fillWidth: true
          text: view.hub.tr("hardwareEffect"); color: view.hub.mutedInk
          wrapMode: Text.Wrap
        }
        IslandButton {
          id: effectControl
          objectName: "hardware.effect"
          Layout.preferredWidth: 148
          hub: view.hub
          text: view.hub.tr("hardwareEffect." + view.effect)
          accessibleName: view.hub.tr("hardwareEffectChoice").arg(text)
          checkable: true; selected: view.effectChoicesOpen
          instantActivation: true
          onClicked: {
            view.openColorPicker = -1
            view.effectChoicesOpen = !view.effectChoicesOpen
          }
          Row {
            anchors.right: parent.right; anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            rotation: effectControl.selected ? 180 : 0
            Behavior on rotation { enabled: view.hub.motionEnabled && !view.hub.instantPanelChange; NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
            Rectangle { width: 5; height: 1.5; rotation: 45; color: view.hub.mutedInk }
            Rectangle { width: 5; height: 1.5; rotation: -45; color: view.hub.mutedInk }
          }
        }
      }
      Flow {
        width: parent.width; spacing: 6; visible: view.effectChoicesOpen
        Repeater { model: view.snapshot.effects || []
          delegate: IslandButton {
            id: option
            required property string modelData
            objectName: "hardware.effect." + modelData
            hub: view.hub
            text: view.hub.tr("hardwareEffect." + modelData)
            selected: view.effect === modelData; checkable: true; instantActivation: true
            onClicked: {
              if (option.activeFocus) effectControl.forceActiveFocus()
              view.effectChoicesOpen = false
              view.selectEffect(modelData)
            }
          }
        }
      }
    }
    Column {
      width: parent.width; spacing: 6; visible: view.effect === "Static"
      RowLayout {
        width: parent.width; spacing: 8
        Caption { text: view.hub.tr("hardwareBrightness"); color: view.hub.mutedInk }
        Slider {
          objectName: "hardware.brightness.slider"
          Layout.fillWidth: true
          to: 100; value: view.staticBrightness
          snapMode: Controls.Slider.SnapAlways
          Accessible.name: view.hub.tr("hardwareKeyboardBrightnessPercent")
          onMoved: view.setStaticBrightness(Math.round(value))
        }
        Field {
          objectName: "hardware.brightness.percent"
          Layout.preferredWidth: 48
          maximum: 100; value: view.staticBrightness; commitOnFinish: true
          label: view.hub.tr("hardwareKeyboardBrightnessPercent")
          onEdited: function(number) { view.setStaticBrightness(number) }
        }
        Caption { text: "%"; color: view.hub.mutedInk }
      }
      Row {
        id: brightnessPresets
        width: parent.width; spacing: 4
        Repeater { model: [20, 40, 60, 80, 100]
          delegate: IslandButton {
            required property int modelData
            objectName: "hardware.brightness.preset." + modelData
            hub: view.hub; width: (brightnessPresets.width - brightnessPresets.spacing * 4) / 5
            text: view.hub.tr("hardwarePercent").arg(modelData)
            selected: view.staticBrightness === modelData; checkable: true
            onClicked: view.setStaticBrightness(modelData)
          }
        }
      }
    }
    RowLayout {
      width: parent.width; spacing: 8; visible: view.effect !== "Static"
      Caption {
        Layout.fillWidth: true
        text: view.hub.tr("hardwareBrightness"); color: view.hub.mutedInk
        wrapMode: Text.Wrap
      }
      Row {
        id: brightnessChoices
        Layout.preferredWidth: Math.min(view.width * 0.72, 272)
        spacing: 4
        Repeater { model: ["hardwareOff", "hardwareLow", "hardwareMedium", "hardwareHigh"]
          delegate: IslandButton {
            required property int index
            required property string modelData
            hub: view.hub; width: (brightnessChoices.width - brightnessChoices.spacing * 3) / 4
            text: view.hub.tr(modelData); selected: view.brightness === index; checkable: true
            objectName: "hardware.brightness." + index
            onClicked: { view.brightness = index; view.queueKeyboard() }
          }
        }
      }
    }
    RowLayout {
      width: parent.width; spacing: 8; visible: view.effect !== "Static"
      Caption {
        Layout.fillWidth: true
        text: view.hub.tr("hardwareSpeed"); color: view.hub.mutedInk
        wrapMode: Text.Wrap
      }
      Row {
        id: speedChoices
        Layout.preferredWidth: brightnessChoices.width
        spacing: 4
        Repeater { model: ["Low", "Med", "High"]
          delegate: IslandButton {
            required property string modelData
            hub: view.hub; width: (speedChoices.width - speedChoices.spacing * 2) / 3
            text: view.hub.tr("hardwareSpeed." + modelData); selected: view.speed === modelData; checkable: true
            onClicked: { view.speed = modelData; view.queueKeyboard() }
          }
        }
      }
    }
    Repeater {
      model: view.effect === "Breathe" ? 2 : view.effect === "Static" || view.effect === "Pulse" ? 1 : 0
      delegate: Column {
        id: colorGroup
        required property int index
        readonly property var channels: view.colorChannels(index)
        readonly property var defaultChannels: view.defaultColors[index]
        readonly property string colorLabel: view.hub.tr(index === 0 ? "hardwareColor" : "hardwareColor2")
        readonly property bool editing: view.openColorPicker === index
        readonly property color currentColor: Qt.rgba(channels[0] / 255, channels[1] / 255, channels[2] / 255, 1)
        width: view.width; spacing: 6
        // Escape from any custom control returns to the matching color's disclosure.
        Keys.onEscapePressed: function(event) {
          if (!editing) { event.accepted = false; return }
          view.hub.withoutPanelMotion(function() {
            view.openColorPicker = -1
            pickColor.forceActiveFocus()
          })
        }
        Rectangle { width: parent.width; height: 1; color: "#383838" }
        RowLayout {
          width: parent.width; spacing: 8
          Rectangle {
            implicitWidth: 16; implicitHeight: 16; radius: 4
            color: colorGroup.currentColor; border.color: "#808080"; border.width: 1
          }
          Caption {
            Layout.fillWidth: true
            text: colorGroup.colorLabel; color: view.hub.mutedInk; elide: Text.ElideRight
          }
          IslandButton {
            id: pickColor
            objectName: "hardware.pickColor." + colorGroup.index
            hub: view.hub; text: view.hub.tr("hardwarePickColor")
            accessibleName: view.hub.tr("hardwarePickColorName").arg(colorGroup.colorLabel)
            checkable: true; selected: colorGroup.editing
            instantActivation: true
            onClicked: {
              view.effectChoicesOpen = false
              view.openColorPicker = selected ? -1 : colorGroup.index
            }
          }
        }
        KeyboardColorPicker {
          objectName: "hardware.picker." + colorGroup.index
          hub: view.hub; width: parent.width; expanded: colorGroup.editing
          selectedColor: colorGroup.currentColor
          onColorEdited: function(choice) {
            view.setColor(colorGroup.index, [Math.round(choice.r * 255), Math.round(choice.g * 255), Math.round(choice.b * 255)])
          }
        }
        Column {
          width: parent.width; spacing: 6; visible: colorGroup.editing
          Repeater { model: ["hardwareRed", "hardwareGreen", "hardwareBlue"]
            delegate: Row {
              required property int index
              required property string modelData
              width: colorGroup.width; spacing: 8
              Caption { width: 48; text: view.hub.tr(modelData); anchors.verticalCenter: parent.verticalCenter }
              Slider { objectName: "hardware.slider." + colorGroup.index + "." + index
                width: parent.width - 128; value: colorGroup.channels[index]
                Accessible.name: view.hub.tr(modelData)
                onMoved: view.editChannel(colorGroup.index, index, Math.round(value))
              }
              Field { objectName: "hardware.color." + colorGroup.index + "." + index
                value: colorGroup.channels[index]; label: view.hub.tr(modelData)
                onEdited: function(number) { view.editChannel(colorGroup.index, index, number) }
              }
            }
          }
          IslandButton {
            objectName: "hardware.resetColor." + colorGroup.index
            anchors.right: parent.right
            hub: view.hub; text: view.hub.tr("hardwareResetColor")
            accessibleName: view.hub.tr("hardwareResetColorName").arg(colorGroup.colorLabel)
            enabled: colorGroup.channels.some((value, channel) => value !== colorGroup.defaultChannels[channel])
            onClicked: view.setColor(colorGroup.index, colorGroup.defaultChannels)
          }
        }
      }
    }
    IslandButton { objectName: "hardware.applyRgb"; hub: view.hub; width: parent.width; primary: true
      visible: !!view.error && view.pendingAction !== "slash"; enabled: !view.busy
      submitState: request.running && view.pendingAction === "rgb" ? "loading" : "idle"
      text: view.hub.tr(request.running && view.pendingAction === "rgb" ? "hardwareApplying" : "hardwareApplyRgb")
      onClicked: view.queueKeyboard()
    }
  }

  Column {
    width: parent.width; spacing: 8; visible: view.ready && view.section === "slash"
    Caption {
      width: parent.width; visible: !view.slash; wrapMode: Text.Wrap
      text: view.hub.tr("hardwareSlashUnavailable")
    }
    Column {
      width: parent.width; spacing: 8; visible: !!view.slash
      IslandButton {
        objectName: "hardware.slash.enabled"
        hub: view.hub; width: parent.width; enabled: !view.busy
        // Inline loading/success feedback confirms Slash power toggles without locking repeat actions.
        submitState: request.running && view.pendingAction === "slash" && view.pendingSlashSetting === "enabled" ? "loading"
          : view.confirmedSlashSetting === "enabled" ? "success" : "idle"
        text: view.hub.tr(view.slash && view.slash.enabled ? "hardwareSlashOn" : "hardwareSlashOff")
        checkable: true; selected: !!view.slash && view.slash.enabled
        onClicked: {
          view.slashModesOpen = false
          view.setSlash("enabled", !view.slash.enabled)
        }
      }
      RowLayout {
        width: parent.width; spacing: 8
        Caption { text: view.hub.tr("hardwareBrightness"); color: view.hub.mutedInk }
        Slider {
          id: slashBrightness
          objectName: "hardware.slash.brightness"
          Layout.fillWidth: true
          enabled: !view.busy && !!view.slash && view.slash.enabled
          value: view.slash ? view.slash.brightness : 0
          Accessible.name: view.hub.tr("hardwareSlashBrightness")
          function reset() { value = Qt.binding(() => view.slash ? view.slash.brightness : 0) }
          // Let the user drag freely, then write once on release. Keyboard steps commit immediately.
          onPressedChanged: if (!pressed) { view.instantSlashBrightness = false; view.setSlash("brightness", value) }
          onMoved: if (!pressed) { view.instantSlashBrightness = true; view.setSlash("brightness", value) }
        }
        Caption {
          Layout.preferredWidth: 28
          horizontalAlignment: Text.AlignRight
          text: slashBrightness.value
        }
        // The Slash light sits on the back of the lid; keep a fixed slot so confirmation never shifts the slider.
        Item {
          Layout.preferredWidth: 14
          Layout.preferredHeight: 16
          Caption {
            id: slashBrightnessConfirmed
            objectName: "hardware.slash.brightness.confirmed"
            anchors.centerIn: parent
            readonly property bool active: view.confirmedSlashSetting === "brightness"
            readonly property bool motion: view.hub.motionEnabled && !view.instantSlashBrightness
            text: "✓"
            font.pixelSize: 11
            font.bold: true
            color: view.hub.ink
            opacity: active ? 1 : 0
            scale: active || !motion ? 1 : 0.9
            visible: opacity > 0
            Behavior on opacity { enabled: slashBrightnessConfirmed.motion; NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
            Behavior on scale { enabled: slashBrightnessConfirmed.motion; NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
          }
        }
      }
      Column {
        width: parent.width; spacing: 6
        Keys.onEscapePressed: function(event) {
          if (!view.slashModesOpen) { event.accepted = false; return }
          view.hub.withoutPanelMotion(function() {
            view.slashModesOpen = false
            slashMode.forceActiveFocus()
          })
        }
        RowLayout {
          width: parent.width; spacing: 8
          Caption {
            Layout.fillWidth: true; wrapMode: Text.Wrap; color: view.hub.mutedInk
            text: view.hub.tr("hardwareSlashAnimation")
          }
          IslandButton {
            id: slashMode
            objectName: "hardware.slash.mode"
            Layout.preferredWidth: 148
            hub: view.hub; enabled: !view.busy && !!view.slash && view.slash.enabled
            submitState: request.running && view.pendingAction === "slash" && view.pendingSlashSetting === "mode" ? "loading"
              : view.confirmedSlashSetting === "mode" ? "success" : "idle"
            text: view.slash && view.slash.mode
              ? view.hub.tr("hardwareSlashMode." + view.slash.mode) : view.hub.tr("hardwareSlashUnknownMode")
            accessibleName: view.hub.tr("hardwareSlashModeChoice").arg(text)
            checkable: true; selected: view.slashModesOpen
            instantActivation: true
            onClicked: view.slashModesOpen = !view.slashModesOpen
            Row {
              anchors.right: parent.right; anchors.rightMargin: 10
              anchors.verticalCenter: parent.verticalCenter
              rotation: slashMode.selected ? 180 : 0
              Behavior on rotation { enabled: view.hub.motionEnabled && !view.hub.instantPanelChange; NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
              Rectangle { width: 5; height: 1.5; rotation: 45; color: view.hub.mutedInk }
              Rectangle { width: 5; height: 1.5; rotation: -45; color: view.hub.mutedInk }
            }
          }
        }
        Flow {
          width: parent.width; spacing: 6; visible: view.slashModesOpen
          Repeater {
            model: view.slash ? view.slash.modes : []
            delegate: IslandButton {
              id: animation
              required property string modelData
              objectName: "hardware.slash.mode." + modelData
              hub: view.hub; enabled: !view.busy
              text: view.hub.tr("hardwareSlashMode." + modelData)
              checkable: true; selected: !!view.slash && view.slash.mode === modelData
              instantActivation: true
              onClicked: {
                if (animation.activeFocus) slashMode.forceActiveFocus()
                view.slashModesOpen = false
                view.setSlash("mode", modelData)
              }
            }
          }
        }
      }
    }
  }

  Column {
    width: parent.width; spacing: 8; visible: view.ready && view.section === "fans"
    Caption { width: parent.width; text: view.hub.tr("hardwareActiveProfile").arg(view.snapshot.activeProfile || "—"); color: view.hub.mutedInk }
    Caption { width: parent.width; text: view.hub.tr("hardwareReadings").arg(view.snapshot.cpuTemp === null ? "—" : view.snapshot.cpuTemp).arg(view.snapshot.rpm ? view.snapshot.rpm[view.fan] : "—"); wrapMode: Text.Wrap }
    Row { width: parent.width; spacing: 6
      Repeater { model: view.snapshot.profiles ? Object.keys(view.snapshot.profiles) : []
        delegate: IslandButton { required property string modelData; objectName: "hardware.profile." + modelData; hub: view.hub; width: (view.width - 12) / 3
          text: view.hub.tr("hardwareProfile." + modelData); selected: view.profile === modelData; checkable: true; enabled: !view.busy && !view.curveHasEdits
          onClicked: { view.profile = modelData; view.loadCurve() }
        }
      }
    }
    Row { width: parent.width; spacing: 6
      Repeater { model: view.currentFans
        delegate: IslandButton { required property string modelData; objectName: "hardware.fan." + modelData; hub: view.hub; width: (view.width - (view.currentFans.length - 1) * 6) / view.currentFans.length
          text: view.hub.tr("hardwareFan." + modelData); selected: view.fan === modelData; checkable: true; enabled: !view.busy && !view.curveHasEdits
          onClicked: { view.fan = modelData; view.loadCurve() }
        }
      }
    }
    Row { width: parent.width; spacing: 6
      Repeater { model: ["copy", "paste", "save", "load"]
        delegate: IslandButton { required property string modelData
          objectName: "hardware." + modelData; hub: view.hub; width: (view.width - 18) / 4
          // Inline copy/paste/save/load confirmation stays inside the fixed quarter-width slot.
          submitState: request.running && view.pendingAction === modelData ? "loading"
            : view.transferConfirmedAction === modelData ? "success" : "idle"
          text: view.hub.tr(view.transferConfirmedAction === modelData ? "hardwareTransferDone." + modelData : "hardwareTransfer." + modelData)
          accessibleName: view.hub.tr("hardwareTransferName." + modelData)
          enabled: !view.busy && view.points.length === 8
          onClicked: view.transferCurve(modelData)
        }
      }
    }
    Item {
      id: curveGraph
      objectName: "hardware.graph"
      width: parent.width
      height: 160
      visible: view.points.length > 0
      enabled: !view.busy
      Accessible.role: Accessible.Grouping
      Accessible.name: view.hub.tr("hardwareGraph")
      readonly property int plotLeft: 39
      readonly property int plotRight: width - 16
      readonly property int plotTop: 14
      readonly property int plotBottom: height - 24
      readonly property real plotWidth: Math.max(1, plotRight - plotLeft)
      readonly property real plotHeight: plotBottom - plotTop

      function xFor(temp) { return plotLeft + (temp - 20) * plotWidth / 80 }
      function yFor(pwm) { return plotBottom - pwm * plotHeight / 255 }
      function nearestPoint(x, y) {
        var nearest = -1
        var limit = 14 * 14
        for (var i = 0; i < view.points.length; i++) {
          var point = view.points[i]
          var dx = xFor(point.temp) - x
          var dy = yFor(point.pwm) - y
          var distance = dx * dx + dy * dy
          if (distance < limit || (distance === limit && i === view.selectedPoint)) {
            limit = distance
            nearest = i
          }
        }
        return nearest
      }

      function nextCoincidentPoint(index) {
        var selected = view.points[index]
        for (var offset = 1; offset < view.points.length; offset++) {
          var candidate = (index + offset) % view.points.length
          var point = view.points[candidate]
          if (point.temp === selected.temp && point.pwm === selected.pwm) return candidate
        }
        return index
      }

      Canvas {
        anchors.fill: parent
        property var curve: view.points
        onCurveChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
          var ctx = getContext("2d")
          ctx.reset()
          ctx.strokeStyle = "#505050"
          ctx.lineWidth = 1
          ctx.beginPath()
          for (var i = 0; i < 3; i++) {
            var y = curveGraph.plotTop + i * curveGraph.plotHeight / 2
            ctx.moveTo(curveGraph.plotLeft, y)
            ctx.lineTo(curveGraph.plotRight, y)
          }
          for (var j = 0; j < 3; j++) {
            var x = curveGraph.plotLeft + j * curveGraph.plotWidth / 2
            ctx.moveTo(x, curveGraph.plotTop)
            ctx.lineTo(x, curveGraph.plotBottom)
          }
          ctx.stroke()
          ctx.strokeStyle = "#dedede"
          ctx.lineWidth = 2
          ctx.beginPath()
          for (var k = 0; k < curve.length; k++) {
            var pointX = curveGraph.xFor(curve[k].temp)
            var pointY = curveGraph.yFor(curve[k].pwm)
            if (k) ctx.lineTo(pointX, pointY)
            else ctx.moveTo(pointX, pointY)
          }
          ctx.stroke()
        }
      }
      Repeater {
        model: [100, 50, 0]
        delegate: Caption {
          required property int modelData
          x: curveGraph.plotLeft - implicitWidth - 6
          y: curveGraph.plotBottom - modelData * curveGraph.plotHeight / 100 - height / 2
          text: modelData + "%"
          font.pixelSize: 10
          color: view.hub.mutedInk
        }
      }
      Repeater {
        model: [20, 60, 100]
        delegate: Caption {
          required property int modelData
          x: Math.min(curveGraph.width - width, curveGraph.xFor(modelData) - width / 2)
          y: curveGraph.plotBottom + 8
          text: modelData + "°C"
          font.pixelSize: 10
          color: view.hub.mutedInk
        }
      }
      Repeater {
        id: handles
        model: view.points.length
        delegate: Item {
          id: handle
          required property int index
          readonly property var point: view.points[index]
          readonly property bool selected: index === view.selectedPoint
          objectName: "hardware.point." + index
          width: 28
          height: 28
          x: curveGraph.xFor(point.temp) - width / 2
          y: curveGraph.yFor(point.pwm) - height / 2
          z: selected ? 1 : 0
          activeFocusOnTab: true
          onActiveFocusChanged: if (activeFocus) {
            view.selectPoint(index)
            if (pointer.draggedPoint < 0) view.hub.revealFocus(this)
          }
          Accessible.role: Accessible.Button
          Accessible.name: view.hub.tr("hardwarePointValue").arg(index + 1).arg(point.temp).arg(view.dutyPercent(point.pwm))
          Accessible.checkable: true
          Accessible.checked: selected
          Accessible.onPressAction: forceActiveFocus()
          Keys.onPressed: function(event) {
            var temp = point.temp
            var pwm = point.pwm
            if (event.key === Qt.Key_Left) temp--
            else if (event.key === Qt.Key_Right) temp++
            else if (event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
              var percent = view.dutyPercent(pwm)
              var adjusted = percent + (event.key === Qt.Key_Up ? 1 : -1)
              if (adjusted >= 0 && adjusted <= 100) pwm = Math.round(adjusted * 255 / 100)
            } else return
            view.editPoint(index, temp, pwm)
            event.accepted = true
          }
          Rectangle {
            anchors.centerIn: parent
            width: handle.selected ? 16 : 9
            height: width
            radius: width / 2
            color: handle.selected || pointer.hoveredPoint === handle.index ? view.hub.ink : "#b7b7b7"
            border.width: handle.selected ? 2 : 1
            border.color: "#242424"
          }
          Rectangle {
            anchors.centerIn: parent
            visible: handle.activeFocus
            width: 22
            height: width
            radius: width / 2
            color: "transparent"
            border.color: view.hub.ink
          }
        }
      }
      MouseArea {
        id: pointer
        anchors.fill: parent
        z: 2
        hoverEnabled: true
        preventStealing: true
        readonly property int hoveredPoint: containsMouse ? curveGraph.nearestPoint(mouseX, mouseY) : -1
        cursorShape: pressed ? Qt.ClosedHandCursor : hoveredPoint >= 0 ? Qt.OpenHandCursor : Qt.ArrowCursor
        property int draggedPoint: -1
        property point start
        property var original: null
        property bool startedDrag: false
        property bool cycleOnRelease: false

        onPressed: function(mouse) {
          var index = curveGraph.nearestPoint(mouse.x, mouse.y)
          if (index < 0) {
            mouse.accepted = false
            return
          }
          view.commitPointFields()
          draggedPoint = index
          startedDrag = false
          cycleOnRelease = index === view.selectedPoint
          view.selectPoint(index)
          handles.itemAt(index).forceActiveFocus(Qt.MouseFocusReason)
          start = Qt.point(mouse.x, mouse.y)
          original = view.points[index]
        }
        onPositionChanged: function(mouse) {
          if (draggedPoint < 0) return
          var dx = mouse.x - start.x
          var dy = mouse.y - start.y
          if (!startedDrag && dx * dx + dy * dy < 9) return
          startedDrag = true
          var temp = original.temp + Math.round(dx * 80 / curveGraph.plotWidth)
          var pwm = original.pwm - Math.round(dy * 255 / curveGraph.plotHeight)
          view.editPoint(draggedPoint, temp, pwm)
        }
        onReleased: {
          if (draggedPoint >= 0 && !startedDrag && cycleOnRelease) {
            var next = curveGraph.nextCoincidentPoint(draggedPoint)
            if (next !== draggedPoint) {
              view.selectPoint(next)
              handles.itemAt(next).forceActiveFocus(Qt.MouseFocusReason)
            }
          }
          draggedPoint = -1
        }
        onCanceled: draggedPoint = -1
      }
    }
    Row {
      id: pointInspector
      width: parent.width
      spacing: 8
      readonly property real fieldWidth: Math.max(44, Math.min((width - 100) / 2,
        Math.max(72, tempLabel.implicitWidth, dutyLabel.implicitWidth)))
      visible: !!view.point
      enabled: !view.busy
      Caption {
        width: Math.max(0, pointInspector.width - 2 * pointInspector.fieldWidth - 16)
        anchors.verticalCenter: parent.verticalCenter
        text: view.hub.tr("hardwareSelectedPoint").arg(view.selectedPoint + 1).arg(view.points.length)
        font.bold: true
        elide: Text.ElideRight
      }
      Column {
        spacing: 4
        Caption {
          id: tempLabel
          width: pointInspector.fieldWidth
          text: view.hub.tr("hardwareTemp")
          color: view.hub.mutedInk
          elide: Text.ElideRight
        }
        Field {
          id: tempField
          objectName: "hardware.temp." + view.selectedPoint
          width: pointInspector.fieldWidth
          minimum: 20
          maximum: 100
          value: view.point ? view.point.temp : 20
          label: view.hub.tr("hardwarePointTemp").arg(view.selectedPoint + 1)
          commitOnFinish: true
          onEdited: function(number) { if (view.point) view.editPoint(view.selectedPoint, number, view.point.pwm) }
        }
      }
      Column {
        spacing: 4
        Caption {
          id: dutyLabel
          width: pointInspector.fieldWidth
          text: view.hub.tr("hardwareDuty")
          color: view.hub.mutedInk
          elide: Text.ElideRight
        }
        Field {
          id: dutyField
          objectName: "hardware.duty." + view.selectedPoint
          width: pointInspector.fieldWidth
          maximum: 100
          value: view.point ? view.dutyPercent(view.point.pwm) : 0
          label: view.hub.tr("hardwarePointDuty").arg(view.selectedPoint + 1)
          commitOnFinish: true
          onEdited: function(number) { if (view.point) view.editPoint(view.selectedPoint, view.point.temp, Math.round(number * 255 / 100)) }
        }
      }
    }
    Caption { width: parent.width; text: view.hub.tr(view.curveHasEdits ? "hardwareUnsaved" : "hardwareFanHelp"); wrapMode: Text.Wrap; color: view.hub.mutedInk }
    IslandButton { objectName: "hardware.enableCurve"; hub: view.hub; width: parent.width; text: view.hub.tr(view.curveEnabled ? "hardwareCustomOn" : "hardwareCustomOff"); selected: view.curveEnabled; checkable: true; enabled: !view.busy
      onClicked: { view.commitPointFields(); view.curveEnabled = !view.curveEnabled; view.curveDirty = true }
    }
    Row { width: parent.width; spacing: 8
      IslandButton { objectName: "hardware.applyCurve"; hub: view.hub; width: (parent.width - 8) / 2; primary: true
        submitState: view.curveSubmitState
        text: view.hub.tr(view.curveSubmitState === "loading" ? "hardwareApplying" : view.curveSubmitState === "success" ? "hardwareApplied" : "hardwareApplyCurve")
        enabled: !view.busy && view.curveHasEdits
        onClicked: view.transferCurve("curve")
      }
      IslandButton { objectName: "hardware.discard"; hub: view.hub; width: (parent.width - 8) / 2; text: view.hub.tr("hardwareDiscard"); enabled: !view.busy && view.curveHasEdits; onClicked: view.loadCurve() }
    }
    // Confirm BIOS restore inline because the top receipt may be scrolled offscreen in Fans.
    IslandButton {
      objectName: "hardware.bios"
      hub: view.hub
      width: parent.width
      submitState: view.biosSubmitState
      text: view.hub.tr(view.biosSubmitState === "loading" ? "hardwareApplying" : view.biosSubmitState === "success" ? "hardwareBiosRestored" : "hardwareUseBios")
      enabled: !view.busy && view.currentFans.length > 0
      onClicked: view.send({action: "firmware", profile: view.profile, fan: view.fan})
    }
  }
}
