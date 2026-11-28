pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.Commons

Column {
  id: view
  required property var hub
  readonly property int labelWidth: 96
  readonly property var widths: [360, 500, 700]
  readonly property var shortcuts: ["SUPER + ALT + I", "SUPER + CTRL + I", "off"]
  spacing: 12

  function shortcutLabel(value) {
    return value === "off" ? hub.tr("off") : value.replace("SUPER", "Super")
      .replace("ALT", "Alt").replace("CTRL", "Ctrl").replace(/\s*\+\s*/g, "+")
  }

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
    implicitWidth: Math.max(32, metrics.advanceWidth + 16)
    implicitHeight: 30
    textSize: 11
    radius: 7
    instantActivation: true
    checkable: true
    enabled: view.hub.preferencesReady
    Accessible.role: checkable ? Accessible.RadioButton : Accessible.Button
    TextMetrics {
      id: metrics
      text: choice.text
      font.family: Style.font.family
      font.pixelSize: choice.textSize
      font.bold: true
    }
  }

  Heading { text: view.hub.tr("settingsTitle"); font.pixelSize: 17 }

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
          text: view.hub.tr(modelData)
          selected: view.hub.appearance === modelData
          onClicked: view.hub.setStyle(modelData)
        }
      }
    }
    Setting {
      title: view.hub.tr("settingsPosition")
      Repeater {
        model: ["left", "center", "right"]
        delegate: Choice {
          required property string modelData
          text: view.hub.tr(modelData)
          selected: view.hub.placement === modelData
          onClicked: view.hub.setLayout({placement: modelData})
        }
      }
    }
    Setting {
      title: view.widths.includes(view.hub.compactWidthLimit) ? view.hub.tr("compactWidth") :
        view.hub.tr("settingsCustomWidth").arg(view.hub.tr("settingsPixels").arg(I18n.formatNumber(view.hub.compactWidthLimit)))
      Repeater {
        model: view.widths
        delegate: Choice {
          required property int modelData
          text: view.hub.tr("settingsPixels").arg(I18n.formatNumber(modelData))
          selected: view.hub.compactWidthLimit === modelData
          onClicked: view.hub.setLayout({compactWidth: modelData})
        }
      }
    }
    Setting {
      title: view.hub.tr("display")
      Repeater {
        model: view.hub.displayOptions
        delegate: Choice {
          required property var modelData
          text: modelData.label
          selected: view.hub.displayChoice === modelData.name
          onClicked: view.hub.setDisplay(modelData.name)
        }
      }
    }
    Caption {
      width: parent.width
      visible: view.hub.displayMissing
      text: view.hub.displayLabel
      color: view.hub.mutedInk
      wrapMode: Text.WrapAnywhere
    }
  }

  Divider {}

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
          selected: view.hub.preferredCategory === modelData
          onClicked: view.hub.setLayout({preferredCategory: modelData})
        }
      }
    }
    Setting {
      title: view.hub.tr("settingsActivityOrder")
      Choice {
        objectName: "settings.order.recent"
        text: view.hub.tr("settingsRecent")
        accessibleName: view.hub.tr("automaticOrder")
        selected: !view.hub.userOrdered
        onClicked: view.hub.setLayout({userOrdered: false})
      }
      Choice {
        objectName: "settings.order.manual"
        text: view.hub.tr("settingsManual")
        accessibleName: view.hub.tr("settingsManualOrder")
        selected: view.hub.userOrdered
        onClicked: view.hub.setLayout({userOrdered: true})
      }
    }
    Column {
      width: parent.width
      spacing: 4
      visible: view.hub.userOrdered
      Repeater {
        id: orderRows
        model: view.hub.categoryOrder.length
        delegate: Setting {
          id: orderRow
          required property int index
          readonly property string category: view.hub.categoryOrder[index]
          property alias up: moveUp
          property alias down: moveDown
          title: view.hub.tr(category)

          function move(delta, keepFocus) {
            if (view.hub.instantPanelChange)
              view.hub.withoutCompactMotion(() => view.hub.moveCategory(category, delta))
            else view.hub.moveCategory(category, delta)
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
            enabled: view.hub.preferencesReady && orderRow.index > 0
            checkable: false
            onClicked: orderRow.move(-1, activeFocus)
          }
          Choice {
            id: moveDown
            objectName: "settings.order.down." + orderRow.category
            text: view.hub.tr("settingsDown")
            accessibleName: view.hub.tr("settingsMoveDown").arg(orderRow.title)
            enabled: view.hub.preferencesReady && orderRow.index < orderRows.count - 1
            checkable: false
            onClicked: orderRow.move(1, activeFocus)
          }
        }
      }
    }
  }

  Divider {}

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
          text: view.shortcutLabel(modelData)
          accessibleName: view.hub.tr("settingsShortcutChoice").arg(text)
          selected: view.hub.shortcut === modelData
          enabled: view.hub.preferencesReady && !view.hub.shortcutUpdating
          onClicked: view.hub.setShortcut(modelData)
        }
      }
    }
    Caption {
      width: parent.width
      visible: !!text
      text: view.hub.shortcutResult || (!view.shortcuts.includes(view.hub.shortcut) ? view.shortcutLabel(view.hub.shortcut) : "")
      color: view.hub.mutedInk
      wrapMode: Text.Wrap
    }
    Setting {
      title: view.hub.tr("reducedMotion")
      Controls.Switch {
        id: motionSwitch
        objectName: "settings.reduceMotion"
        padding: 0
        implicitWidth: 36
        implicitHeight: 30
        enabled: view.hub.preferencesReady
        opacity: enabled ? 1 : 0.35
        checked: view.hub.reduceMotion
        Accessible.name: view.hub.tr("reducedMotion")
        onActiveFocusChanged: if (activeFocus) view.hub.revealFocus(this)
        onToggled: view.hub.setLayout({reduceMotion: checked})
        indicator: Rectangle {
          width: 34
          height: 18
          y: (motionSwitch.height - height) / 2
          radius: height / 2
          // The thumb position and brighter outline indicate the checked state.
          color: "transparent"
          border.width: 1
          border.color: motionSwitch.activeFocus ? view.hub.ink : motionSwitch.checked ? view.hub.accent : motionSwitch.hovered ? "#8a8a8a" : "#777777"
          Rectangle {
            x: motionSwitch.visualPosition === 1 ? parent.width - width - 3 : 3
            anchors.verticalCenter: parent.verticalCenter
            width: 12
            height: 12
            radius: width / 2
            color: view.hub.ink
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
