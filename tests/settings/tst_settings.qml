// Qt Quick test suite for SettingsView preference controls, category reordering, shortcut submit states, and Saved badge.
import QtQuick
import QtTest
import "../.." as Island

TestCase {
  id: test
  name: "IslandSettings"
  when: windowShown
  visible: true
  width: 360
  height: 760

  property var file: null
  property var process: null
  property int closeCalls: 0

  // Preferences instance and hub stub wired to SettingsView for isolated UI interaction tests.
  Island.IslandPreferences {
    id: prefs
    connectedScreens: [{name: "eDP-2"}, {name: "DP-3"}]
    focusedMonitorName: "eDP-2"
    tr: function(key) { return testHub.tr(key) }
  }

  QtObject {
    id: testHub
    readonly property var preferences: prefs
    readonly property color ink: "#f6f6f6"
    readonly property color mutedInk: "#a2a2a2"
    readonly property color hairline: "#22dfdfdf"
    readonly property color accent: "#cacaca"
    property bool motionEnabled: false
    readonly property var timerState: ({active: false})
    property bool instantPanelChange: false
    readonly property bool hoverPreview: false

    function tr(key) {
      const labels = {
        settingsPixels: "%1 px",
        settingsMoveDown: "Move %1 down",
        settingsMoveUp: "Move %1 up",
        settingsShortcutChoice: "Show / hide island: %1",
        followDisplay: "Follow focused display",
        displayDisconnected: "%1 disconnected · following focus",
        shortcutFailed: "Could not update the shortcut."
      }
      return labels[key] || key
    }
    function revealFocus(item) {}
    function withoutPanelMotion(change) {
      instantPanelChange = true
      try { change() }
      finally { instantPanelChange = false }
    }
    function withoutCompactMotion(change) { change() }
    function close() { test.closeCalls++ }
    function openTimerSetup(preview) {}
  }

  Island.SettingsView {
    id: settings
    width: parent.width - 24
    hub: testHub
  }

  // Locate the mock FileView and shortcut Process handles once preferences finish initializing.
  function initTestCase() {
    file = findChild(prefs, "preferences.file")
    process = findChild(prefs, "preferences.shortcutProcess")
    verify(file !== null && process !== null)
    tryCompare(prefs, "ready", true)
  }

  // Reset view visibility, motion state, shortcut status, and persisted config before each test.
  function init() {
    closeCalls = 0
    settings.visible = false
    settings.visible = true
    settings.pendingShortcut = ""
    testHub.motionEnabled = false
    testHub.instantPanelChange = false
    prefs.shortcutResult = ""
    prefs.shortcutUpdating = false
    file.content = JSON.stringify({compactWidth: 360})
    file.loaded()
    waitForRendering(settings)
  }

  // Verify manual category reordering reveals move controls, retains focus across moves, and persists order.
  function test_manualOrderKeepsFocusAndRemembersOrder() {
    const manual = findChild(settings, "settings.order.manual")
    const recent = findChild(settings, "settings.order.recent")
    const down = () => findChild(settings, "settings.order.down.music")
    const up = () => findChild(settings, "settings.order.up.music")
    verify(!down().visible)
    mouseClick(manual)
    tryVerify(() => down().visible && down().width > 0)
    verify(!up().enabled)
    down().forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(prefs.categoryOrder, ["agents", "music", "timer"])
    verify(down().activeFocus)
    keyClick(Qt.Key_Space)
    compare(prefs.categoryOrder, ["agents", "timer", "music"])
    verify(up().activeFocus)
    verify(!down().enabled)
    compare(JSON.parse(file.content).categoryOrder, ["agents", "timer", "music"])
    mouseClick(recent)
    verify(!down().visible)
    mouseClick(manual)
    tryVerify(() => up().visible)
    compare(prefs.categoryOrder, ["agents", "timer", "music"])
  }

  // Verify the reduceMotion switch toggles preference state, writes JSON, and updates on external reload.
  function test_motionSwitchTracksPreference() {
    const toggle = findChild(settings, "settings.reduceMotion")
    verify(!toggle.checked)
    mouseClick(toggle)
    verify(prefs.reduceMotion && toggle.checked)
    compare(JSON.parse(file.content).reduceMotion, true)
    toggle.forceActiveFocus()
    keyClick(Qt.Key_Space)
    verify(!prefs.reduceMotion && !toggle.checked)
    file.content = JSON.stringify({reduceMotion: true})
    file.loaded()
    verify(toggle.checked)
  }

  // Verify switch thumb motion behavior and shortcut choice submitState transitions.
  function test_switchThumbAndShortcutSubmitStates() {
    const toggle = findChild(settings, "settings.reduceMotion")
    const thumb = findChild(settings, "settings.reduceMotion.thumb")
    verify(thumb)
    // Reduced motion settles the thumb position immediately on both pointer and keyboard toggles.
    compare(thumb.mapToItem(thumb.parent, 0, 0).x, 3)
    mouseClick(toggle)
    compare(thumb.mapToItem(thumb.parent, 0, 0).x, 19)
    testHub.motionEnabled = true
    mouseClick(toggle)
    tryVerify(() => Math.abs(thumb.mapToItem(thumb.parent, 0, 0).x - 3) < 0.01)
    // Keyboard activation settles immediately even while motionEnabled is true.
    toggle.forceActiveFocus()
    keyClick(Qt.Key_Space)
    compare(thumb.mapToItem(thumb.parent, 0, 0).x, 19)

    // Shortcut choice transitions idle -> loading -> success and persists via ConfigureShortcut.py result.
    testHub.motionEnabled = false
    const choice = findChild(settings, "settings.shortcut.SUPER + CTRL + I")
    const spinner = findChild(choice, "settings.shortcut.SUPER + CTRL + I.spinner")
    const successMark = findChild(choice, "settings.shortcut.SUPER + CTRL + I.successMark")
    compare(choice.submitState, "idle")
    mouseClick(choice)
    compare(choice.submitState, "loading")
    verify(process.running)
    compare(spinner.opacity, 1)
    compare(spinner.scale, 1)
    compare(successMark.scale, 1)

    process.stdout.text = JSON.stringify({ok: true, shortcut: "SUPER + CTRL + I", message: "Shortcut updated"})
    process.running = false
    process.exited(0, 0)
    compare(choice.submitState, "success")
    compare(successMark.opacity, 1)
    compare(successMark.scale, 1)
    compare(prefs.shortcut, "SUPER + CTRL + I")
    compare(JSON.parse(file.content).shortcut, "SUPER + CTRL + I")
  }

  // Verify ready gating, Saved badge receipts across pointer/keyboard edits, rapid repeats, and hide reset.
  function test_saveSettingsBadgeAndRapidRepeats() {
    const savedBadge = findChild(settings, "settings.savedBadge")
    const savedLabel = findChild(settings, "settings.savedBadge.label")
    const posLeft = findChild(settings, "settings.position.left")
    const posRight = findChild(settings, "settings.position.right")
    const shapeNotch = findChild(settings, "settings.shape.notch")
    const manual = findChild(settings, "settings.order.manual")
    const toggle = findChild(settings, "settings.reduceMotion")
    verify(savedBadge && savedLabel)
    compare(savedBadge.opacity, 0)

    // Controls stay disabled while preferences are not ready.
    prefs.ready = false
    verify(!posLeft.enabled)
    verify(!toggle.enabled)
    prefs.ready = true
    verify(posLeft.enabled)
    verify(toggle.enabled)

    // Reduced motion settles the Saved receipt immediately without scaling.
    mouseClick(posLeft)
    compare(prefs.placement, "left")
    verify(settings.settingsSaved)
    compare(savedBadge.opacity, 1)
    compare(savedBadge.scale, 1)
    compare(savedLabel.text, "settingsSaved")

    // Keyboard activation settles immediately even while motionEnabled is enabled.
    testHub.motionEnabled = true
    shapeNotch.forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(prefs.style, "notch")
    verify(settings.instantSavedFeedback)
    compare(savedBadge.opacity, 1)
    compare(savedBadge.scale, 1)

    // Rapid pointer repeats remain unblocked and keep the badge visible without dropping to 0.
    mouseClick(posRight)
    compare(prefs.placement, "right")
    verify(!settings.instantSavedFeedback)
    mouseClick(manual)
    verify(prefs.userOrdered)
    mouseClick(toggle)
    verify(prefs.reduceMotion)
    tryCompare(savedBadge, "opacity", 1)

    // Verify real persistence of all accumulated changes.
    const saved = JSON.parse(file.content)
    compare(saved.style, "notch")
    compare(saved.placement, "right")
    compare(saved.userOrdered, true)
    compare(saved.reduceMotion, true)

    settings.visible = false
    verify(!settings.settingsSaved)
    compare(savedBadge.opacity, 0)
  }
}
