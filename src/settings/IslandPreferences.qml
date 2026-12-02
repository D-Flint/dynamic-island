import QtQuick
import Quickshell
import Quickshell.Io

// Deep preferences module: owns island.json loading, watching, atomic saves,
// schema validation/clamping, unknown-key preservation, screen fallback, and
// Hyprland shortcut configuration.
Item {
  id: prefs
  visible: false
  width: 0
  height: 0

  // ---- Inputs ----
  property var connectedScreens: []
  property string focusedMonitorName: ""
  property var tr: function(key) { return key }

  // ---- Validated public state ----
  property bool ready: false
  property string style: "island"
  readonly property bool notch: style === "notch"
  property string display: "follow"
  property bool islandEnabled: true
  property bool lyricsVisible: true
  property string placement: "center"
  property string preferredCategory: "auto"
  property var categoryOrder: ["music", "agents", "timer"]
  property bool userOrdered: false
  property bool reduceMotion: false
  property int compactWidthLimit: 700
  property string shortcut: "SUPER + ALT + I"
  property string shortcutResult: ""
  // Cleared after shortcut and shortcutResult settle so observers read consistent state.
  property bool shortcutUpdating: false
  property var pinnedPanels: ({})
  readonly property string shortcutHelperPath: decodeURIComponent(Qt.resolvedUrl("ConfigureShortcut.py").toString().replace(/^file:\/\//, ""))

  // ---- Screen resolution ----
  readonly property var selectedScreen: {
    var screens = connectedScreens || []
    var focused = null
    for (var i = 0; i < screens.length; i++) {
      if (display !== "follow" && screens[i].name === display) return screens[i]
      if (screens[i].name === focusedMonitorName) focused = screens[i]
    }
    // Retain the saved choice while disconnected so reconnecting restores it.
    return focused || (screens.length ? screens[0] : null)
  }
  readonly property bool displayMissing: display !== "follow" &&
    !(connectedScreens || []).some(function(screen) { return screen.name === prefs.display })
  readonly property string displayLabel: display === "follow" ? translate("followDisplay")
    : displayMissing ? translate("displayDisconnected", display) : display
  readonly property var displayOptions: {
    var options = [{name: "follow", label: translate("followDisplay")}]
    var screens = connectedScreens || []
    for (var i = 0; i < screens.length; i++)
      options.push({name: screens[i].name, label: screens[i].name})
    return options
  }

  // ---- Internal raw store for unknown-key preservation ----
  QtObject {
    id: internal
    property var raw: ({})
  }

  // ---- Validation and normalization helpers ----
  // Interpolates %1 placeholders using the caller-provided translation lookup.
  function translate(key, arg) {
    var text = typeof tr === "function" ? tr(key) : key
    if (arg !== undefined && typeof text === "string" && text.indexOf("%1") >= 0)
      return text.arg(arg)
    return text
  }

  function validDisplay(value) {
    return typeof value === "string" && value.length > 0 && value.length <= 128 && !/[\x00-\x1f\x7f]/.test(value)
  }

  function validShortcut(value) {
    return typeof value === "string" && /^(off|(?:SUPER \+ )(?:ALT|CTRL) \+ [A-Z])$/.test(value)
  }

  function clampCompactWidth(value, fallback) {
    return typeof value === "number" && isFinite(value)
      ? Math.round(Math.max(320, Math.min(700, value)))
      : fallback
  }

  function normalizeCategoryOrder(order) {
    var known = ["music", "agents", "timer"]
    var out = []
    if (Array.isArray(order)) {
      for (var i = 0; i < order.length; i++) {
        var kind = order[i]
        if (known.indexOf(kind) >= 0 && out.indexOf(kind) < 0) out.push(kind)
      }
    }
    for (var j = 0; j < known.length; j++) {
      if (out.indexOf(known[j]) < 0) out.push(known[j])
    }
    return out
  }

  function normalizePinnedPanels(value) {
    return value && typeof value === "object" && !Array.isArray(value)
      ? Object.assign({}, value)
      : ({})
  }

  // Parses island.json text, normalizes every known preference, and marks ready.
  function applyText(rawText) {
    var parsed
    try { parsed = JSON.parse(rawText) } catch (e) { parsed = {} }
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) parsed = {}
    internal.raw = Object.assign({}, parsed)

    // Assign all validated fields before flipping ready so ready-gated
    // consumers (such as AgentStatus.py) never see default islandEnabled=true
    // when disk state disables the island.
    style = parsed.style === "island" || parsed.style === "notch" ? parsed.style : "island"
    display = validDisplay(parsed.display) ? parsed.display : "follow"
    islandEnabled = parsed.islandEnabled !== false
    lyricsVisible = parsed.lyricsVisible !== false
    placement = ["left", "center", "right"].indexOf(parsed.placement) >= 0 ? parsed.placement : "center"
    preferredCategory = ["music", "agents", "timer"].indexOf(parsed.preferredCategory) >= 0 ? parsed.preferredCategory : "auto"
    categoryOrder = normalizeCategoryOrder(parsed.categoryOrder)
    userOrdered = parsed.userOrdered === true
    reduceMotion = parsed.reduceMotion === true
    compactWidthLimit = clampCompactWidth(parsed.compactWidth, 700)
    shortcut = validShortcut(parsed.shortcut) ? parsed.shortcut : "SUPER + ALT + I"
    pinnedPanels = normalizePinnedPanels(parsed.pinnedPanels)
    ready = true
  }

  // Merges validated state back onto internal.raw so unknown keys survive saves.
  function save() {
    if (!ready) return
    var saved = Object.assign({}, internal.raw)
    saved.style = style
    saved.display = display
    saved.lyricsVisible = lyricsVisible
    saved.islandEnabled = islandEnabled
    saved.placement = placement
    saved.preferredCategory = preferredCategory
    saved.categoryOrder = categoryOrder
    saved.userOrdered = userOrdered
    saved.reduceMotion = reduceMotion
    saved.compactWidth = compactWidthLimit
    saved.shortcut = shortcut
    saved.pinnedPanels = pinnedPanels
    internal.raw = saved
    preferencesFile.setText(JSON.stringify(saved) + "\n")
  }

  // ---- Public query & mutator interface ----
  function panelSettings(kind) {
    var panels = pinnedPanels
    var entry = panels && typeof panels === "object" ? panels[kind] : null
    return entry && typeof entry === "object" && !Array.isArray(entry) ? entry : ({})
  }

  function setStyle(name) {
    if (!ready || (name !== "island" && name !== "notch")) return false
    style = name
    save()
    return true
  }

  function setDisplay(name) {
    var screens = connectedScreens || []
    if (!ready || (name !== "follow" && !screens.some(function(screen) { return screen.name === name }))) return false
    display = name
    save()
    return true
  }

  function setLyricsVisible(value) {
    if (!ready) return false
    lyricsVisible = !!value
    save()
    return true
  }

  function setIslandEnabled(value) {
    if (!ready) return false
    islandEnabled = !!value
    save()
    return true
  }

  function updateLayout(payload) {
    if (!ready) return false
    var p
    try { p = typeof payload === "string" ? JSON.parse(payload) : payload } catch (e) { return false }
    if (!p || typeof p !== "object" || Array.isArray(p)) return false
    if ("placement" in p)
      placement = ["left", "center", "right"].indexOf(p.placement) >= 0 ? p.placement : "center"
    if ("preferredCategory" in p)
      preferredCategory = ["music", "agents", "timer"].indexOf(p.preferredCategory) >= 0 ? p.preferredCategory : "auto"
    if ("categoryOrder" in p)
      categoryOrder = normalizeCategoryOrder(p.categoryOrder)
    if ("userOrdered" in p)
      userOrdered = p.userOrdered === true
    if ("reduceMotion" in p)
      reduceMotion = p.reduceMotion === true
    if ("compactWidth" in p)
      compactWidthLimit = clampCompactWidth(p.compactWidth, compactWidthLimit)
    save()
    return true
  }

  function reorderCategory(kind, delta) {
    if (!ready) return false
    if (delta !== -1 && delta !== 1) return false
    var next = normalizeCategoryOrder(categoryOrder)
    var index = next.indexOf(kind)
    if (index < 0) return false
    var target = Math.max(0, Math.min(next.length - 1, index + delta))
    next.splice(index, 1)
    next.splice(target, 0, kind)
    categoryOrder = next
    userOrdered = true
    save()
    return true
  }

  function updatePinnedPanel(kind, changes) {
    if (!ready || (kind !== "music" && kind !== "agents")) return false
    if (!changes || typeof changes !== "object" || Array.isArray(changes)) return false
    var next = Object.assign({}, pinnedPanels)
    next[kind] = Object.assign({}, panelSettings(kind), changes)
    pinnedPanels = next
    save()
    return true
  }

  function setShortcut(value) {
    if (!ready || shortcutUpdating || shortcutProcess.running) return false
    if (typeof value !== "string" || (!islandEnabled && value === "off")) return false
    shortcutUpdating = true
    shortcutProcess.command = ["python3", shortcutHelperPath, value]
    shortcutProcess.running = true
    return true
  }

  // ---- Backing file & shortcut process ----
  // Watches and atomically persists island.json under XDG state.
  FileView {
    id: preferencesFile
    objectName: "preferences.file"
    path: Quickshell.env("HOME") + "/.local/state/omarchy/island.json"
    atomicWrites: true
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: prefs.applyText(text())
    onLoadFailed: prefs.ready = true
  }

  // Runs ConfigureShortcut.py and commits shortcut changes only after reload succeeds.
  Process {
    id: shortcutProcess
    objectName: "preferences.shortcutProcess"
    stdout: StdioCollector {}
    onExited: {
      try {
        var result = JSON.parse(stdout.text)
        prefs.shortcutResult = typeof result.message === "string" ? result.message : ""
        if (result.ok && prefs.validShortcut(result.shortcut)) {
          prefs.shortcut = result.shortcut
          prefs.save()
        }
      } catch (e) {
        prefs.shortcutResult = prefs.translate("shortcutFailed")
      } finally {
        prefs.shortcutUpdating = false
      }
    }
  }
}
