// Expanded timer panel for starting preset or custom countdowns and controlling an active timer.
import QtQuick
import qs.Commons

Column {
  id: view
  // Timer state binding, accent color, visibility animation reset, and shared plain-text label styling.
  required property var hub
  readonly property var timer: hub.timerState
  readonly property color accent: "#c1c1c1"
  width: 388; spacing: 18
  onVisibleChanged: if (!visible) {
    statusReveal.stop()
    timerStatus.opacity = 1
  }
  component Caption: Text {
    textFormat: Text.PlainText; font.family: Style.font.family
    font.pixelSize: 12; color: view.hub.ink
  }
  // Header icon and dynamic title reflecting active label, completed state, or default timer heading.
  Row {
    width: parent.width; spacing: 10
    Caption { text: "󱎫"; font.pixelSize: 24; color: view.accent; anchors.verticalCenter: parent.verticalCenter }
    Caption { width: parent.width - 38; text: view.timer.active ? (view.timer.label || view.hub.tr("timer")) : view.hub.tr(view.timer.phase === "completed" ? "timerFinished" : "timer"); font.pixelSize: 20; font.bold: true; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight }
  }
  // Active countdown view showing remaining time, status/end time, progress bar, and pause/cancel buttons.
  Column {
    visible: view.timer.active
    width: parent.width; spacing: 12
    Caption {
      width: parent.width; text: view.timer.displayTime
      font.pixelSize: 64; font.weight: Font.Medium; font.features: {"tnum": 1}
      horizontalAlignment: Text.AlignHCenter
      Accessible.role: Accessible.StaticText
      Accessible.name: view.hub.tr("timerRemaining").arg(view.timer.displayTime)
    }
    // Status line displaying paused state or wall-clock end time with subtle reveal on pause changes.
    Caption {
      id: timerStatus
      objectName: "timer.status"
      width: parent.width; horizontalAlignment: Text.AlignHCenter
      readonly property bool pausedState: view.timer.paused
      readonly property bool motionActive: !!view.hub.motionEnabled
      text: pausedState ? view.hub.tr("timerPaused") : view.hub.tr("timerEndsAt").arg(view.timer.endTime)
      color: pausedState ? view.accent : view.hub.mutedInk
      // Transition pause/resume status cleanly without animating second-by-second countdown text.
      Behavior on color { enabled: timerStatus.motionActive; ColorAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
      NumberAnimation { id: statusReveal; target: timerStatus; property: "opacity"; to: 1; duration: Style.duration(160); easing.type: Easing.OutCubic }
      onMotionActiveChanged: if (!motionActive) { statusReveal.stop(); opacity = 1 }
      onPausedStateChanged: {
        if (view.visible && view.timer.active && motionActive) {
          if (!statusReveal.running) opacity = 0.65
          statusReveal.restart()
        } else {
          statusReveal.stop()
          opacity = 1
        }
      }
    }
    // Linear progress bar and pause/resume/cancel action buttons.
    Rectangle {
      width: parent.width; height: 4; radius: 2; color: "#2d2d2d"
      Rectangle { width: parent.width * view.timer.fraction; height: 4; radius: 2; color: view.accent }
    }
    Item { width: 1; height: 4 }
    Row { width: parent.width; spacing: 10
      IslandButton { hub: view.hub; width: (parent.width - 10) / 2; height: 42; primary: true; accent: view.accent
        text: view.hub.tr(view.timer.paused ? "timerResume" : "timerPause")
        onClicked: { if (view.timer.paused) view.timer.resume(); else view.timer.pause() }
      }
      IslandButton { hub: view.hub; width: (parent.width - 10) / 2; height: 42; text: view.hub.tr("timerCancel")
        onClicked: view.timer.cancel()
      }
    }
  }
  // Idle setup form for choosing preset or custom minutes, an optional label, and starting the timer.
  Column {
    visible: !view.timer.active
    width: parent.width; spacing: 14
    Caption { text: view.hub.tr("timerDuration"); color: view.hub.mutedInk }
    // Quick-select minute preset buttons.
    Row { width: parent.width; spacing: 8
      Repeater { model: [5, 15, 25, 45]
        delegate: IslandButton {
          required property int modelData
          hub: view.hub; width: (view.width - 24) / 4; height: 36
          text: view.hub.tr("timerMinutes").arg(modelData); accent: view.accent
          selected: view.timer.minutes === modelData; checkable: true
          enabled: view.timer.ready; onClicked: view.timer.setMinutes(modelData)
        }
      }
    }
    // Stepper buttons and validated numeric input (1-1440 minutes).
    Row { width: parent.width; spacing: 8
      IslandButton { hub: view.hub; width: 40; height: 40; text: "−"; accessibleName: view.hub.tr("timerLess"); enabled: view.timer.ready && view.timer.minutes > 1; onClicked: view.timer.setMinutes(view.timer.minutes - 1) }
      Rectangle {
        width: parent.width - 96; height: 40; radius: 10; color: "#1c1c1c"
        border.width: minuteInput.activeFocus ? 1 : 0; border.color: view.accent
        TextInput {
          id: minuteInput
          anchors.fill: parent; anchors.margins: 8
          text: String(view.timer.minutes); color: view.hub.ink
          font.family: Style.font.family; font.pixelSize: 16; font.features: {"tnum": 1}
          horizontalAlignment: TextInput.AlignHCenter; verticalAlignment: TextInput.AlignVCenter
          selectionColor: view.accent; selectedTextColor: "#090909"
          validator: IntValidator { bottom: 1; top: 1440 }
          activeFocusOnTab: true; selectByMouse: true; enabled: view.timer.ready
          Accessible.name: view.hub.tr("timerCustomMinutes")
          onActiveFocusChanged: if (activeFocus) view.hub.revealFocus(this)
          onEditingFinished: { if (acceptableInput) view.timer.setMinutes(Number(text)); text = Qt.binding(function() { return String(view.timer.minutes) }) }
          Keys.onReturnPressed: { if (acceptableInput) view.timer.setMinutes(Number(text)); focus = false }
        }
      }
      IslandButton { hub: view.hub; width: 40; height: 40; text: "+"; accessibleName: view.hub.tr("timerMore"); enabled: view.timer.ready && view.timer.minutes < 1440; onClicked: view.timer.setMinutes(view.timer.minutes + 1) }
    }
    // Optional timer label input (max 60 characters) with placeholder.
    Caption { text: view.hub.tr("timerLabel"); color: view.hub.mutedInk }
    Rectangle {
      width: parent.width; height: 40; radius: 10; color: "#1c1c1c"
      border.width: labelInput.activeFocus ? 1 : 0; border.color: view.accent
      Caption { x: 12; anchors.verticalCenter: parent.verticalCenter; visible: !labelInput.text && !labelInput.activeFocus; text: view.hub.tr("timerLabelPlaceholder"); color: view.hub.mutedInk }
      TextInput {
        id: labelInput
        anchors.fill: parent; anchors.margins: 12; text: view.timer.label
        color: view.hub.ink; font.family: Style.font.family; font.pixelSize: 12
        selectionColor: view.accent; selectedTextColor: "#090909"
        maximumLength: 60; clip: true; activeFocusOnTab: true; selectByMouse: true; enabled: view.timer.ready
        Accessible.name: view.hub.tr("timerLabel")
        onActiveFocusChanged: if (activeFocus) view.hub.revealFocus(this)
        onEditingFinished: { view.timer.setLabel(text); text = Qt.binding(function() { return view.timer.label }) }
      }
    }
    // Start button committing any pending edits before launching the countdown.
    IslandButton {
      hub: view.hub; width: parent.width; height: 42; primary: true; accent: view.accent; enabled: view.timer.ready
      text: view.hub.tr("timerStart").arg(view.timer.minutes)
      onClicked: {
        if (minuteInput.acceptableInput) view.timer.setMinutes(Number(minuteInput.text))
        view.timer.setLabel(labelInput.text)
        // Starting a timer keeps the current hub's dismissal behavior.
        if (view.timer.start()) view.hub.openCategory("timer", view.hub.hoverPreview)
      }
    }
  }
  // Footer note indicating disk persistence or surfacing a state-save failure.
  Caption { width: parent.width; text: view.hub.tr(view.timer.storageFailed ? "timerStorageFailed" : "timerPersistence"); color: view.timer.storageFailed ? view.accent : view.hub.mutedInk; wrapMode: Text.Wrap; font.pixelSize: 11 }
}
