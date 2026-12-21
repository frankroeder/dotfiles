// Notch + layout helpers adapted from omarchy-mac (quattro). Apple notched panels
// expose rows above the 16:10 area; the bar must be at least that tall on eDP-1.

// The cutout is exactly the rows the panel carries above its 16:10 area: 3024x1964
// is 1964 - 1890 = 74 physical rows, which is also macOS's 37pt menu bar at 2x. A
// per-panel lookup table used to override this with 64 and left a 10px band of window
// content behind the camera housing at scale 1.333 — the geometry is the measurement.
function notchHeight(screenName, logicalWidth, logicalHeight) {
  if (String(screenName || "").indexOf("eDP") !== 0) return 0

  var width = Number(logicalWidth)
  var height = Number(logicalHeight)
  if (!(width > 0) || !(height > 0)) return 0

  var strip = height - (width * 10) / 16
  if (strip <= 0 || strip > height / 20) return 0
  return Math.ceil(strip)
}

function formatAge(sinceUnix, nowUnix) {
  var since = Number(sinceUnix)
  var now = Number(nowUnix)
  if (!(since > 0) || !(now >= since)) return ""
  var sec = Math.floor(now - since)
  var d = Math.floor(sec / 86400)
  var h = Math.floor((sec % 86400) / 3600)
  var m = Math.floor((sec % 3600) / 60)
  if (d > 0) return d + "d " + h + "h"
  if (h > 0) return h + "h " + m + "m"
  return m + "m"
}

// "VPN dropped" toast (BarData): a NetworkManager VPN that was up is gone while the same link is still up. Not when
// it was expected (switched off in the Network pane, or the machine just woke: a suspend takes everything down), not
// when the link went too or changed (laptop left the network), not for an external tunnel (no profile: uuid "").
// prev: { vpn, uuid, link }, next: { vpn, link } from two asahi-network samples.
function vpnDropped(prev, next, expected) {
  if (expected || !prev.vpn || !prev.uuid || next.vpn) return false
  return !!next.link && next.link === prev.link
}

// Airplane mode = every rfkill radio blocked (soft or hard), however it got there (asahi-airplane, the panes' switches).
// One `rfkill event` line ("<time>: idx 1 type 2 op 0 soft 1 hard 0"; op 0 add, 1 gone, 2 change) folds into radios
// (idx → blocked, kept by the caller); returns the airplane state, null for a line that is no event and for a removal
// (a radio gone for a moment — BT reset, resume — left only blocked ones: plane glyph + Osd on / off for nothing).
function rfkillAirplane(radios, line) {
  var m = /idx (\d+) type \d+ op (\d+) soft (\d) hard (\d)/.exec(String(line))
  if (!m) return null
  if (m[2] === "1") { delete radios[m[1]]; return null }
  radios[m[1]] = m[3] === "1" || m[4] === "1"
  var ids = Object.keys(radios)
  return ids.length > 0 && ids.every(function (id) { return radios[id] })
}

// The painted bar: at least barSize, and on an Apple panel the rows above the 16:10 area
// when those are taller (the camera strip). External screens stay barSize.
function barStripHeight(apple, name, w, h, bar) {
  var base = Number(bar) > 0 ? Number(bar) : 40
  if (!apple || String(name || "").indexOf("eDP") !== 0) return base
  return Math.max(base, notchHeight(name, w, h))
}

// A sample costs ~0.3 s of CPU: only when a stretch comes, goes or moves an edge by 4 % of the bar, not on every
// workspace switch or badge.
function inkSpansMoved(before, after) {
  var a = String(before || "").split(/[,-]/), b = String(after || "").split(/[,-]/)
  return a.length !== b.length || b.some(function (v, i) { return Math.abs(v - a[i]) >= 0.0399 })
}

// Widget stretches for the ink sampler, "start-end" fractions of the bar. Neighbours
// within 2% join; each end rounds outward to a hundredth (omarchy's widget spans).
function joinInkSpans(parts) {
  var spans = []
  for (var i = 0; i < (parts || []).length; i++) {
    var s = parts[i]
    if (s && s[1] > s[0]) spans.push([s[0], s[1]])
  }
  spans.sort(function (a, b) { return a[0] - b[0] })
  var joined = []
  for (var j = 0; j < spans.length; j++) {
    var last = joined[joined.length - 1]
    if (last && spans[j][0] - last[1] <= 0.02) last[1] = Math.max(last[1], spans[j][1])
    else joined.push([spans[j][0], spans[j][1]])
  }
  return joined.map(function (s) {
    return (Math.floor(s[0] * 100) / 100).toFixed(2) + "-" + (Math.ceil(s[1] * 100) / 100).toFixed(2)
  }).join(",")
}

