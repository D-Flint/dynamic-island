// Qt Quick test suite for IslandPreferences JSON validation, layout clamping, display fallback, and shortcut updates.
import QtQuick
import QtTest
import "../.." as Island

TestCase {
  id: test
  name: "IslandPreferences"
  width: 240
  height: 200
  visible: true
  when: windowShown

  property var prefs: null
  property var file: null
  property var process: null
  property int agentMonitorSawEnabled: 0

  // Factory creating IslandPreferences with deterministic multi-screen fixtures and translations.
  Component {
    id: prefsComponent
    Island.IslandPreferences {
      connectedScreens: [
        {name: "eDP-2"},
        {name: "DP-3"}
      ]
      focusedMonitorName: "DP-3"
      tr: function(key) {
        const table = {
          followDisplay: "Follow focused display",
          displayDisconnected: "%1 disconnected · following focus",
          shortcutFailed: "Could not update the shortcut."
        }
        return table[key] || key
      }
    }
  }

  // Mirror Osd.qml's ready-gated AgentStatus.py startup condition.
  readonly property bool agentMonitorGate: !!prefs && prefs.ready && prefs.islandEnabled
  onAgentMonitorGateChanged: if (agentMonitorGate) agentMonitorSawEnabled++

  // Helpers for injecting mock config FileView payloads and ConfigureShortcut.py process replies.
  function loadJson(obj) {
    file.content = typeof obj === "string" ? obj : JSON.stringify(obj)
    file.loaded()
  }

  function finishShortcut(payload, code = 0) {
    process.stdout.text = typeof payload === "string" ? payload : JSON.stringify(payload)
    process.running = false
    process.exited(code, 0)
  }

  // Create a fresh IslandPreferences instance and wait for initial ready state before each test.
  function init() {
    agentMonitorSawEnabled = 0
    prefs = prefsComponent.createObject(test)
    verify(prefs !== null)
    file = findChild(prefs, "preferences.file")
    process = findChild(prefs, "preferences.shortcutProcess")
    verify(file !== null && process !== null)
    tryCompare(prefs, "ready", true)
  }

  // Destroy the preferences instance between tests.
  function cleanup() {
    if (prefs) {
      prefs.destroy()
      prefs = null
      wait(0)
    }
  }

  // Verify malformed JSON, invalid display strings, and invalid layout/shortcut values fall back safely.
  function test_malformed_json_and_field_validation() {
    const malformed = ["", "{", "null", "[]", "4", '"DP-3"', '{"style":false,"display":{}}']
    for (let i = 0; i < malformed.length; i++) {
      loadJson(malformed[i])
      compare(prefs.style, "island")
      compare(prefs.notch, false)
      compare(prefs.display, "follow")
      compare(prefs.islandEnabled, true)
      compare(prefs.lyricsVisible, true)
      compare(prefs.placement, "center")
      compare(prefs.preferredCategory, "auto")
      compare(prefs.categoryOrder, ["music", "agents", "timer"])
      compare(prefs.userOrdered, false)
      compare(prefs.reduceMotion, false)
      compare(prefs.compactWidthLimit, 700)
      compare(prefs.shortcut, "SUPER + ALT + I")
      compare(prefs.pinnedPanels, ({}))
    }

    // Display name sanitization rejects control chars, empty, and >128 chars, while keeping plain text.
    const invalidDisplays = ["", "a\n", "\x00", "x".repeat(129), [], null]
    for (let i = 0; i < invalidDisplays.length; i++) {
      loadJson({display: invalidDisplays[i]})
      compare(prefs.display, "follow")
    }
    loadJson({display: '<img src="https://example.invalid">'})
    compare(prefs.display, '<img src="https://example.invalid">')
    loadJson({display: "disconnected"})
    compare(prefs.display, "disconnected")

    // Invalid categoryOrder, placement, preferredCategory, and shortcut fall back cleanly.
    loadJson({
      style: "notch",
      categoryOrder: ["<img>", "music", "music", "agents"],
      placement: "bad",
      preferredCategory: "weather",
      shortcut: "SUPER + X"
    })
    compare(prefs.style, "notch")
    compare(prefs.notch, true)
    compare(prefs.categoryOrder, ["music", "agents", "timer"])
    compare(prefs.placement, "center")
    compare(prefs.preferredCategory, "auto")
    compare(prefs.shortcut, "SUPER + ALT + I")
  }

  // Verify unrecognized JSON keys survive saves and external fileChanged reloads update validated fields.
  function test_unknown_key_preservation_and_reload() {
    loadJson({
      style: "notch",
      futureSetting: true,
      nestedUnknown: {a: 1, b: ["x"]}
    })
    verify(prefs.setStyle("island"))
    verify(prefs.setLyricsVisible(false))
    const saved = JSON.parse(file.content)
    compare(saved.futureSetting, true)
    compare(saved.nestedUnknown, {a: 1, b: ["x"]})
    compare(saved.style, "island")
    compare(saved.lyricsVisible, false)

    // External file changes reload and update validated properties.
    file.content = JSON.stringify({style: "notch", placement: "right", futureSetting: "updated"})
    file.fileChanged()
    compare(prefs.style, "notch")
    compare(prefs.placement, "right")
    verify(prefs.setStyle("island"))
    compare(JSON.parse(file.content).futureSetting, "updated")
  }

  // Verify compactWidth clamps to [320, 700] and updateLayout handles strings, objects, and invalid payloads.
  function test_compact_width_clamping_and_layout_updates() {
    loadJson({compactWidth: 120})
    compare(prefs.compactWidthLimit, 320)
    loadJson({compactWidth: 950.4})
    compare(prefs.compactWidthLimit, 700)
    loadJson({compactWidth: 444.6})
    compare(prefs.compactWidthLimit, 445)
    loadJson({compactWidth: "500"})
    compare(prefs.compactWidthLimit, 700)

    verify(prefs.updateLayout({compactWidth: 100}))
    compare(prefs.compactWidthLimit, 320)
    verify(prefs.updateLayout({compactWidth: 999}))
    compare(prefs.compactWidthLimit, 700)
    verify(prefs.updateLayout('{"placement":"left","compactWidth":499.6,"reduceMotion":true}'))
    compare(prefs.placement, "left")
    compare(prefs.compactWidthLimit, 500)
    compare(prefs.reduceMotion, true)

    // Non-numeric compactWidth preserves existing limit; invalid JSON/non-object fails cleanly.
    verify(prefs.updateLayout({compactWidth: NaN}))
    compare(prefs.compactWidthLimit, 500)
    verify(!prefs.updateLayout("{bad"))
    verify(!prefs.updateLayout([1, 2]))
  }

  // Verify mutators refuse writes before ready=true and disabled startup never trips ready-gated monitors.
  function test_ready_gating_and_disabled_startup() {
    // Before ready becomes true, mutators refuse to mutate state or overwrite disk.
    prefs.ready = false
    file.content = ""
    verify(!prefs.setStyle("notch"))
    verify(!prefs.setDisplay("follow"))
    verify(!prefs.setLyricsVisible(false))
    verify(!prefs.setIslandEnabled(false))
    verify(!prefs.updateLayout({placement: "left"}))
    verify(!prefs.reorderCategory("music", 1))
    verify(!prefs.updatePinnedPanel("agents", {enabled: true}))
    verify(!prefs.setShortcut("SUPER + CTRL + I"))
    compare(file.content, "")
    compare(prefs.style, "island")
    verify(!process.running)

    // Loading islandEnabled=false flips ready=true only after islandEnabled is false,
    // so ready-gated monitors never transiently observe ready && islandEnabled.
    agentMonitorSawEnabled = 0
    loadJson({islandEnabled: false})
    compare(prefs.ready, true)
    compare(prefs.islandEnabled, false)
    compare(agentMonitorSawEnabled, 0)
  }

  // Verify monitor selection falls back to focused/first screen on disconnect and restores on reconnect.
  function test_display_fallback_and_reconnect() {
    const laptop = {name: "eDP-2"}
    const external = {name: "DP-3"}

    prefs.connectedScreens = [laptop, external]
    prefs.focusedMonitorName = "DP-3"
    compare(prefs.selectedScreen, external)
    compare(prefs.displayMissing, false)
    compare(prefs.displayLabel, "Follow focused display")
    compare(prefs.displayOptions, [
      {name: "follow", label: "Follow focused display"},
      {name: "eDP-2", label: "eDP-2"},
      {name: "DP-3", label: "DP-3"}
    ])

    prefs.focusedMonitorName = "eDP-2"
    compare(prefs.selectedScreen, laptop)

    // Selecting a connected monitor saves it; rejecting an unknown monitor preserves state.
    verify(!prefs.setDisplay("HDMI-1"))
    compare(prefs.display, "follow")
    verify(prefs.setDisplay("DP-3"))
    compare(prefs.display, "DP-3")
    compare(prefs.selectedScreen, external)
    compare(prefs.displayMissing, false)

    // Disconnecting DP-3 falls back to focused laptop while preserving saved display="DP-3".
    prefs.connectedScreens = [laptop]
    compare(prefs.display, "DP-3")
    compare(prefs.displayMissing, true)
    compare(prefs.displayLabel, "DP-3 disconnected · following focus")
    compare(prefs.selectedScreen, laptop)
    compare(JSON.parse(file.content).display, "DP-3")

    // Reconnecting DP-3 restores it automatically even while focus stays on laptop.
    prefs.connectedScreens = [laptop, external]
    compare(prefs.displayMissing, false)
    compare(prefs.selectedScreen, external)

    // Missing focused monitor falls back to first screen; empty screens yields null.
    verify(prefs.setDisplay("follow"))
    prefs.focusedMonitorName = "missing"
    compare(prefs.selectedScreen, laptop)
    prefs.connectedScreens = []
    compare(prefs.selectedScreen, null)
  }

  // Verify category reordering clamps bounds cleanly and pinned panel updates merge per category.
  function test_category_reordering_and_pinned_panels() {
    verify(!prefs.reorderCategory("unknown", 1))
    verify(!prefs.reorderCategory("music", 2))
    verify(!prefs.reorderCategory("music", 0))
    compare(prefs.userOrdered, false)

    // Clamping at start keeps order valid while still committing userOrdered.
    verify(prefs.reorderCategory("music", -1))
    compare(prefs.categoryOrder, ["music", "agents", "timer"])
    compare(prefs.userOrdered, true)

    verify(prefs.reorderCategory("agents", -1))
    compare(prefs.categoryOrder, ["agents", "music", "timer"])
    verify(prefs.reorderCategory("agents", 1))
    compare(prefs.categoryOrder, ["music", "agents", "timer"])
    compare(JSON.parse(file.content).categoryOrder, ["music", "agents", "timer"])

    // Pinned panel updates merge per-category fields and reject unknown categories.
    verify(!prefs.updatePinnedPanel("timer", {enabled: true}))
    verify(!prefs.updatePinnedPanel("agents", null))
    verify(prefs.updatePinnedPanel("agents", {enabled: true, display: "DP-3"}))
    verify(prefs.updatePinnedPanel("agents", {dock: "right", width: 520}))
    compare(prefs.panelSettings("agents"), {enabled: true, display: "DP-3", dock: "right", width: 520})
    compare(prefs.panelSettings("music"), ({}))
    compare(JSON.parse(file.content).pinnedPanels.agents.dock, "right")
  }

  // Verify shortcut subprocess queueing, error fallback, and disabled-island off-guard behavior.
  function test_shortcut_updates_and_disabled_island_guard() {
    verify(prefs.setShortcut("SUPER + CTRL + I"))
    verify(prefs.shortcutUpdating)
    verify(process.running)
    compare(process.command[2], "SUPER + CTRL + I")

    // Concurrent requests are ignored while busy.
    verify(!prefs.setShortcut("off"))

    finishShortcut({ok: true, shortcut: "SUPER + CTRL + I", message: "Shortcut saved."})
    verify(!prefs.shortcutUpdating)
    compare(prefs.shortcut, "SUPER + CTRL + I")
    compare(prefs.shortcutResult, "Shortcut saved.")
    compare(JSON.parse(file.content).shortcut, "SUPER + CTRL + I")

    // Failed ConfigureShortcut.py reply preserves the existing shortcut.
    verify(prefs.setShortcut("off"))
    finishShortcut({ok: false, message: "Shortcut is already in use."}, 1)
    verify(!prefs.shortcutUpdating)
    compare(prefs.shortcut, "SUPER + CTRL + I")
    compare(prefs.shortcutResult, "Shortcut is already in use.")

    // Malformed stdout falls back to translated shortcutFailed message.
    verify(prefs.setShortcut("SUPER + ALT + I"))
    finishShortcut("not-json", 1)
    verify(!prefs.shortcutUpdating)
    compare(prefs.shortcutResult, "Could not update the shortcut.")

    // Disabled island blocks turning off the shortcut, while still allowing enabling one.
    verify(prefs.setIslandEnabled(false))
    verify(!prefs.setShortcut("off"))
    verify(!process.running)
    verify(prefs.setShortcut("SUPER + ALT + I"))
    verify(process.running)
    finishShortcut({ok: true, shortcut: "SUPER + ALT + I", message: "Shortcut saved."})
    compare(prefs.shortcut, "SUPER + ALT + I")
  }
}
