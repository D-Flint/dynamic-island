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
    readonly property bool motionEnabled: false
    readonly property string appearance: "island"
    readonly property string placement: "center"
    readonly property int compactWidthLimit: 360
    readonly property string preferredCategory: "auto"
    readonly property var displayOptions: [{name: "follow", label: "Follow focused display"}]
    readonly property bool displayMissing: false
    readonly property string displayChoice: "follow"
    readonly property string displayLabel: "Follow focused display"
    readonly property string shortcut: "SUPER + ALT + I"
    readonly property bool shortcutUpdating: false
    readonly property string shortcutResult: ""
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
    function setLayout(changes) {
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
    preferences.categoryOrder = ["music", "agents", "timer"]
    preferences.userOrdered = false
    preferences.reduceMotion = false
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
}
