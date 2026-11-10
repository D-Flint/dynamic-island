import QtQuick
import qs.Commons

Item {
  id: icon
  required property string provider
  property var agents: []
  property bool motion: true
  readonly property bool working: agents.some(function(agent) {
    return agent.provider === icon.provider && agent.phase === "working"
  })
  readonly property bool animating: visible && motion && working
  width: 38; height: 18
  Accessible.role: Accessible.Graphic; Accessible.name: provider

  Image {
    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
    width: 18; height: 18; fillMode: Image.PreserveAspectFit
    source: icon.provider === "codex" ? "agent-logos/codex.svg" : icon.provider === "antigravity" ? "agent-logos/agy.svg" : icon.provider === "opencode" ? "agent-logos/opencode.svg" : icon.provider === "claude" ? "agent-logos/claude.svg" : "agent-logos/agent.svg"
  }
  Canvas {
    id: activityRing
    objectName: "activityRing"
    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
    width: 12; height: 12
    visible: icon.working
    onPaint: {
      var ctx = getContext("2d")
      ctx.clearRect(0, 0, width, height)
      ctx.strokeStyle = "#dedede"; ctx.lineWidth = 1.5; ctx.lineCap = "round"
      ctx.beginPath(); ctx.arc(width / 2, height / 2, 4.5, -Math.PI / 2, Math.PI * 0.9); ctx.stroke()
    }
    RotationAnimation on rotation {
      running: icon.animating; from: 0; to: 360; duration: Style.duration(1400); loops: Animation.Infinite
    }
  }
  onAnimatingChanged: if (!animating) activityRing.rotation = 0
}
