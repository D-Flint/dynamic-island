// Provider badge pairing a harness logo with an activity ring when any session for that provider is working.
import QtQuick
import qs.Commons

Item {
  id: icon
  // Provider identity, active-session lookup, fixed badge bounds, and accessibility metadata.
  required property string provider
  property var agents: []
  property bool motion: true
  readonly property bool working: agents.some(function(agent) {
    return agent.provider === icon.provider && agent.phase === "working"
  })
  readonly property bool animating: visible && motion && working
  width: 38; height: 18
  Accessible.role: Accessible.Graphic; Accessible.name: provider

  // Bundled provider mark resolved by provider slug.
  Image {
    objectName: "providerLogo"
    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
    width: 18; height: 18; fillMode: Image.PreserveAspectFit
    source: {
      // Use bundled marks so provider identity is available on every Island surface offline.
      switch (icon.provider) {
      case "codex": return "agent-logos/codex.svg"
      case "antigravity": return "agent-logos/agy.svg"
      case "opencode": return "agent-logos/opencode.svg"
      case "claude": return "agent-logos/claude.svg"
      case "hermes": return "agent-logos/hermes.png"
      default: return "agent-logos/agent.svg"
      }
    }
  }
  // Secondary spinner shown beside the logo while at least one provider session is working.
  AgentActivityRing {
    id: activityRing
    objectName: "activityRing"
    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
    width: 12; height: 12
    visible: icon.working
    motion: icon.motion
  }
}
