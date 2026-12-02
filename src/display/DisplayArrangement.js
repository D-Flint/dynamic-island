// Pure layout-geometry helpers for DisplayView.qml: computes rotated/scaled tile
// dimensions, workspace bounding boxes, overlap conflicts, and magnetic snapping.

// Hyprland reports native mode dimensions. Odd transforms swap the logical axes.
function size(row) {
  return {
    width: Math.floor((row.transform % 2 ? row.height : row.width) / row.scale),
    height: Math.floor((row.transform % 2 ? row.width : row.height) / row.scale)
  }
}

// Return only active, non-mirrored displays that occupy independent layout space.
function tiles(rows) {
  return rows.filter(row => row.enabled && !row.mirror)
}

// Compute the bounding rectangle enclosing all active display tiles.
function bounds(rows) {
  const enabled = tiles(rows)
  if (!enabled.length) return { x: 0, y: 0, width: 1, height: 1 }
  const x = Math.min(...enabled.map(row => row.x))
  const y = Math.min(...enabled.map(row => row.y))
  return {
    x: x, y: y,
    width: Math.max(...enabled.map(row => row.x + size(row).width)) - x,
    height: Math.max(...enabled.map(row => row.y + size(row).height)) - y
  }
}

// Pairwise axis-aligned overlap check and conflict pair lookup across active tiles.
function overlaps(row, other) {
  const a = size(row)
  const b = size(other)
  return row.x < other.x + b.width && other.x < row.x + a.width &&
    row.y < other.y + b.height && other.y < row.y + a.height
}

function conflict(rows) {
  const enabled = tiles(rows)
  for (let i = 0; i < enabled.length; ++i) {
    for (let j = i + 1; j < enabled.length; ++j) {
      if (overlaps(enabled[i], enabled[j])) return [enabled[i].name, enabled[j].name]
    }
  }
  return []
}

// Snap dragged tile coordinates (x, y) to nearby neighbor edges within distance.
function snap(row, rows, x, y, distance) {
  const extent = size(row)
  let dx = distance + 1
  let dy = distance + 1
  for (const other of tiles(rows)) {
    if (other.name === row.name) continue
    const otherSize = size(other)
    for (const edge of [other.x, other.x + otherSize.width]) {
      for (const change of [edge - x, edge - x - extent.width])
        if (Math.abs(change) < Math.abs(dx)) dx = change
    }
    for (const edge of [other.y, other.y + otherSize.height]) {
      for (const change of [edge - y, edge - y - extent.height])
        if (Math.abs(change) < Math.abs(dy)) dy = change
    }
  }
  return {x: Math.round(x + (Math.abs(dx) <= distance ? dx : 0)),
    y: Math.round(y + (Math.abs(dy) <= distance ? dy : 0))}
}
