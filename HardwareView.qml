import QtQuick
import QtQuick.Controls as Controls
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
  property bool curveEnabled: false
  property bool curveDirty: false
  property string effect: "Static"
  property var rgb: [255, 0, 0]
  property var rgb2: [0, 0, 0]
  property int brightness: 2
  property string speed: "Med"
  property bool keyboardQueued: false
  readonly property bool busy: request.running || keyboardQueued
  readonly property var currentFans: snapshot.profiles && snapshot.profiles[profile] ? Object.keys(snapshot.profiles[profile]) : []

  function loadCurve() {
    var curve = snapshot.profiles && snapshot.profiles[profile] ? snapshot.profiles[profile][fan] : null
    points = curve ? curve.points.map(function(p) { return {temp: p.temp, pwm: p.pwm} }) : []
    curveEnabled = curve ? curve.enabled : false
    curveDirty = false
  }
  function loadState(value, action) {
    snapshot = value; ready = true
    if (!profile) profile = value.activeProfile
    // Applying one feature must not overwrite the other feature's draft.
    // Explicit Reload/reopening uses "status" and reloads both features.
    if ((action === "status" || action === "rgb") && !keyboardQueued) {
      effect = value.effect; rgb = value.rgb; rgb2 = value.rgb2
      brightness = value.brightness; speed = value.speed
    }
    if (action === "status" || action === "curve" || action === "firmware") loadCurve()
  }
  function send(payload) {
    if (request.running) return
    if (payload.action !== "telemetry") { error = ""; receipt = "" }
    pendingAction = payload.action
    request.command = ["python3", decodeURIComponent(Qt.resolvedUrl("Hardware.py").toString().replace(/^file:\/\//, "")), JSON.stringify(payload)]
    request.running = true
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
    send({action: "rgb", effect: effect, rgb: rgb, rgb2: rgb2, brightness: brightness, speed: speed})
  }
  function editPoint(index, key, value) {
    var next = points.map(function(p) { return {temp: p.temp, pwm: p.pwm} })
    next[index][key] = value; points = next; curveDirty = true
  }
  function transferCurve(action) {
    send({action: action, profile: profile, fan: fan, points: points, enabled: curveEnabled})
  }
  function editChannel(second, index, value) {
    var next = (second ? rgb2 : rgb).slice()
    next[index] = value
    if (second) rgb2 = next; else rgb = next
    queueKeyboard()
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
      profile: profile, fan: fan, curveDirty: curveDirty, points: points,
      effect: effect, rgb: rgb, rgb2: rgb2, brightness: brightness, snapshot: snapshot,
      origin: {x: origin.x, y: origin.y}, targets: targets}
  }
  onVisibleChanged: if (visible && !busy) send({action: "status"})
  Component.onCompleted: if (visible) send({action: "status"})
  Timer { id: keyboardUpdate; interval: 80; onTriggered: view.flushKeyboard() }
  Process {
    id: request
    stdout: StdioCollector {}
    stderr: StdioCollector {}
    onExited: function(exitCode, exitStatus) {
      try {
        var result = JSON.parse(stdout.text)
        if (!result.ok) { view.error = result.error; return }
        if (result.state) view.loadState(result.state, view.pendingAction)
        if (result.curve) {
          view.points = result.curve.points
          view.curveEnabled = result.curve.enabled
          view.curveDirty = true
        }
        if (view.pendingAction === "copy") view.receipt = view.hub.tr("hardwareCopied")
        if (view.pendingAction === "paste" || view.pendingAction === "load") view.receipt = view.hub.tr("hardwareCurveLoaded")
        if (result.savedPath) view.receipt = view.hub.tr("hardwarePresetSaved").arg(result.savedPath)
        if (result.backup && view.pendingAction !== "rgb") view.receipt = view.hub.tr("hardwareSaved")
      } catch (e) { view.error = view.hub.tr("hardwareFailed") }
      finally {
        // Acknowledging an older write must not discard newer slider values.
        Qt.callLater(function() { if (!keyboardUpdate.running) view.flushKeyboard() })
      }
    }
  }
  // Sensor reads must not disable fields, interrupt a drag or consume Apply.
  // This process only reads sysfs; ASUS writes remain serialized in request.
  Process {
    id: telemetryRequest
    command: ["python3", decodeURIComponent(Qt.resolvedUrl("Hardware.py").toString().replace(/^file:\/\//, "")), '{"action":"telemetry"}']
    stdout: StdioCollector {}
    onExited: {
      try {
        var result = JSON.parse(stdout.text)
        if (result.ok && result.telemetry) view.snapshot = Object.assign({}, view.snapshot, result.telemetry)
      } catch (e) {}
    }
  }
  Timer { interval: 3000; repeat: true; running: view.visible && view.ready
    onTriggered: if (!view.busy && !view.error && !telemetryRequest.running) telemetryRequest.running = true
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
      onTextEdited: if (acceptableInput) field.edited(Number(text))
      onEditingFinished: text = Qt.binding(function() { return String(field.value) })
      Keys.onReturnPressed: { focus = false }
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

  Row {
    width: parent.width; spacing: 8
    Caption { width: parent.width - 88; text: view.hub.tr("hardware"); font.pixelSize: 18; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
    IslandButton { hub: view.hub; width: 80; text: view.hub.tr(view.busy ? "hardwareLoading" : "hardwareReload"); enabled: !view.busy; onClicked: view.send({action: "status"}) }
  }
  Row {
    width: parent.width; spacing: 8
    IslandButton { objectName: "hardware.keyboard"; hub: view.hub; width: (parent.width - 8) / 2; text: view.hub.tr("hardwareKeyboard"); selected: view.section === "keyboard"; checkable: true; onClicked: view.section = "keyboard" }
    IslandButton { objectName: "hardware.fans"; hub: view.hub; width: (parent.width - 8) / 2; text: view.hub.tr("hardwareFans"); selected: view.section === "fans"; checkable: true; onClicked: view.section = "fans" }
  }
  Caption {
    width: parent.width; visible: !!view.error; text: view.error
    wrapMode: Text.Wrap; color: view.hub.ink; Accessible.role: Accessible.AlertMessage
  }
  Caption { visible: !view.ready && !view.error; text: view.hub.tr("hardwareLoading") }
  Caption { width: parent.width; visible: !!view.receipt; text: view.receipt; wrapMode: Text.Wrap }

  Column {
    width: parent.width; spacing: 12; visible: view.ready && view.section === "keyboard"
    // Keep pointer capture and keyboard editing alive during RGB writes.
    enabled: !request.running || view.pendingAction === "rgb"
    Caption { text: view.hub.tr("hardwareEffect"); color: view.hub.mutedInk }
    Flow { width: parent.width; spacing: 6
      Repeater { model: view.snapshot.effects || []
        delegate: IslandButton { required property string modelData; hub: view.hub
          text: view.hub.tr("hardwareEffect." + modelData); selected: view.effect === modelData; checkable: true
          onClicked: { view.effect = modelData; view.queueKeyboard() }
        }
      }
    }
    Repeater {
      model: view.effect === "Breathe" ? 2 : view.effect === "Static" || view.effect === "Pulse" ? 1 : 0
      delegate: Column {
        id: colorGroup
        required property int index
        width: view.width; spacing: 6
        Caption { text: view.hub.tr(colorGroup.index === 0 ? "hardwareColor" : "hardwareColor2"); color: view.hub.mutedInk }
        Repeater { model: ["hardwareRed", "hardwareGreen", "hardwareBlue"]
          delegate: Row {
            required property int index
            required property string modelData
            width: colorGroup.width; spacing: 8
            Caption { width: 48; text: view.hub.tr(modelData); anchors.verticalCenter: parent.verticalCenter }
            Slider { objectName: "hardware.slider." + colorGroup.index + "." + index
              width: parent.width - 128; value: (colorGroup.index ? view.rgb2 : view.rgb)[index]
              Accessible.name: view.hub.tr(modelData)
              onMoved: view.editChannel(colorGroup.index === 1, index, Math.round(value))
            }
            Field { objectName: "hardware.color." + colorGroup.index + "." + index
              value: (colorGroup.index ? view.rgb2 : view.rgb)[index]; label: view.hub.tr(modelData)
              onEdited: function(number) { view.editChannel(colorGroup.index === 1, index, number) }
            }
          }
        }
      }
    }
    Caption { text: view.hub.tr("hardwareBrightness"); color: view.hub.mutedInk }
    Row { width: parent.width; spacing: 6
      Repeater { model: ["hardwareOff", "hardwareLow", "hardwareMedium", "hardwareHigh"]
        delegate: IslandButton { required property int index; required property string modelData
          hub: view.hub; width: (view.width - 18) / 4; text: view.hub.tr(modelData); selected: view.brightness === index; checkable: true
          objectName: "hardware.brightness." + index
          onClicked: { view.brightness = index; view.queueKeyboard() }
        }
      }
    }
    Row { width: parent.width; spacing: 6; visible: view.effect !== "Static"
      Caption { width: 48; text: view.hub.tr("hardwareSpeed"); anchors.verticalCenter: parent.verticalCenter }
      Repeater { model: ["Low", "Med", "High"]
        delegate: IslandButton { required property string modelData; hub: view.hub; width: (view.width - 66) / 3
          text: view.hub.tr("hardwareSpeed." + modelData); selected: view.speed === modelData; checkable: true
          onClicked: { view.speed = modelData; view.queueKeyboard() }
        }
      }
    }
    Caption { width: parent.width; text: view.hub.tr("hardwareKeyboardLive"); wrapMode: Text.Wrap; color: view.hub.mutedInk }
    IslandButton { objectName: "hardware.applyRgb"; hub: view.hub; width: parent.width; primary: true
      visible: !!view.error; enabled: !view.busy; text: view.hub.tr("hardwareApplyRgb")
      onClicked: view.queueKeyboard()
    }
  }

  Column {
    width: parent.width; spacing: 8; visible: view.ready && view.section === "fans"
    Caption { width: parent.width; text: view.hub.tr("hardwareActiveProfile").arg(view.snapshot.activeProfile || "—"); color: view.hub.mutedInk }
    Caption { width: parent.width; text: view.hub.tr("hardwareReadings").arg(view.snapshot.cpuTemp === null ? "—" : view.snapshot.cpuTemp).arg(view.snapshot.rpm ? view.snapshot.rpm[view.fan] : "—"); wrapMode: Text.Wrap }
    Row { width: parent.width; spacing: 6
      Repeater { model: view.snapshot.profiles ? Object.keys(view.snapshot.profiles) : []
        delegate: IslandButton { required property string modelData; objectName: "hardware.profile." + modelData; hub: view.hub; width: (view.width - 12) / 3
          text: view.hub.tr("hardwareProfile." + modelData); selected: view.profile === modelData; checkable: true; enabled: !view.busy && !view.curveDirty
          onClicked: { view.profile = modelData; view.loadCurve() }
        }
      }
    }
    Row { width: parent.width; spacing: 6
      Repeater { model: view.currentFans
        delegate: IslandButton { required property string modelData; objectName: "hardware.fan." + modelData; hub: view.hub; width: (view.width - (view.currentFans.length - 1) * 6) / view.currentFans.length
          text: view.hub.tr("hardwareFan." + modelData); selected: view.fan === modelData; checkable: true; enabled: !view.busy && !view.curveDirty
          onClicked: { view.fan = modelData; view.loadCurve() }
        }
      }
    }
    Row { width: parent.width; spacing: 6
      Repeater { model: ["copy", "paste", "save", "load"]
        delegate: IslandButton { required property string modelData
          objectName: "hardware." + modelData; hub: view.hub; width: (view.width - 18) / 4
          text: view.hub.tr("hardwareTransfer." + modelData)
          accessibleName: view.hub.tr("hardwareTransferName." + modelData)
          enabled: !view.busy && view.points.length === 8
          onClicked: view.transferCurve(modelData)
        }
      }
    }
    Canvas {
      id: curveGraph; width: parent.width; height: 70
      property var curve: view.points
      onCurveChanged: requestPaint()
      onWidthChanged: requestPaint()
      onPaint: {
        var ctx = getContext("2d"); ctx.reset()
        ctx.strokeStyle = "#505050"; ctx.lineWidth = 1
        ctx.beginPath(); ctx.moveTo(20, 4); ctx.lineTo(20, height - 15); ctx.lineTo(width - 5, height - 15); ctx.stroke()
        ctx.strokeStyle = "#dedede"; ctx.lineWidth = 2; ctx.beginPath()
        for (var i = 0; i < curve.length; i++) {
          var x = 20 + (curve[i].temp - 20) / 80 * (width - 30)
          var y = height - 15 - curve[i].pwm / 255 * (height - 22)
          if (i) ctx.lineTo(x, y); else ctx.moveTo(x, y)
        }
        ctx.stroke(); ctx.fillStyle = "#dedede"
        for (var j = 0; j < curve.length; j++) {
          ctx.beginPath(); ctx.arc(20 + (curve[j].temp - 20) / 80 * (width - 30), height - 15 - curve[j].pwm / 255 * (height - 22), 3, 0, Math.PI * 2); ctx.fill()
        }
      }
      Caption { x: 20; anchors.bottom: parent.bottom; text: "20°C"; font.pixelSize: 10; color: view.hub.mutedInk }
      Caption { anchors.right: parent.right; anchors.bottom: parent.bottom; text: "100°C"; font.pixelSize: 10; color: view.hub.mutedInk }
      Accessible.role: Accessible.StaticText; Accessible.name: view.hub.tr("hardwareGraph")
    }
    Row { width: parent.width; spacing: 8
      Caption { width: 44; text: view.hub.tr("hardwarePoint"); color: view.hub.mutedInk }
      Caption { width: (view.width - 60) / 2; text: view.hub.tr("hardwareTemp"); color: view.hub.mutedInk }
      Caption { text: view.hub.tr("hardwareDuty"); color: view.hub.mutedInk }
    }
    Column { width: parent.width; spacing: 4; enabled: !view.busy
      Repeater { model: view.points.length
        delegate: Row { required property int index; width: view.width; spacing: 8
          Caption { width: 44; text: String(index + 1); anchors.verticalCenter: parent.verticalCenter; color: view.hub.mutedInk }
          Field { objectName: "hardware.temp." + index; width: (view.width - 60) / 2; height: 28; minimum: 20; maximum: 100; value: view.points[index].temp; label: view.hub.tr("hardwarePointTemp").arg(index + 1)
            onEdited: function(number) { view.editPoint(index, "temp", number) }
          }
          Field { objectName: "hardware.duty." + index; width: (view.width - 60) / 2; height: 28; maximum: 100; value: Math.round(view.points[index].pwm / 255 * 100); label: view.hub.tr("hardwarePointDuty").arg(index + 1)
            onEdited: function(number) { view.editPoint(index, "pwm", Math.round(number * 255 / 100)) }
          }
        }
      }
    }
    Caption { width: parent.width; text: view.hub.tr(view.curveDirty ? "hardwareUnsaved" : "hardwareFanHelp"); wrapMode: Text.Wrap; color: view.hub.mutedInk }
    IslandButton { objectName: "hardware.enableCurve"; hub: view.hub; width: parent.width; text: view.hub.tr(view.curveEnabled ? "hardwareCustomOn" : "hardwareCustomOff"); selected: view.curveEnabled; checkable: true; enabled: !view.busy
      onClicked: { view.curveEnabled = !view.curveEnabled; view.curveDirty = true }
    }
    Row { width: parent.width; spacing: 8
      IslandButton { objectName: "hardware.applyCurve"; hub: view.hub; width: (parent.width - 8) / 2; primary: true; text: view.hub.tr("hardwareApplyCurve"); enabled: !view.busy && view.curveDirty
        onClicked: view.send({action: "curve", profile: view.profile, fan: view.fan, points: view.points, enabled: view.curveEnabled})
      }
      IslandButton { objectName: "hardware.discard"; hub: view.hub; width: (parent.width - 8) / 2; text: view.hub.tr("hardwareDiscard"); enabled: !view.busy && view.curveDirty; onClicked: view.loadCurve() }
    }
    IslandButton { objectName: "hardware.bios"; hub: view.hub; width: parent.width; text: view.hub.tr("hardwareUseBios"); enabled: !view.busy && view.currentFans.length > 0
      onClicked: view.send({action: "firmware", profile: view.profile, fan: view.fan})
    }
  }
}
