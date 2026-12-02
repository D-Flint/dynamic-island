// Compact status indicator showing either a phase glyph or the spinning activity ring for an agent.
import QtQuick
import qs.Commons

Item {
  id: icon
  // Input state, monochrome phase tinting, and reveal trigger for completion or attention transitions.
  property string phase: "offline"
  property string activity: ""
  property bool motion: true
  readonly property color tint: phase === "waiting" ? "#c1c1c1" : phase === "error" || phase === "interrupted" ? "#969696" : phase === "working" || phase === "ready" ? "#cacaca" : "#a2a2a2"
  readonly property bool rotating: activityRing.animating
  implicitWidth: 28; implicitHeight: 28
  property string previousPhase: "offline"
  onPhaseChanged: {
    if (visible && motion && ((previousPhase === "working" && phase === "ready") || phase === "waiting" || phase === "error")) {
      glyph.opacity = 0.65; stateReveal.restart()
    }
    previousPhase = phase
  }
  // Static Nerd Font phase glyph displayed whenever the agent is not actively working.
  Text {
    id: glyph
    visible: icon.phase !== "working"
    anchors.centerIn: parent
    font.family: Style.font.family; font.pixelSize: Math.min(icon.width, icon.height) * 0.8
    textFormat: Text.PlainText; color: icon.tint
    text: icon.phase === "waiting" ? "󰀦" : icon.phase === "ready" ? "󰄬" : icon.phase === "error" ? "󰅚" : icon.phase === "interrupted" ? "󰏤" : "󰒲"
    opacity: 1
    NumberAnimation { id: stateReveal; target: glyph; property: "opacity"; to: 1; duration: Style.duration(160); easing.type: Easing.OutCubic }
  }
  // Indeterminate spinning arc shown only during the "working" phase.
  AgentActivityRing {
    id: activityRing
    anchors.centerIn: parent
    visible: icon.phase === "working"
    motion: icon.motion
  }
  // Stop any in-flight reveal animation and restore full opacity when motion is disabled or hidden.
  onMotionChanged: if (!motion) { stateReveal.stop(); glyph.opacity = 1 }
  onVisibleChanged: if (!visible) { stateReveal.stop(); glyph.opacity = 1 }
}
