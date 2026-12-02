pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Commons
import "DisplayArrangement.js" as Arrangement

// Display arrangement and output configuration view: lets users select
// monitors, drag or nudge tiles on an arrangement map, toggle outputs,
// change rotation/refresh rate, and preview/confirm/revert layout edits.
ColumnLayout {
  id: view
  // ---- Inputs, draft state, and derived output model ----
  required property var hub
  required property var status
  property string error: ""
  property bool busy: false
  property string selectedName: ""
  property string generation: ""
  property var edits: ({})
  property var drag: null
  property bool showRates: false
  property string lastRequestAction: ""
  property bool confirmSucceeded: false
  readonly property bool motionActive: view.hub.motionEnabled
  onSelectedNameChanged: showRates = false
  Timer { id: displaySuccessTimer; interval: 1800; onTriggered: view.confirmSucceeded = false }
  onMotionActiveChanged: if (!motionActive) { displayStatusReveal.stop(); displayStatus.opacity = 1 }
  onEditsChanged: if (Object.keys(edits).length > 0) { displaySuccessTimer.stop(); confirmSucceeded = false }
  onErrorChanged: if (error) { displaySuccessTimer.stop(); confirmSucceeded = false }
  readonly property var rows: (status.displays || []).map(row => Object.assign({}, row, edits[row.name]))
  readonly property var selected: rows.find(row => row.name === selectedName)
  readonly property var pending: status.pending || null
  readonly property var conflict: Arrangement.conflict(rows)
  readonly property bool canApply: !!generation && Object.keys(edits).length > 0 && Arrangement.tiles(rows).length > 0 && !conflict.length
  readonly property bool locked: !!pending || busy
  readonly property var viewport: drag ? drag.viewport : Arrangement.bounds(rows)
  signal request(string action, var fields)
  spacing: 8

  // ---- Sync, confirmation focus, and status-banner timers ----
  // Resets draft state when backend generation changes or a preview starts,
  // and keeps the Keep Changes button focused during live confirmation.
  function sync() {
    if (status.generation !== generation || pending) {
      generation = status.generation || ""
      edits = {}
      drag = null
      showRates = false
    }
    if (rows.length && !selected) selectedName = rows[0].name
  }

  onStatusChanged: sync()
  Component.onCompleted: sync()
  onVisibleChanged: {
    if (visible && pending) Qt.callLater(focusConfirmation)
    if (!visible) {
      displaySuccessTimer.stop()
      confirmSucceeded = false
      displayStatusReveal.stop()
      displayStatus.opacity = 1
    }
  }
  onBusyChanged: {
    if (busy) {
      displaySuccessTimer.stop()
      confirmSucceeded = false
    } else {
      if (lastRequestAction === "confirm" && !pending && !error) {
        confirmSucceeded = true
        displaySuccessTimer.restart()
      }
      lastRequestAction = ""
      if (pending && !pendingWasFocused) Qt.callLater(focusConfirmation)
    }
  }
  onPendingChanged: {
    if (pending) {
      displaySuccessTimer.stop()
      confirmSucceeded = false
      if (!pendingWasFocused) Qt.callLater(focusConfirmation)
    }
  }
  property string focusedToken: ""
  readonly property bool confirmationHasFocus: keep.activeFocus
  readonly property bool pendingWasFocused: !!pending && pending.token === focusedToken

  function focusConfirmation() {
    if (pending && visible && !busy) {
      focusedToken = pending.token
      keep.forceActiveFocus()
    }
  }

  // ---- Draft mutation and arrangement helpers ----
  // Updates staged per-output edits while pruning values matching live state.
  function change(name, fields) {
    const base = status.displays.find(row => row.name === name)
    if (!base || locked) return
    const updated = Object.assign({}, edits)
    const changed = Object.assign({}, updated[name], fields)
    for (const key of ["enabled", "transform", "refreshMode"])
      if (changed[key] === base[key]) delete changed[key]
    if (!Object.assign({}, base, changed).enabled) delete changed.refreshMode
    // Positions travel as a pair, including when only one axis moved.
    if (changed.x === base.x && changed.y === base.y) {
      delete changed.x
      delete changed.y
    }
    if (Object.keys(changed).length) updated[name] = changed
    else delete updated[name]
    edits = updated
  }

  // Enables or disables the selected display, auto-placing re-enabled tiles
  // outside existing outputs if their previous coordinates overlap.
  function toggle() {
    if (!selected) return
    const fields = {enabled: !selected.enabled}
    if (fields.enabled && !selected.mirror) {
      const others = Arrangement.tiles(rows).filter(row => row.name !== selectedName)
      // A disabled output can inherit an automatic or stale position. Give
      // it a non-overlapping starting point when its old spot is occupied.
      if (others.some(other => Arrangement.overlaps(selected, other))) {
        const bounds = Arrangement.bounds(others)
        fields.x = bounds.x + bounds.width
        fields.y = bounds.y
      }
    }
    change(selectedName, fields)
  }

  // Refresh-rate matching and display formatting helpers.
  function sameRate(left, right) {
    return Math.abs(Number((left || "").split("@")[1]) - Number((right || "").split("@")[1])) <= 0.011
  }

  function rateLabel(mode) {
    const rate = Number((mode || "").split("@")[1])
    return rate > 0 ? hub.tr("displayHz").arg(rate.toLocaleString(Qt.locale(), "f", rate % 1 ? 2 : 0))
      : hub.tr("displayRateUnknown")
  }

  // Keyboard nudging and pointer drag tracking against a frozen map viewport.
  function nudge(name, dx, dy, modifiers) {
    const row = rows.find(output => output.name === name)
    if (!row || !row.enabled || row.mirror) return
    selectedName = name
    const step = modifiers & Qt.ShiftModifier ? 1 : 10
    change(name, {x: row.x + dx * step, y: row.y + dy * step})
  }

  function startDrag(row, point) {
    selectedName = row.name
    // Freeze the map scale and origin while the pointer moves a tile.
    drag = {viewport: viewport, scale: map.factor, start: point, x: row.x, y: row.y}
  }

  function moveDrag(row, point) {
    if (!drag || drag.scale <= 0) return
    const x = drag.x + (point.x - drag.start.x) / drag.scale
    const y = drag.y + (point.y - drag.start.y) / drag.scale
    change(row.name, Arrangement.snap(row, rows, x, y, Math.min(100, 6 / drag.scale)))
  }

  // ---- Shared caption primitive & section title ----
  component Caption: Text {
    Layout.fillWidth: true
    color: view.hub.mutedInk
    font.family: Style.font.family
    font.pixelSize: 12
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
  }

  Caption {
    text: view.hub.tr("displayArrangement")
    color: view.hub.ink
    font.pixelSize: 16
    font.bold: true
  }

  // ---- Output selector list ----
  ColumnLayout {
    Layout.fillWidth: true
    spacing: 4
    Repeater {
      model: view.rows.length
      delegate: IslandButton {
        required property int index
        readonly property var output: view.rows[index]
        objectName: "displaySelect-" + output.name
        hub: view.hub
        Layout.fillWidth: true
        enabled: !view.locked
        selected: view.selectedName === output.name
        checkable: true
        text: view.hub.tr(output.enabled ? "displayRowOn" : "displayRowOff").arg(output.model).arg(output.name)
        onClicked: view.selectedName = output.name
      }
    }
  }

  // ---- Interactive 2D display arrangement map ----
  // Scales active non-mirrored displays into a fixed-height canvas supporting
  // pointer drag-and-snap as well as arrow-key nudging (Shift for 1px steps).
  Rectangle {
    id: map
    objectName: "displayArrangementMap"
    visible: Arrangement.tiles(view.rows).length > 0
    Layout.fillWidth: true
    Layout.preferredHeight: 146
    clip: true
    radius: 10
    color: "#181818"
    border.color: view.hub.hairline
    readonly property real factor: Math.max(.00001, Math.min((width - 32) / view.viewport.width, (height - 28) / view.viewport.height))
    readonly property real originX: (width - view.viewport.width * factor) / 2
    readonly property real originY: (height - view.viewport.height * factor) / 2

    Repeater {
      model: view.rows.length
      delegate: Rectangle {
        id: tile
        required property int index
        readonly property var output: view.rows[index]
        readonly property var extent: Arrangement.size(output)
        objectName: "displayTile-" + output.name
        visible: output.enabled && !output.mirror
        enabled: !view.locked
        activeFocusOnTab: visible
        x: map.originX + (output.x - view.viewport.x) * map.factor
        y: map.originY + (output.y - view.viewport.y) * map.factor
        width: Math.max(1, extent.width * map.factor)
        height: Math.max(1, extent.height * map.factor)
        radius: 5
        color: view.selectedName === output.name ? "#515151" : "#2d2d2d"
        border.width: activeFocus || view.conflict.includes(output.name) ? 2 : 1
        border.color: activeFocus ? view.hub.ink : view.conflict.includes(output.name) ? "#e2ac91" : "#777777"
        z: view.selectedName === output.name ? 1 : 0
        Accessible.role: Accessible.Button
        Accessible.name: view.hub.tr("displayTile").arg(output.name).arg(String(output.x)).arg(String(output.y))
        Accessible.onPressAction: forceActiveFocus()
        onActiveFocusChanged: if (activeFocus) {
          view.selectedName = output.name
          view.hub.revealFocus(tile)
        }
        Keys.onLeftPressed: event => view.nudge(output.name, -1, 0, event.modifiers)
        Keys.onRightPressed: event => view.nudge(output.name, 1, 0, event.modifiers)
        Keys.onUpPressed: event => view.nudge(output.name, 0, -1, event.modifiers)
        Keys.onDownPressed: event => view.nudge(output.name, 0, 1, event.modifiers)
        Text {
          anchors.centerIn: parent
          width: Math.max(0, parent.width - 6)
          horizontalAlignment: Text.AlignHCenter
          elide: Text.ElideRight
          text: tile.output.name
          textFormat: Text.PlainText
          color: view.hub.ink
          font.family: Style.font.family
          font.pixelSize: 11
        }
        MouseArea {
          anchors.fill: parent
          preventStealing: true
          cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
          property bool moved: false
          onPressed: mouse => {
            tile.forceActiveFocus()
            moved = false
            view.startDrag(tile.output, mapToItem(map, mouse.x, mouse.y))
          }
          onPositionChanged: mouse => {
            if (!pressed || !view.drag) return
            const point = mapToItem(map, mouse.x, mouse.y)
            if (!moved && Math.hypot(point.x - view.drag.start.x, point.y - view.drag.start.y) < 4) return
            moved = true
            view.moveDrag(tile.output, point)
          }
          onReleased: view.drag = null
          onCanceled: view.drag = null
        }
      }
    }
  }

  Caption {
    visible: map.visible && !view.pending
    text: view.hub.tr("displayMapHelp")
  }

  // ---- Selected display controls: power toggle & coordinates ----
  RowLayout {
    Layout.fillWidth: true
    visible: !!view.selected && !view.pending
    IslandButton {
      objectName: "displayToggle"
      hub: view.hub
      text: view.hub.tr(view.selected && view.selected.enabled ? "displayTurnOff" : "displayTurnOn")
      enabled: !view.locked && !!view.selected
      onClicked: view.toggle()
    }
    Caption {
      visible: !!view.selected && !view.selected.mirror
      text: view.selected ? view.hub.tr("displayPosition").arg(String(view.selected.x)).arg(String(view.selected.y)) : ""
    }
  }

  // ---- Selected display rotation selector ----
  RowLayout {
    Layout.fillWidth: true
    visible: !!view.selected && !view.selected.mirror && !view.pending
    spacing: 4
    Caption { text: view.hub.tr("displayOrientation") }
    Repeater {
      model: ["displayRotation0", "displayRotation90", "displayRotation180", "displayRotation270"]
      delegate: IslandButton {
        required property int index
        required property string modelData
        objectName: "displayRotation-" + index
        hub: view.hub
        Layout.minimumWidth: 48
        enabled: !view.locked && !!view.selected && view.selected.enabled
        selected: !!view.selected && view.selected.transform === index
        checkable: true
        text: view.hub.tr(modelData)
        onClicked: view.change(view.selectedName, {transform: index})
      }
    }
  }

  // ---- Selected display refresh rate selector & inline picker ----
  RowLayout {
    Layout.fillWidth: true
    visible: !!view.selected && view.selected.enabled && !view.selected.mirror && !view.pending
    Caption { text: view.hub.tr("displayRefreshRate") }

    IslandButton {
      objectName: "displayRefreshRate"
      hub: view.hub
      text: view.rateLabel(view.selected ? view.selected.refreshMode : "")
        + (enabled ? (view.showRates ? "  ▴" : "  ▾") : "")
      accessibleName: view.hub.tr("displayRefreshRate") + ", "
        + view.rateLabel(view.selected ? view.selected.refreshMode : "")
      Accessible.expanded: view.showRates
      selected: view.showRates
      outlined: enabled
      enabled: !view.locked && !!view.selected && !!view.selected.refreshModes
        && view.selected.refreshModes.length > 0
        && (view.selected.refreshModes.length > 1 || !view.sameRate(view.selected.refreshModes[0], view.selected.refreshMode))
      onClicked: view.showRates = !view.showRates
    }
  }

  Flow {
    id: rateChoices
    // Keep the options inside the layer surface and its keyboard focus grab.
    Layout.fillWidth: true
    visible: view.showRates && !!view.selected && view.selected.enabled && !view.pending
    spacing: 4
    Repeater {
      model: view.selected ? view.selected.refreshModes || [] : []
      delegate: IslandButton {
        required property string modelData
        required property int index
        objectName: "displayRate-" + index
        hub: view.hub
        text: view.rateLabel(modelData)
        selected: !!view.selected && view.sameRate(modelData, view.selected.refreshMode)
        checkable: true
        enabled: rateChoices.visible && !view.locked
        onClicked: {
          const base = view.status.displays.find(row => row.name === view.selectedName)
          const mode = view.sameRate(modelData, base.refreshMode) ? base.refreshMode : modelData
          view.change(view.selectedName, {refreshMode: mode})
        }
      }
    }
  }

  // ---- Mirror / lid-closed notice & semantic status banner ----
  Caption {
    visible: !!view.selected && !view.pending && (!!view.selected.mirror || (view.selected.internal && !!view.status.lidClosed))
    text: !view.selected ? "" : view.selected.mirror ? view.hub.tr("displayMirror").arg(view.selected.mirror)
      : view.hub.tr("displayLidClosed")
  }

  Caption {
    id: displayStatus
    objectName: "displayStatus"
    visible: text.length > 0
    // Track semantic phase rather than countdown text so 1-second ticks do not re-trigger the reveal.
    readonly property string statusPhase: view.error ? "error"
      : view.conflict.length ? "conflict"
      : !view.pending && view.rows.length && !Arrangement.tiles(view.rows).length ? "lastOutput"
      : view.pending ? "pending"
      : view.status.fallback ? "fallback"
      : !view.rows.length ? "empty"
      : Object.keys(view.edits).length ? ""
      : view.status.message ? "message" : ""
    color: view.error || view.conflict.length ? "#e2ac91" : view.hub.mutedInk
    text: view.error || (view.conflict.length ? view.hub.tr("displayOverlap").arg(view.conflict[0]).arg(view.conflict[1])
      : !view.pending && view.rows.length && !Arrangement.tiles(view.rows).length ? view.hub.tr("displayLastOutput")
      : view.pending ? view.hub.tr("displayConfirmCountdown").arg(view.pending.seconds)
      : view.status.fallback ? view.hub.tr("displayRecovery").arg(view.status.fallback)
      : !view.rows.length ? view.hub.tr(view.generation ? "displayInventoryEmpty" : "displayInventory")
      : Object.keys(view.edits).length ? "" : view.status.message || "")
    NumberAnimation { id: displayStatusReveal; target: displayStatus; property: "opacity"; from: 0.6; to: 1; duration: Style.duration(160); easing.type: Easing.OutCubic }
    onStatusPhaseChanged: {
      if (statusPhase && view.visible && view.hub.motionEnabled) displayStatusReveal.restart()
      else { displayStatusReveal.stop(); opacity = 1 }
    }
  }

  // ---- Draft action bar (Reset / Apply) ----
  RowLayout {
    visible: !view.pending
    Item { Layout.fillWidth: true }
    IslandButton {
      hub: view.hub
      text: view.hub.tr("displayResetDraft")
      enabled: !view.locked && Object.keys(view.edits).length > 0
      onClicked: view.edits = {}
    }
    // Scope loading indicators to the requested action so Revert never spins Keep changes.
    IslandButton {
      objectName: "displayApply"
      hub: view.hub
      primary: true
      submitState: view.busy && !view.pending && view.lastRequestAction !== "revert" ? "loading" : view.confirmSucceeded ? "success" : "idle"
      text: view.hub.tr(view.busy ? "displayApplying" : view.confirmSucceeded ? "displayApplied" : "displayApply")
      enabled: view.canApply && !view.locked
      onClicked: {
        view.lastRequestAction = "preview"
        view.request("preview", {generation: view.generation, edits: view.edits})
      }
    }
  }

  // ---- Live preview confirmation bar (Revert / Keep changes) ----
  RowLayout {
    visible: !!view.pending
    Item { Layout.fillWidth: true }
    IslandButton {
      objectName: "displayRevert"
      hub: view.hub
      submitState: view.busy && !!view.pending && view.lastRequestAction === "revert" ? "loading" : "idle"
      text: view.hub.tr("displayRevert")
      enabled: !view.busy
      onClicked: {
        view.lastRequestAction = "revert"
        view.request("revert", {token: view.pending.token})
      }
    }
    IslandButton {
      id: keep
      objectName: "displayKeep"
      hub: view.hub
      primary: true
      submitState: view.busy && !!view.pending && view.lastRequestAction !== "revert" ? "loading" : "idle"
      text: view.hub.tr("displayKeep")
      enabled: !view.busy
      onClicked: {
        view.lastRequestAction = "confirm"
        view.request("confirm", {token: view.pending.token})
      }
    }
  }
}
