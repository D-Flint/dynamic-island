pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.Commons

// Settings view inside the Dynamic Island hub: manages appearance, target
// display, activity preference/order, global Hyprland shortcut, reduced
// motion, and quick access to timer setup.
Column {
  id: view
  // ---- Inputs, choice models, and transient feedback state ----
  required property var hub
  readonly property var prefs: hub.preferences
  readonly property int labelWidth: 96
  readonly property var widths: [360, 500, 700]
  readonly property var shortcuts: ["SUPER + ALT + I", "SUPER + CTRL + I", "off"]
  property string pendingShortcut: ""
  property string confirmedShortcut: ""
  property bool settingsSaved: false
  property bool instantSavedFeedback: false
  property bool pendingShortcutInstant: false
  readonly property bool shortcutBusy: view.prefs.shortcutUpdating
  readonly property bool motionActive: view.hub.motionEnabled
  readonly property bool savedBadgeMotion: view.visible && view.motionActive && !view.instantSavedFeedback
  spacing: 12

  // ---- Save confirmation timers, shortcut watcher, and visibility resets ----
  Timer { id: shortcutSuccessTimer; interval: 1600; onTriggered: view.confirmedShortcut = "" }
  // Clear transient Saved receipt without locking repeat settings changes.
  Timer { id: settingsSavedTimer; interval: 1400; onTriggered: { view.settingsSaved = false; view.instantSavedFeedback = false } }
  function confirmSaved(instant) {
    instantSavedFeedback = !!instant
    const alreadyVisible = settingsSaved
    settingsSaved = true
    settingsSavedTimer.restart()
    // Retarget a subtle pulse when repeat saves arrive while the badge is already shown.
    if (alreadyVisible && savedBadgeMotion && view.visible) {
      if (!savedAckReveal.running) savedBadgeRow.opacity = 0.72
      savedAckReveal.restart()
    } else {
      savedAckReveal.stop()
      savedBadgeRow.opacity = 1
    }
  }
  onShortcutBusyChanged: {
    if (!shortcutBusy && pendingShortcut) {
      if (view.prefs.shortcut === pendingShortcut) {
        confirmedShortcut = pendingShortcut
        shortcutSuccessTimer.restart()
        view.confirmSaved(view.pendingShortcutInstant)
      }
      pendingShortcut = ""
      pendingShortcutInstant = false
    }
  }
  onVisibleChanged: if (!visible) {
    shortcutSuccessTimer.stop()
    confirmedShortcut = ""
    shortcutResultReveal.stop()
    shortcutResultCaption.opacity = 1
    settingsSavedTimer.stop()
    // Disable savedBadgeMotion before clearing settingsSaved so hiding settles opacity immediately.
    instantSavedFeedback = true
    settingsSaved = false
    pendingShortcutInstant = false
    savedAckReveal.stop()
    savedBadgeRow.opacity = 1
  }
  onMotionActiveChanged: if (!motionActive) {
    shortcutResultReveal.stop()
    shortcutResultCaption.opacity = 1
    savedAckReveal.stop()
    savedBadgeRow.opacity = 1
  }

  // Formats Hyprland binding strings into readable UI labels.
  function shortcutLabel(value) {
    return value === "off" ? hub.tr("off") : value.replace("SUPER", "Super")
      .replace("ALT", "Alt").replace("CTRL", "Ctrl").replace(/\s*\+\s*/g, "+")
  }

  // ---- Reusable typography, layout, and radio-chip primitives ----
  component Caption: Text {
    textFormat: Text.PlainText
    font.family: Style.font.family
    font.pixelSize: 12
    color: view.hub.ink
  }

  component Heading: Caption {
    width: parent.width
    font.pixelSize: 13
    font.weight: Font.DemiBold
    wrapMode: Text.Wrap
    Accessible.role: Accessible.Heading
  }

  component Divider: Rectangle {
    width: parent.width
    height: 1
    color: view.hub.hairline
  }

  component Setting: GridLayout {
    id: setting
    default property alias options: choices.data
    required property string title
    width: parent.width
    columns: width >= 318 ? 2 : 1
    columnSpacing: 8
    rowSpacing: 4

    Caption {
      Layout.preferredWidth: setting.columns === 2 ? view.labelWidth : setting.width
      Layout.alignment: Qt.AlignVCenter
      text: setting.title
      color: view.hub.mutedInk
      wrapMode: Text.Wrap
    }
    Flow {
      id: choices
      Layout.fillWidth: true
      Layout.minimumWidth: 0
      spacing: 4
    }
  }

  component Choice: IslandButton {
    id: choice
    hub: view.hub
    width: Math.min(parent.width, implicitWidth)
    // Reserve room for inline loading/success glyphs without clipping shortcut labels.
    implicitWidth: Math.max(32, metrics.advanceWidth + 16 + (choice.showingSubmitState ? 18 : 0))
    implicitHeight: 30
    textSize: 11
    radius: 7
    instantActivation: true
    checkable: true
    enabled: view.prefs.ready
    Accessible.role: checkable ? Accessible.RadioButton : Accessible.Button
    TextMetrics {
      id: metrics
      text: choice.text
      font.family: Style.font.family
      font.pixelSize: choice.textSize
      font.bold: true
    }
  }

  // ---- Header with animated Saved confirmation badge ----
  RowLayout {
    width: parent.width
    spacing: 8
    Caption {
      Layout.fillWidth: true
      text: view.hub.tr("settingsTitle")
      font.pixelSize: 17
      font.weight: Font.DemiBold
      wrapMode: Text.Wrap
      Accessible.role: Accessible.Heading
    }
    // Fixed header slot keeps layout steady while confirming preference saves.
    Item {
      id: savedBadge
      objectName: "settings.savedBadge"
      Layout.alignment: Qt.AlignVCenter
      implicitWidth: savedBadgeRow.implicitWidth
      implicitHeight: savedBadgeRow.implicitHeight
      opacity: view.settingsSaved ? 1 : 0
      scale: view.settingsSaved || !view.savedBadgeMotion ? 1 : 0.95
      visible: opacity > 0
      Behavior on opacity { enabled: view.savedBadgeMotion; NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
      Behavior on scale { enabled: view.savedBadgeMotion; NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
      Accessible.role: Accessible.StaticText
      Accessible.name: view.settingsSaved ? view.hub.tr("settingsSaved") : ""
      Row {
        id: savedBadgeRow
        spacing: 4
        NumberAnimation { id: savedAckReveal; target: savedBadgeRow; property: "opacity"; to: 1; duration: Style.duration(120); easing.type: Easing.OutCubic }
        Caption { text: "✓"; font.pixelSize: 11; font.bold: true; color: view.hub.ink }
        Caption { objectName: "settings.savedBadge.label"; text: view.hub.tr("settingsSaved"); font.pixelSize: 11; color: view.hub.mutedInk }
      }
    }
  }

  // ---- Appearance section: shape, placement, compact width, and display ----
  Column {
    width: parent.width
    spacing: 5
    Heading { text: view.hub.tr("appearance") }
    Setting {
      title: view.hub.tr("settingsShape")
      Repeater {
        model: ["island", "notch"]
        delegate: Choice {
          required property string modelData
          objectName: "settings.shape." + modelData
          text: view.hub.tr(modelData)
          selected: view.prefs.style === modelData
          onClicked: if (view.prefs.style !== modelData && view.prefs.setStyle(modelData)) view.confirmSaved(!!view.hub.instantPanelChange)
        }
      }
    }
    Setting {
      title: view.hub.tr("settingsPosition")
      Repeater {
        model: ["left", "center", "right"]
        delegate: Choice {
          required property string modelData
          objectName: "settings.position." + modelData
          text: view.hub.tr(modelData)
          selected: view.prefs.placement === modelData
          onClicked: if (view.prefs.placement !== modelData && view.prefs.updateLayout({placement: modelData})) view.confirmSaved(!!view.hub.instantPanelChange)
        }
      }
    }
    Setting {
      title: view.widths.includes(view.prefs.compactWidthLimit) ? view.hub.tr("compactWidth") :
        view.hub.tr("settingsCustomWidth").arg(view.hub.tr("settingsPixels").arg(I18n.formatNumber(view.prefs.compactWidthLimit)))
      Repeater {
        model: view.widths
        delegate: Choice {
          required property int modelData
          text: view.hub.tr("settingsPixels").arg(I18n.formatNumber(modelData))
          selected: view.prefs.compactWidthLimit === modelData
          onClicked: if (view.prefs.compactWidthLimit !== modelData && view.prefs.updateLayout({compactWidth: modelData})) view.confirmSaved(!!view.hub.instantPanelChange)
        }
      }
    }
    Setting {
      title: view.hub.tr("display")
      Repeater {
        model: view.prefs.displayOptions
        delegate: Choice {
          required property var modelData
          text: modelData.label
          selected: view.prefs.display === modelData.name
          onClicked: if (view.prefs.setDisplay(modelData.name) && view.hub.close) view.hub.close()
        }
      }
    }
    Caption {
      width: parent.width
      visible: view.prefs.displayMissing
      text: view.prefs.displayLabel
      color: view.hub.mutedInk
      wrapMode: Text.WrapAnywhere
    }
  }

  Divider {}

  // ---- Activities section: preferred activity and auto/manual ordering ----
  Column {
    width: parent.width
    spacing: 5
    Heading { text: view.hub.tr("settingsActivities") }
    Setting {
      title: view.hub.tr("settingsPreferred")
      Repeater {
        model: ["auto", "music", "agents", "timer"]
        delegate: Choice {
          required property string modelData
          text: view.hub.tr(modelData === "auto" ? "settingsAuto" : modelData)
          accessibleName: view.hub.tr(modelData)
          selected: view.prefs.preferredCategory === modelData
          onClicked: if (view.prefs.preferredCategory !== modelData && view.prefs.updateLayout({preferredCategory: modelData})) view.confirmSaved(!!view.hub.instantPanelChange)
        }
      }
    }
    Setting {
      title: view.hub.tr("settingsActivityOrder")
      Choice {
        objectName: "settings.order.recent"
        text: view.hub.tr("settingsRecent")
        accessibleName: view.hub.tr("automaticOrder")
        selected: !view.prefs.userOrdered
        onClicked: if (view.prefs.userOrdered && view.prefs.updateLayout({userOrdered: false})) view.confirmSaved(!!view.hub.instantPanelChange)
      }
      Choice {
        objectName: "settings.order.manual"
        text: view.hub.tr("settingsManual")
        accessibleName: view.hub.tr("settingsManualOrder")
        selected: view.prefs.userOrdered
        onClicked: if (!view.prefs.userOrdered && view.prefs.updateLayout({userOrdered: true})) view.confirmSaved(!!view.hub.instantPanelChange)
      }
    }
    Column {
      width: parent.width
      spacing: 4
      visible: view.prefs.userOrdered
      Repeater {
        id: orderRows
        model: view.prefs.categoryOrder.length
        delegate: Setting {
          id: orderRow
          required property int index
          readonly property string category: view.prefs.categoryOrder[index]
          property alias up: moveUp
          property alias down: moveDown
          title: view.hub.tr(category)

          function move(delta, keepFocus) {
            var changed = false
            if (view.hub.instantPanelChange)
              view.hub.withoutCompactMotion(() => { changed = view.prefs.reorderCategory(category, delta) })
            else changed = view.prefs.reorderCategory(category, delta)
            if (!changed) return
            view.confirmSaved(keepFocus || !!view.hub.instantPanelChange)
            if (keepFocus) {
              const destination = orderRows.itemAt(index + delta)
              const sameDirection = delta < 0 ? destination.up : destination.down
              const reverseDirection = delta < 0 ? destination.down : destination.up
              if (sameDirection.enabled) sameDirection.forceActiveFocus()
              else reverseDirection.forceActiveFocus()
            }
          }

          Choice {
            id: moveUp
            objectName: "settings.order.up." + orderRow.category
            text: view.hub.tr("settingsUp")
            accessibleName: view.hub.tr("settingsMoveUp").arg(orderRow.title)
            enabled: view.prefs.ready && orderRow.index > 0
            checkable: false
            onClicked: orderRow.move(-1, activeFocus)
          }
          Choice {
            id: moveDown
            objectName: "settings.order.down." + orderRow.category
            text: view.hub.tr("settingsDown")
            accessibleName: view.hub.tr("settingsMoveDown").arg(orderRow.title)
            enabled: view.prefs.ready && orderRow.index < orderRows.count - 1
            checkable: false
            onClicked: orderRow.move(1, activeFocus)
          }
        }
      }
    }
  }

  Divider {}

  // ---- Controls section: global shortcut, reduced motion switch, and timer ----
  Column {
    width: parent.width
    spacing: 5
    Heading { text: view.hub.tr("settingsControls") }
    Setting {
      title: view.hub.tr("settingsShortcut")
      Repeater {
        model: view.shortcuts
        delegate: Choice {
          required property string modelData
          objectName: "settings.shortcut." + modelData
          text: view.shortcutLabel(modelData)
          accessibleName: view.hub.tr("settingsShortcutChoice").arg(text)
          selected: view.prefs.shortcut === modelData
          enabled: view.prefs.ready && !view.prefs.shortcutUpdating
          submitState: view.prefs.shortcutUpdating && view.pendingShortcut === modelData ? "loading"
            : view.confirmedShortcut === modelData ? "success" : "idle"
          onClicked: {
            shortcutSuccessTimer.stop()
            view.confirmedShortcut = ""
            view.pendingShortcutInstant = !!view.hub.instantPanelChange
            view.pendingShortcut = modelData
            if (!view.prefs.setShortcut(modelData) || !view.prefs.shortcutUpdating) {
              view.pendingShortcut = ""
              view.pendingShortcutInstant = false
            }
          }
        }
      }
    }
    Caption {
      id: shortcutResultCaption
      width: parent.width
      visible: !!text
      readonly property string resultText: view.prefs.shortcutResult
      text: view.prefs.shortcutResult || (!view.shortcuts.includes(view.prefs.shortcut) ? view.shortcutLabel(view.prefs.shortcut) : "")
      color: view.hub.mutedInk
      wrapMode: Text.Wrap
      NumberAnimation { id: shortcutResultReveal; target: shortcutResultCaption; property: "opacity"; from: 0.6; to: 1; duration: Style.duration(160); easing.type: Easing.OutCubic }
      onResultTextChanged: {
        if (resultText && view.visible && view.hub.motionEnabled) shortcutResultReveal.restart()
        else { shortcutResultReveal.stop(); opacity = 1 }
      }
    }
    // Custom switch control with instant keyboard settle and reduced-motion respect.
    Setting {
      title: view.hub.tr("reducedMotion")
      Controls.Switch {
        id: motionSwitch
        objectName: "settings.reduceMotion"
        property bool instantToggle: false
        padding: 0
        implicitWidth: 36
        implicitHeight: 30
        enabled: view.prefs.ready
        opacity: enabled ? 1 : 0.35
        checked: view.prefs.reduceMotion
        Accessible.name: view.hub.tr("reducedMotion")
        onActiveFocusChanged: if (activeFocus) view.hub.revealFocus(this)
        Keys.onPressed: function(event) {
          // Keyboard toggles settle immediately rather than sliding across the track.
          if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
            instantToggle = true
          event.accepted = false
        }
        onToggled: {
          const instant = motionSwitch.instantToggle
          if (view.prefs.updateLayout({reduceMotion: checked})) view.confirmSaved(instant)
          Qt.callLater(function() { instantToggle = false })
        }
        indicator: Rectangle {
          id: switchTrack
          width: 34
          height: 18
          y: (motionSwitch.height - height) / 2
          radius: height / 2
          // The thumb position and brighter outline indicate the checked state.
          color: "transparent"
          border.width: 1
          border.color: motionSwitch.activeFocus ? view.hub.ink : motionSwitch.checked ? view.hub.accent : motionSwitch.hovered ? "#8a8a8a" : "#777777"
          Behavior on border.color { enabled: view.hub.motionEnabled && !motionSwitch.instantToggle; ColorAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }
          Rectangle {
            id: switchThumb
            objectName: "settings.reduceMotion.thumb"
            x: 3
            anchors.verticalCenter: parent.verticalCenter
            width: 12
            height: 12
            radius: width / 2
            color: view.hub.ink
            // Compress slightly under pointer press while keeping drag 1:1 and keyboard instant.
            scale: motionSwitch.pressed && !motionSwitch.instantToggle && view.hub.motionEnabled ? 0.92 : 1
            Behavior on scale { enabled: view.hub.motionEnabled && !motionSwitch.instantToggle; NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic } }
            transform: Translate {
              id: thumbOffset
              x: motionSwitch.visualPosition * (switchTrack.width - switchThumb.width - 6)
              Behavior on x { enabled: view.hub.motionEnabled && !motionSwitch.instantToggle && !motionSwitch.pressed; NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }
            }
          }
        }
      }
    }
    Setting {
      title: view.hub.tr("timer")
      Choice {
        text: view.hub.tr(view.hub.timerState.active ? "timerOpenActive" : "timerSet")
        checkable: false
        // Keep timer setup in the same hover or focused session as Settings.
        onClicked: view.hub.openTimerSetup(view.hub.hoverPreview)
      }
    }
  }
}
