import QtQuick
import QtQuick.Controls as Controls
import qs.Commons

Column {
  id: picker
  required property var hub
  required property color selectedColor
  property real hue: 0
  property real saturation: 0
  property real level: 0
  signal colorEdited(color choice)
  signal dismissed()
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
  Keys.onEscapePressed: dismissed()

  Item {
    width: parent.width; height: 120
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

  Controls.Slider {
    id: hueSlider
    objectName: picker.objectName + ".hue"
    width: parent.width; height: 26; padding: 0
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
}
