// Qt Quick test suite for AgentProviderIcon asset loading and working-state ring animation.
import QtQuick
import QtTest
import "../.." as Island

TestCase {
  name: "AgentProviderMotion"
  when: windowShown
  visible: true
  width: 80; height: 80
  Island.AgentProviderIcon { id: icon; provider: "codex"; motion: true }

  // Factory for testing provider icon asset resolution without enabling ring motion.
  Component { id: providerFixture; Island.AgentProviderIcon { motion: false } }

  // Verify bundled provider logo assets (such as hermes.png) resolve and load cleanly.
  function test_hermes_logo_loads_from_installed_assets() {
    const provider = createTemporaryObject(providerFixture, this, {provider: "hermes"})
    verify(provider)
    const logo = findChild(provider, "providerLogo")
    verify(logo.source.toString().endsWith("agent-logos/hermes.png"), logo.source.toString())
    // Exercising Image.Ready also catches missing assets in the staged plugin.
    tryCompare(logo, "status", Image.Ready)
  }

  // Verify the provider activity ring animates only when a matching provider is working, visible, and motion is on.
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
