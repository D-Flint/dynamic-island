import QtQuick
import qs.Commons

Item {
  id: icon
  property string phase: "offline"
  property string activity: ""
  property bool motion: true
  readonly property color tint: phase === "waiting" ? "#c1c1c1" : phase === "error" || phase === "interrupted" ? "#969696" : phase === "working" || phase === "ready" ? "#cacaca" : "#a2a2a2"
  readonly property bool rotating: visible && motion && phase === "working" && activity === "executing"
  readonly property bool breathing: visible && motion && (phase === "working" && activity !== "executing")
  implicitWidth: 28; implicitHeight: 28
  property string previousPhase: "offline"
  onPhaseChanged: {
    if (visible && motion && ((previousPhase === "working" && phase === "ready") || phase === "waiting" || phase === "error")) {
      glyph.opacity = 0.65; stateReveal.restart()
    }
    previousPhase = phase
  }
  Text {
    id: glyph
    anchors.centerIn: parent
    font.family: Style.font.family; font.pixelSize: Math.min(icon.width, icon.height) * 0.8
    textFormat: Text.PlainText; color: icon.tint
    text: icon.phase === "waiting" ? "󰀦" : icon.phase === "ready" ? "󰄬" : icon.phase === "error" ? "󰅚" : icon.phase === "interrupted" ? "󰏤" : icon.phase === "inactive" || icon.phase === "offline" ? "󰒲" : icon.rotating || icon.activity === "executing" ? "󰔟" : "󰚩"
    opacity: 1
    RotationAnimation on rotation { running: icon.rotating; from: 0; to: 360; duration: Style.duration(1600); loops: Animation.Infinite }
    SequentialAnimation on opacity {
      running: icon.breathing; loops: Animation.Infinite
      NumberAnimation { to: 0.55; duration: Style.duration(1000); easing.type: Easing.InOutSine }
      NumberAnimation { to: 1; duration: Style.duration(1000); easing.type: Easing.InOutSine }
    }
    NumberAnimation { id: stateReveal; target: glyph; property: "opacity"; to: 1; duration: Style.duration(160); easing.type: Easing.OutCubic }
  }
  onRotatingChanged: if (!rotating) glyph.rotation = 0
  onBreathingChanged: if (!breathing) glyph.opacity = 1
  onMotionChanged: if (!motion) { stateReveal.stop(); glyph.opacity = 1 }
  onVisibleChanged: if (!visible) { stateReveal.stop(); glyph.opacity = 1 }
}
