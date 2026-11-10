import QtQuick
import QtTest
import "../.." as Island

TestCase {
  name: "AgentProviderMotion"
  when: windowShown
  visible: true
  width: 80; height: 80
  Island.AgentProviderIcon { id: icon; provider: "codex"; motion: true }

  function test_working_provider_animates_and_resets() {
    icon.agents = [{provider: "codex", phase: "ready"}, {provider: "other", phase: "working"}]
    compare(icon.animating, false)
    icon.agents = [{provider: "codex", phase: "ready"}, {provider: "codex", phase: "working"}]
    compare(icon.animating, true)
    const ring = findChild(icon, "activityRing")
    verify(ring.visible)
    tryVerify(() => ring.rotation > 15, 1000)
    icon.motion = false
    compare(icon.animating, false); compare(ring.rotation, 0); verify(ring.visible)
    icon.motion = true
    icon.agents = [{provider: "codex", phase: "waiting"}]
    compare(icon.animating, false); compare(ring.visible, false)
    icon.agents = [{provider: "codex", phase: "working"}]
    icon.visible = false
    compare(icon.animating, false); compare(ring.rotation, 0)
  }
}
