.pragma library

// Region picker geometry (RegionPicker.qml; test region_geom_test.js). Rects are { x, y, w, h } in one screen's local
// logical px; Hyprland and slurp speak global layout px (the screen's offset ox, oy).

// Under this many px of travel a press is a click (takes the window under it), not a drag.
var CLICK_PX = 4

// Hyprland clients (ipc objects: at, size, workspace, hidden, fullscreen, class, title) shown on this screen → local
// rects, clipped to it (sw × sh). `wsId` = the screen's active workspace. A fullscreen / maximized window hides the
// rest but the floating ones Hyprland draws over it (pinned: PiP, the webcam; or opened over it, a file chooser:
// `allowedOverFullscreen`, its renderer's own test): only they count (else a click took the hidden tile behind it).
function windowRects(clients, wsId, ox, oy, sw, sh) {
  var out = []
  var shown = clients.filter(function (c) { return c && c.at && c.size && !c.hidden && c.workspace && c.workspace.id === wsId })
  if (shown.some(function (c) { return c.fullscreen > 0 }))
    shown = shown.filter(function (c) { return c.fullscreen > 0 || c.floating && (c.pinned || c.allowedOverFullscreen) })
  for (var i = 0; i < shown.length; i++) {
    var c = shown[i]
    var l = Math.max(0, c.at[0] - ox), t = Math.max(0, c.at[1] - oy)
    var r = Math.min(sw, c.at[0] - ox + c.size[0]), b = Math.min(sh, c.at[1] - oy + c.size[1])
    if (r - l < 1 || b - t < 1) continue
    out.push({ x: l, y: t, w: r - l, h: b - t, name: c.name || c.class || "", title: c.title || "", floating: !!c.floating })
  }
  return out
}

// The window under (px, py): a floating one first (Hyprland draws them over the tiles), then the smallest rect that
// holds the point (asahi-capture-region's smart rule), else null.
function windowAt(rects, px, py) {
  var best = null
  for (var i = 0; i < rects.length; i++) {
    var r = rects[i]
    if (px < r.x || py < r.y || px >= r.x + r.w || py >= r.y + r.h) continue
    if (!best || r.floating && !best.floating || r.floating === best.floating && r.w * r.h < best.w * best.h) best = r
  }
  return best
}

// A drag from (x0, y0) to (x1, y1), corners in any order, clipped to the screen; whole px.
function dragRect(x0, y0, x1, y1, sw, sh) {
  var l = Math.round(Math.max(0, Math.min(x0, x1))), t = Math.round(Math.max(0, Math.min(y0, y1)))
  var r = Math.round(Math.min(sw, Math.max(x0, x1))), b = Math.round(Math.min(sh, Math.max(y0, y1)))
  return { x: l, y: t, w: Math.max(0, r - l), h: Math.max(0, b - t) }
}

function isClick(x0, y0, x1, y1) { return Math.abs(x1 - x0) < CLICK_PX && Math.abs(y1 - y0) < CLICK_PX }

// slurp's answer: "X,Y WxH" in global px.
function slurp(r, ox, oy) { return (r.x + ox) + "," + (r.y + oy) + " " + r.w + "x" + r.h }

// Where a label (lw × lh) goes: under the rect's bottom-right corner (`below`) or over its top-left one, flipped inside
// the rect when that side has no room, kept on the screen and out from under `bar` (the toolbar's rect, null = hidden): it
// goes just above it.
function tagPos(r, lw, lh, sw, sh, gap, below, bar) {
  var x = below ? r.x + r.w - lw : r.x
  var y = below ? r.y + r.h + gap : r.y - lh - gap
  if (below && y + lh > sh) y = r.y + r.h - lh - gap
  if (!below && y < 0) y = r.y + gap
  x = Math.max(0, Math.min(sw - lw, x))
  y = Math.max(0, Math.min(sh - lh, y))
  if (bar && x < bar.x + bar.w && x + lw > bar.x && y < bar.y + bar.h && y + lh > bar.y) y = Math.max(0, bar.y - lh - gap)
  return { x: x, y: y }
}

// Tab / Shift+Tab through the capture chips.
function cycle(keys, cur, dir) {
  var i = keys.indexOf(cur)
  return keys[((i < 0 ? 0 : i + dir) % keys.length + keys.length) % keys.length]
}