function notchRegionInset(contentWidth, spacerWidth) {
  // sketchybar's `bar notch_width` in QML terms: the cutout is a hole the layout may
  // not use, not a spacer. Returns the distance from either bar edge to the near edge
  // of that hole, so the left cluster owns [0, width - inset] and the right cluster
  // owns [inset, width]. 0 means the whole strip is usable (no notch on this screen).
  var width = Number(contentWidth) || 0
  var spacer = Number(spacerWidth) || 0
  if (!(width > 0) || !(spacer > 0)) return 0
  return Math.ceil((width + spacer) / 2)
}

// What the right cluster shows beyond its fixed chips (BarHost.grants): `room` = what those leave, `w` = what each
// part costs (0 = not there). Asked most important first; a status chip or the tray shows whole or not at all, the
// words stop at the first that does not fit (the VPN uptime never shows without its name). trayCount = icons that want
// a slot, trayHidden = hidden ones of running apps (they keep the pill up).
function rightGrants(room, w, trayCount, traySlot, notched, trayHidden) {
  var out = {}
  var left = Number(room) || 0
  function take(key, width) {
    out[key] = (Number(width) || 0) <= left
    if (out[key]) left -= Number(width) || 0
  }
  take("rec", w.rec)
  take("share", w.share)
  take("timer", w.timer)
  take("awake", w.awake)
  take("night", w.night)
  // The tray's foot in the door: its one icon, or the "+N" pill.
  var pill = 30
  var more = trayHidden > 0
  var trayMin = trayCount === 1 && !more ? traySlot : trayCount > 0 || more ? pill : 0
  take("tray", trayMin)
  take("cup", w.cup)
  take("updates", w.updates)
  // Then all its icons inline while they fit (at most 3), else as many as fit beside the pill.
  out.trayInline = 0
  if (out.tray && trayMin > 0) {
    var trayRoom = left + trayMin
    out.trayInline = trayCount <= 3 && trayCount * traySlot + (more ? pill : 0) <= trayRoom
      ? trayCount : Math.max(0, Math.min(3, Math.floor((trayRoom - pill) / traySlot)))
    left = trayRoom - out.trayInline * traySlot - (more || trayCount > out.trayInline ? pill : 0)
  }
  var words = [["ccu", w.ccu], ["vpnName", w.vpnName], ["vpnAge", w.vpnAge], ["netName", w.netName]]
  for (var i = 0; i < words.length; i++) {
    var width = Number(words[i][1]) || 0
    // The VPN's name / uptime only on screens without a notch: beside the cutout the shield says enough.
    if (width > left || (words[i][0] === "vpnName" && notched)) break
    out[words[i][0]] = width > 0
    left -= width
  }
  return out
}

// Tray icons arrive either as a path or as "name?path=/dir"; both the bar and the panel
// need the file URL, and both want the tooltip with the app's own name trimmed off
// ("Nextcloud: Last sync ..." under a row already titled Nextcloud).
function trayIcon(icon) {
  var raw = String(icon || "")
  var at = raw.indexOf("?path=")
  if (at < 0) return raw
  var name = raw.slice(0, at)
  return "file://" + raw.slice(at + 6) + "/" + name.slice(name.lastIndexOf("/") + 1)
}

function trayDetail(title, tooltipTitle) {
  var name = String(title || "").trim()
  var tip = String(tooltipTitle || "").trim()
  if (name !== "" && tip.indexOf(name) === 0)
    tip = tip.slice(name.length).replace(/^[\s:·-]+/, "")
  var squash = function (s) { return s.replace(/\s+/g, "").toLowerCase() }
  return squash(tip) === squash(name) ? "" : tip
}

function notchSpacerWidth(screenName, logicalWidth) {
  // Reserve horizontal center gap on the built-in panel so widgets don't sit under the camera.
  if (String(screenName || "").indexOf("eDP") !== 0) return 0
  var width = Number(logicalWidth)
  if (!(width > 0)) return 0
  // Camera cutout is 370 of 3024 px (185pt of 1512 on the 14" Pro), so a width
  // fraction holds at every legal scale. +6px air per side.
  return Math.ceil(width * 370 / 3024) + 12
}

// How far a bar popup hangs below its chip: chips are centred in the bar (taller on
// the eDP notch bar at 1.333×), so clear the bar bottom by `gap`, not just the chip.
function popupDrop(barH, chipH, gap) {
  return Math.max(0, Math.ceil((barH - chipH) / 2)) + (gap === undefined ? 6 : gap)
}

// The bar's Wi-Fi glyph by signal (asahi-network's four steps). From a dBm link level (/proc/net/wireless) through
// NetworkManager's own mapping (−100…−40 dBm → 0…100 %, nm_wifi_utils_level_to_quality): the scale of the script's
// nmcli SIGNAL, read live (nmcli shows the last scan, so the two can be a step apart).
var wifiGlyphs = ["󰤟", "󰤢", "󰤥", "󰤨"]
function wifiGlyph(dbm) {
  var pct = 100 - 100 * Math.abs(Math.max(-100, Math.min(-40, Number(dbm))) + 40) / 60
  return wifiGlyphs[pct >= 75 ? 3 : pct >= 50 ? 2 : pct >= 25 ? 1 : 0]
}
