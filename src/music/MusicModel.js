// Pure helper functions for synced lyric lookup, compact bar media text, and seek position clamping.
// MPRIS positions and lyric timestamps are seconds. No inferred audio levels.
// Find the active lyric index and text for a playback position (in seconds), guarding invalid inputs.
function lyricAt(lines, position) {
  var index = -1
  if (typeof position !== "number" || !isFinite(position) || position < 0)
    return { index: -1, text: "" }
  // Show each line 300 ms ahead of its timestamp to compensate for display lag.
  position += 0.30
  for (var i = 0; i < lines.length; i++) {
    if (lines[i][0] > position) break
    index = i
  }
  return { index: index, text: index >= 0 ? lines[index][1] : "" }
}

// Prefer the current non-empty lyric line in the compact bar, falling back to the track title.
function compactMediaText(title, lyric) {
  return lyric && lyric.trim() ? lyric : (title || "")
}

// Walk backward from index to return the latest non-blank lyric line for compact display.
function compactLyric(lines, index) {
  for (var i = Math.min(index, lines.length - 1); i >= 0; i--) {
    if (typeof lines[i][1] === "string" && lines[i][1].trim()) return lines[i][1]
  }
  return ""
}

// Convert a normalized [0, 1] slider fraction and track length (seconds) into a clamped target position.
function seekPosition(fraction, length) {
  if (typeof fraction !== "number" || !isFinite(fraction) ||
      typeof length !== "number" || !isFinite(length) || length <= 0) return null
  return Math.max(0, Math.min(1, fraction)) * length
}
