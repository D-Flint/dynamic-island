// Shared by the QML selector and its regression checks.
function validDisplay(value) {
  return typeof value === "string" && value.length > 0 && value.length <= 128 && !/[\x00-\x1f\x7f]/.test(value)
}

function preferences(text) {
  var saved
  try { saved = JSON.parse(text) } catch (e) { saved = {} }
  if (!saved || typeof saved !== "object" || Array.isArray(saved)) saved = {}
  if (saved.style !== "island" && saved.style !== "notch") saved.style = "island"
  if (!validDisplay(saved.display)) saved.display = "follow"
  return saved
}

function screenFor(screens, display, focusedName) {
  var focused = null
  for (var i = 0; i < screens.length; i++) {
    if (display !== "follow" && screens[i].name === display) return screens[i]
    if (screens[i].name === focusedName) focused = screens[i]
  }
  // Retain the saved choice while disconnected, so reconnecting restores it.
  return focused || (screens.length ? screens[0] : null)
}
