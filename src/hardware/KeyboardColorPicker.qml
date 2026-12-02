import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.Commons

// Compact keyboard RGB color picker combining quick-select preset swatches
// with an expandable saturation/value plane, hue slider, and hex input.
Column {
  id: picker
  // ---- Color state & HSV synchronization ----
  required property var hub
  required property color selectedColor
  readonly property string hexCode: selectedColor.toString().toUpperCase()
  property bool expanded: false
  property real hue: 0
  property real saturation: 0
  property real level: 0
  signal colorEdited(color choice)
  spacing: 6

  function colorAtCursor() { return Qt.hsva((hue % 360) / 360, saturation, level, 1) }
  function syncColor() {
    // Keep the cursor's hue on gray and retain its precision across RGB readback.
    if (selectedColor.toString() === colorAtCursor().toString()) return
    if (selectedColor.hsvHue >= 0) hue = selectedColor.hsvHue * 360
    saturation = selectedColor.hsvSaturation
    level = selectedColor.hsvValue
  }
  function moveCursor(nextSaturation, nextLevel) {
    saturation = Math.max(0, Math.min(1, nextSaturation))
    level = Math.max(0, Math.min(1, nextLevel))
    colorEdited(colorAtCursor())
  }
  onSelectedColorChanged: syncColor()
  Component.onCompleted: syncColor()
  // ---- Quick-select preset color swatches ----
  Flow {
    id: presets
    width: parent.width; spacing: 6
    Accessible.role: Accessible.Grouping
    Accessible.name: picker.hub.tr("hardwareColorPresets")
    Repeater {
      id: palette
      // Keep common colors one click away even when the custom picker is closed.
      model: [
        {name: "red", rgb: "#ff0000"},
        {name: "orange", rgb: "#ff8000"},
        {name: "yellow", rgb: "#ffff00"},
        {name: "green", rgb: "#00ff00"},
        {name: "cyan", rgb: "#00ffff"},
        {name: "blue", rgb: "#0000ff"},
        {name: "purple", rgb: "#8000ff"},
        {name: "magenta", rgb: "#ff00ff"},
        {name: "white", rgb: "#ffffff"},
        {name: "black", rgb: "#000000"},
      ]
      delegate: IslandButton {
        id: swatch
        required property var modelData
        objectName: picker.objectName + ".preset." + modelData.name
        hub: picker.hub
        width: Math.max(34, Math.floor((presets.width + presets.spacing) / palette.count - presets.spacing))
        accessibleName: picker.hub.tr("hardwarePreset." + modelData.name)
        checkable: true; selected: picker.selectedColor.toString() === modelData.rgb
        onClicked: picker.colorEdited(modelData.rgb)
        HoverHandler { id: hover }
        Controls.ToolTip.visible: hover.hovered
        Controls.ToolTip.delay: 450
        Controls.ToolTip.text: accessibleName
        Rectangle {
          anchors.centerIn: parent
          width: 23; height: 20; radius: 5
          color: swatch.modelData.rgb
          border.width: 1; border.color: "#808080"
        }
      }
    }
  }

  // ---- Expandable 2D saturation/value plane (mouse drag and arrow keys) ----
  Item {
    width: parent.width; height: 120; visible: picker.expanded
    Rectangle {
      id: plane
      objectName: picker.objectName + ".plane"
      anchors.fill: parent; anchors.margins: 7
      color: Qt.hsva((picker.hue % 360) / 360, 1, 1, 1)
      activeFocusOnTab: true
      Accessible.role: Accessible.Pane
      Accessible.name: picker.hub.tr("hardwareColorPlane")
      Accessible.description: picker.hub.tr("hardwareColorPlaneKeys")
      onActiveFocusChanged: if (activeFocus) picker.hub.revealFocus(this)
      Keys.onLeftPressed: picker.moveCursor(picker.saturation - 0.01, picker.level)
      Keys.onRightPressed: picker.moveCursor(picker.saturation + 0.01, picker.level)
      Keys.onUpPressed: picker.moveCursor(picker.saturation, picker.level + 0.01)
      Keys.onDownPressed: picker.moveCursor(picker.saturation, picker.level - 0.01)

      Rectangle {
        anchors.fill: parent
        gradient: Gradient {
          orientation: Gradient.Horizontal
          GradientStop { position: 0; color: "#ffffff" }
          GradientStop { position: 1; color: "#00ffffff" }
        }
      }
      Rectangle {
        anchors.fill: parent
        gradient: Gradient {
          GradientStop { position: 0; color: "#00000000" }
          GradientStop { position: 1; color: "#000000" }
        }
      }
      Rectangle {
        anchors.fill: parent; anchors.margins: -2
        visible: plane.activeFocus; color: "transparent"
        border.width: 1; border.color: picker.hub.ink
      }
      Rectangle {
        x: picker.saturation * plane.width - width / 2
        y: (1 - picker.level) * plane.height - height / 2
        width: 14; height: 14; radius: 7
        color: "transparent"; border.width: 1; border.color: "#090909"
        Rectangle {
          anchors.fill: parent; anchors.margins: 1; radius: 6
          color: "transparent"; border.width: 2; border.color: "#f6f6f6"
        }
      }
      MouseArea {
        anchors.fill: parent; cursorShape: Qt.CrossCursor; preventStealing: true
        function choose(mouse) { picker.moveCursor(mouse.x / width, 1 - mouse.y / height) }
        onPressed: function(mouse) { choose(mouse) }
        onPositionChanged: function(mouse) { if (pressed) choose(mouse) }
      }
    }
  }

  // ---- Hue spectrum slider (0-360 degrees, fixed LTR coordinates) ----
  Controls.Slider {
    id: hueSlider
    objectName: picker.objectName + ".hue"
    width: parent.width; height: 26; padding: 0
    visible: picker.expanded
    from: 0; to: 360; stepSize: 1; value: picker.hue
    // The left-to-right spectrum and its cursor use the same hue coordinates.
    LayoutMirroring.enabled: false
    Accessible.name: picker.hub.tr("hardwareHue")
    onActiveFocusChanged: if (activeFocus) picker.hub.revealFocus(this)
    onMoved: {
      picker.hue = value
      picker.colorEdited(picker.colorAtCursor())
    }
    background: Rectangle {
      x: 7; y: (hueSlider.height - height) / 2
      width: hueSlider.width - 14; height: 8; radius: 4
      gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0; color: "#ff0000" }
        GradientStop { position: 1 / 6; color: "#ffff00" }
        GradientStop { position: 2 / 6; color: "#00ff00" }
        GradientStop { position: 3 / 6; color: "#00ffff" }
        GradientStop { position: 4 / 6; color: "#0000ff" }
        GradientStop { position: 5 / 6; color: "#ff00ff" }
        GradientStop { position: 1; color: "#ff0000" }
      }
    }
    handle: Rectangle {
      x: hueSlider.visualPosition * (hueSlider.width - width)
      y: (hueSlider.height - height) / 2
      width: 14; height: 16; radius: 5
      color: "#f6f6f6"; border.color: "#090909"; border.width: 1
      Rectangle {
        anchors.fill: parent; anchors.margins: -2; radius: 7
        visible: hueSlider.activeFocus; color: "transparent"
        border.width: 1; border.color: picker.hub.ink
      }
    }
  }

  // ---- Direct #RRGGBB hex input with commit-on-finish and Escape revert ----
  RowLayout {
    width: parent.width; spacing: 8; visible: picker.expanded
    Text {
      Layout.fillWidth: true
      text: picker.hub.tr("hardwareHex")
      textFormat: Text.PlainText
      color: picker.hub.mutedInk; font.family: Style.font.family; font.pixelSize: 12
    }
    Rectangle {
      implicitWidth: 84; implicitHeight: 32; radius: 8; color: "#1c1c1c"
      border.width: hexInput.activeFocus ? 1 : 0; border.color: picker.hub.ink
      TextInput {
        id: hexInput
        objectName: picker.objectName + ".hex.input"
        anchors.fill: parent; anchors.margins: 5
        text: picker.hexCode; color: picker.hub.ink
        font.family: Style.font.family; font.pixelSize: 12; font.features: {"tnum": 1}
        horizontalAlignment: TextInput.AlignHCenter; verticalAlignment: TextInput.AlignVCenter
        selectionColor: "#cacaca"; selectedTextColor: "#090909"
        activeFocusOnTab: true; selectByMouse: true
        Accessible.name: picker.hub.tr("hardwareHex")
        Accessible.description: picker.hub.tr("hardwareHexFormat")
        onActiveFocusChanged: if (activeFocus) picker.hub.revealFocus(this)

        function restoreColor() { text = Qt.binding(() => picker.hexCode) }
        onEditingFinished: {
          // Only commit a complete RGB value, then resume showing the current color.
          const code = text.trim()
          if (visible && /^#?[0-9a-f]{6}$/i.test(code)) picker.colorEdited("#" + code.slice(-6))
          restoreColor()
        }
        Keys.onPressed: function(event) {
          if (event.key === Qt.Key_Escape && text !== picker.hexCode) {
            restoreColor()
            event.accepted = true
          }
        }
      }
    }
  }
}
