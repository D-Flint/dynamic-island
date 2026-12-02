// Reusable accessible button for Dynamic Island panels with tactile press feedback and optional async submit states.
import QtQuick
import qs.Commons

Rectangle {
  id: button
  // Button configuration, visual variants, async submit state ("idle" | "loading" | "success"), and activation signal.
  required property var hub
  property string text: ""
  property string accessibleName: text
  property bool selected: false
  property bool checkable: false
  property bool primary: false
  property bool outlined: false
  property bool instantActivation: false
  // Optional async submit feedback ("idle" | "loading" | "success") for form actions.
  property string submitState: "idle"
  readonly property bool showingSubmitState: submitState === "loading" || submitState === "success"
  readonly property bool motionActive: hub.motionEnabled
  // A clipped carousel button can stay in the tab order while its pointer area is offscreen.
  property alias pointerEnabled: pointer.enabled
  property int textSize: 12
  property color accent: hub.accent
  signal clicked()
  // Compute implicitWidth directly from caption.implicitWidth to avoid a binding loop with contentRow.
  implicitWidth: Math.max(34, caption.implicitWidth + (showingSubmitState ? 18 : 0) + 22)
  implicitHeight: 32
  radius: 10
  // Ordinary buttons stay flat at rest. Paired tabs can opt into a resting outline.
  color: "transparent"
  border.width: outlined || selected || primary || showingSubmitState || activeFocus || pointer.containsMouse ? 1 : 0
  border.color: activeFocus || submitState === "success" ? hub.ink : selected || primary || submitState === "loading" ? accent : pointer.containsMouse ? "#8a8a8a" : "#777777"
  // Keep opacity free of Behavior on root because CarouselButton drives opacity per-frame during drag.
  opacity: submitState === "success" ? 1 : submitState === "loading" ? 0.78 : enabled ? 1 : 0.35
  // Compress the whole button surface on pointer press so border, label, and icons move together; keyboard stays instant.
  scale: pointer.pressed && enabled && hub.motionEnabled ? 0.97 : 1
  Behavior on scale { enabled: button.hub.motionEnabled; NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
  Behavior on border.color { enabled: button.hub.motionEnabled; ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
  // Focus reveal integration and animation cleanup when motion disables, button hides, or submit state changes.
  activeFocusOnTab: true
  onActiveFocusChanged: if (activeFocus && typeof hub.revealFocus === "function") hub.revealFocus(this)
  onMotionActiveChanged: if (!motionActive) { captionReveal.stop(); caption.opacity = 1 }
  onVisibleChanged: if (!visible) { captionReveal.stop(); caption.opacity = 1 }
  onSubmitStateChanged: {
    if (visible && motionActive) captionReveal.restart()
    else { captionReveal.stop(); caption.opacity = 1 }
  }
  // Screen-reader metadata, Return/Space keyboard activation, and optional instant panel-motion bypass.
  Accessible.role: Accessible.Button
  Accessible.name: accessibleName
  Accessible.checkable: checkable
  Accessible.checked: checkable && selected
  function activate() {
    if (!enabled) return
    if (instantActivation) hub.withoutPanelMotion(() => clicked())
    else clicked()
  }
  Accessible.onPressAction: activate()
  Keys.onReturnPressed: activate()
  Keys.onSpacePressed: activate()
  // Subtle fade-in on submit state transitions and centered, right-elided button caption.
  NumberAnimation { id: captionReveal; target: caption; property: "opacity"; from: 0.6; to: 1; duration: Style.duration(160); easing.type: Easing.OutCubic }
  // Keep caption as the first visual child (children[0]) for callers/tests inspecting the label directly.
  Text {
    id: caption
    anchors.centerIn: parent
    anchors.horizontalCenterOffset: statusGlyph.visible ? 9 : 0
    // Fit the caption to its button so long preset names can elide at the viewport edge.
    width: Math.min(implicitWidth, Math.max(0, button.width - 12 - (statusGlyph.visible ? statusGlyph.width + 6 : 0)))
    text: button.text
    textFormat: Text.PlainText
    font.family: Style.font.family
    font.pixelSize: button.textSize
    font.bold: button.primary || button.selected || button.submitState === "success"
    color: button.hub.ink
    elide: Text.ElideRight
  }
  // Inline async status indicator: looping orbit spinner while loading and checkmark on success.
  Item {
    id: statusGlyph
    objectName: button.objectName ? button.objectName + ".statusGlyph" : ""
    visible: button.showingSubmitState
    width: visible ? 12 : 0
    height: 12
    anchors.right: caption.left
    anchors.rightMargin: 6
    anchors.verticalCenter: caption.verticalCenter
    // Grayscale progress indicator; under reduced motion it stays static rather than spinning.
    Item {
      id: spinner
      objectName: button.objectName ? button.objectName + ".spinner" : ""
      anchors.fill: parent
      opacity: button.submitState === "loading" ? 1 : 0
      scale: button.submitState === "loading" || !button.hub.motionEnabled ? 1 : 0.9
      Behavior on opacity { enabled: button.hub.motionEnabled; NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
      Behavior on scale { enabled: button.hub.motionEnabled; NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
      Rectangle {
        anchors.centerIn: parent
        width: 10
        height: 10
        radius: 5
        color: "transparent"
        border.width: 1.5
        border.color: button.hub.mutedInk
        opacity: 0.4
      }
      Item {
        id: spinnerOrbit
        objectName: button.objectName ? button.objectName + ".spinnerOrbit" : ""
        anchors.fill: parent
        Rectangle {
          width: 3
          height: 3
          radius: 1.5
          anchors.horizontalCenter: parent.horizontalCenter
          y: 0.5
          color: button.hub.ink
        }
        RotationAnimation on rotation {
          id: spinnerRotation
          from: 0
          to: 360
          duration: 900
          loops: Animation.Infinite
          easing.type: Easing.Linear
          running: button.submitState === "loading" && button.visible && button.hub.motionEnabled
        }
      }
    }
    Text {
      id: successMark
      objectName: button.objectName ? button.objectName + ".successMark" : ""
      anchors.centerIn: parent
      text: "✓"
      textFormat: Text.PlainText
      font.family: Style.font.family
      font.pixelSize: 11
      font.bold: true
      color: button.hub.ink
      opacity: button.submitState === "success" ? 1 : 0
      scale: button.submitState === "success" || !button.hub.motionEnabled ? 1 : 0.9
      Behavior on opacity { enabled: button.hub.motionEnabled; NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
      Behavior on scale { enabled: button.hub.motionEnabled; NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
    }
  }
  // Full-surface pointer hit target with hover tracking.
  MouseArea {
    id: pointer
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: button.clicked()
  }
}
