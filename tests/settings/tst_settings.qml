import QtQuick
import QtTest
import "../.."
import "../../IslandModel.js" as Island

TestCase {
  id: test
  name: "IslandSettings"
  when: windowShown
  visible: true
  width: 360
  height: 760

  QtObject {
    id: preferences
    readonly property color ink: "#f6f6f6"
    readonly property color mutedInk: "#a2a2a2"
    readonly property color hairline: "#22dfdfdf"
    readonly property color accent: "#cacaca"
    readonly property bool preferencesReady: true
    property bool motionEnabled: false
    property string appearance: "island"
    property string placement: "center"
    property int compactWidthLimit: 360
    property string preferredCategory: "auto"
    readonly property var displayOptions: [{name: "follow", label: "Follow focused display"}]
    readonly property bool displayMissing: false
    readonly property string displayChoice: "follow"
    readonly property string displayLabel: "Follow focused display"
    property string shortcut: "SUPER + ALT + I"
    property bool shortcutUpdating: false
    property string shortcutResult: ""
    readonly property var timerState: ({active: false})
    property var categoryOrder: ["music", "agents", "timer"]
    property bool userOrdered: false
    property bool reduceMotion: false
    property bool instantPanelChange: false

    function tr(key) {
      const labels = {settingsPixels: "%1 px", settingsMoveDown: "Move %1 down",
        settingsMoveUp: "Move %1 up", settingsShortcutChoice: "Show / hide island: %1"}
      return labels[key] || key
    }
    function revealFocus(item) {}
    function setStyle(name) {
      appearance = name
      return true
    }
    function setShortcut(value) { shortcutUpdating = true }
    function setLayout(changes) {
      if ("placement" in changes) placement = changes.placement
      if ("compactWidth" in changes) compactWidthLimit = changes.compactWidth
      if ("preferredCategory" in changes) preferredCategory = changes.preferredCategory
      if ("userOrdered" in changes) userOrdered = changes.userOrdered
      if ("reduceMotion" in changes) reduceMotion = changes.reduceMotion
    }
    function withoutPanelMotion(change) {
      instantPanelChange = true
      try { change() }
      finally { instantPanelChange = false }
    }
    function withoutCompactMotion(change) { change() }
    function moveCategory(category, delta) {
      categoryOrder = Island.reorderCategory(categoryOrder, category, delta)
    }
  }

  SettingsView {
    id: settings
    width: parent.width - 24
    hub: preferences
  }

  function init() {
    settings.visible = false
    settings.visible = true
    preferences.appearance = "island"
    preferences.placement = "center"
    preferences.compactWidthLimit = 360
    preferences.preferredCategory = "auto"
    preferences.categoryOrder = ["music", "agents", "timer"]
    preferences.userOrdered = false
    preferences.reduceMotion = false
    preferences.motionEnabled = false
    preferences.shortcut = "SUPER + ALT + I"
    preferences.shortcutUpdating = false
    preferences.shortcutResult = ""
  }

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
    compare(preferences.categoryOrder, ["agents", "music", "timer"])
    verify(down().activeFocus)
    keyClick(Qt.Key_Space)
    compare(preferences.categoryOrder, ["agents", "timer", "music"])
    verify(up().activeFocus)
    verify(!down().enabled)
    mouseClick(recent)
    verify(!down().visible)
    mouseClick(manual)
    tryVerify(() => up().visible)
    compare(preferences.categoryOrder, ["agents", "timer", "music"])
  }

  function test_motionSwitchTracksPreference() {
    const toggle = findChild(settings, "settings.reduceMotion")
    verify(!toggle.checked)
    mouseClick(toggle)
    verify(preferences.reduceMotion && toggle.checked)
    toggle.forceActiveFocus()
    keyClick(Qt.Key_Space)
    verify(!preferences.reduceMotion && !toggle.checked)
    preferences.reduceMotion = true
    verify(toggle.checked)
  }

  function test_switchThumbAndShortcutSubmitStates() {
    const toggle = findChild(settings, "settings.reduceMotion")
    const thumb = findChild(settings, "settings.reduceMotion.thumb")
    verify(thumb)
    // Reduced motion settles the thumb position immediately on both pointer and keyboard toggles.
    compare(thumb.mapToItem(thumb.parent, 0, 0).x, 3)
    mouseClick(toggle)
    compare(thumb.mapToItem(thumb.parent, 0, 0).x, 19)
    preferences.motionEnabled = true
    mouseClick(toggle)
    tryVerify(() => Math.abs(thumb.mapToItem(thumb.parent, 0, 0).x - 3) < 0.01)
    // Keyboard activation settles immediately even while motionEnabled is true.
    toggle.forceActiveFocus()
    keyClick(Qt.Key_Space)
    compare(thumb.mapToItem(thumb.parent, 0, 0).x, 19)

    // Shortcut choice transitions idle -> loading -> success and stays unscaled under reduced motion.
    preferences.motionEnabled = false
    const choice = findChild(settings, "settings.shortcut.SUPER + CTRL + I")
    const spinner = findChild(choice, "settings.shortcut.SUPER + CTRL + I.spinner")
    const successMark = findChild(choice, "settings.shortcut.SUPER + CTRL + I.successMark")
    compare(choice.submitState, "idle")
    mouseClick(choice)
    compare(choice.submitState, "loading")
    compare(spinner.opacity, 1)
    compare(spinner.scale, 1)
    compare(successMark.scale, 1)
    preferences.shortcut = "SUPER + CTRL + I"
    preferences.shortcutResult = "Shortcut updated"
    preferences.shortcutUpdating = false
    compare(choice.submitState, "success")
    compare(successMark.opacity, 1)
    compare(successMark.scale, 1)
  }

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

    // Reduced motion settles the Saved receipt immediately without scaling.
    mouseClick(posLeft)
    compare(preferences.placement, "left")
    verify(settings.settingsSaved)
    compare(savedBadge.opacity, 1)
    compare(savedBadge.scale, 1)
    compare(savedLabel.text, "settingsSaved")

    // Keyboard activation settles immediately even while motionEnabled is enabled.
    preferences.motionEnabled = true
    shapeNotch.forceActiveFocus()
    keyClick(Qt.Key_Return)
    compare(preferences.appearance, "notch")
    verify(settings.instantSavedFeedback)
    compare(savedBadge.opacity, 1)
    compare(savedBadge.scale, 1)

    // Rapid pointer repeats remain unblocked and keep the badge visible without dropping to 0.
    mouseClick(posRight)
    compare(preferences.placement, "right")
    verify(!settings.instantSavedFeedback)
    mouseClick(manual)
    verify(preferences.userOrdered)
    mouseClick(toggle)
    verify(preferences.reduceMotion)
    tryCompare(savedBadge, "opacity", 1)

    settings.visible = false
    verify(!settings.settingsSaved)
    compare(savedBadge.opacity, 0)
  }
}
