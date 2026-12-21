// Pure helpers for the launcher quick panels, adapted from omarchy's
// bluetooth/audio/monitor/network panel models (basecamp/omarchy, quattro).
// Conservative ES2018 — quickshell's QML JS engine must run this — and
// node-testable via module.exports (see quick_models_test.js).

// ---------- audio (omarchy.audio) ----------

function nodeProps(node) {
  return node && node.ready && node.properties ? node.properties : {}
}

function friendlyDeviceLabel(text) {
  var label = String(text || "").trim()
  label = label.replace(/^sof-soundwire\s+/i, "")
  label = label.replace(/^built-?in audio\s+/i, "")
  label = label.replace(/\s+Output$/i, "")
  label = label.replace(/\s+Input$/i, "")
  label = label.replace(/\bMicrophones\b/g, "Microphone")
  return label
}

function nodeLabel(node) {
  if (!node) return "Unknown"
  var p = nodeProps(node)
  var nickname = friendlyDeviceLabel(node.nickname || node.nick || p["node.nick"] || p["device.profile.description"] || "")
  if (nickname) return nickname
  return friendlyDeviceLabel(node.description || p["node.description"] || node.name || "Unknown")
}

function isHeadphones(node) {
  if (!node) return false
  var p = nodeProps(node)
  var blob = String([
    node.name, node.description, node.nickname,
    p["device.icon-name"] || "",
    p["device.product.name"] || "",
    p["node.description"] || "",
    p["node.nick"] || ""
  ].join(" ")).toLowerCase()
  return blob.indexOf("headphone") !== -1
    || blob.indexOf("headset") !== -1
    || blob.indexOf("earbud") !== -1
    || blob.indexOf("earphone") !== -1
    || blob.indexOf("airpod") !== -1
}

function sinkGlyph(node) {
  if (!node) return "󰓃"
  if (isHeadphones(node)) return "󰋋"
  var p = nodeProps(node)
  var blob = String([
    node.name, node.description, node.nickname,
    p["device.icon-name"] || "",
    p["device.product.name"] || ""
  ].join(" ")).toLowerCase()
  if (blob.indexOf("bluez") !== -1 || blob.indexOf("bluetooth") !== -1) return "󰂯"
  if (blob.indexOf("hdmi") !== -1 || blob.indexOf("display") !== -1) return "󰍹"
  return "󰓃"
}

function sourceGlyph(node) {
  if (!node) return "󰍬"
  var p = nodeProps(node)
  var blob = String([
    node.name, node.description, node.nickname,
    p["device.icon-name"] || ""
  ].join(" ")).toLowerCase()
  if (blob.indexOf("headset") !== -1) return "󰋋"
  if (blob.indexOf("bluez") !== -1 || blob.indexOf("bluetooth") !== -1) return "󰂯"
  if (blob.indexOf("webcam") !== -1 || blob.indexOf("camera") !== -1) return "󰄀"
  return "󰍬"
}

function rawStreamLabel(node) {
  if (!node) return ""
  var p = nodeProps(node)
  return p["application.name"]
    || node.description
    || p["media.name"]
    || p["node.name"]
    || node.name
    || ""
}

// A playback stream publishes isSink; capture streams publish as sources.
// Avoids reading node.properties for classification (invalid until bound).
function isPlaybackStream(node) {
  if (!node || !node.isStream) return false
  if (node.isSink === true) return true
  var mediaClass = String(node.type || "")
  return mediaClass.indexOf("Stream/Output/Audio") !== -1
    || mediaClass.indexOf("AudioOutStream") !== -1
    || mediaClass.indexOf("Output") !== -1
}

function isAudioSource(node) {
  if (!node) return false
  if (node.audio) return true
  var mediaClass = String(node.type || "")
  return mediaClass.indexOf("Audio/Source") !== -1
    || mediaClass.indexOf("AudioSource") !== -1
    || mediaClass.indexOf("Source") !== -1
}

// asahi-audio's filter-chain streams (effect_output.*) are not apps.
// The speaker DSP's own streams, not apps: Aurora's speakerguardd-v2 (sgv2.protect / sgv2.voicing, since 2026-11-28),
// the older effect_output.* convolver.
function isDspStream(node) {
  return /^(effect_output|sgv2)\./.test(String((node && node.name) || ""))
}

// The mic array's raw channels (speakerguardd-v2's `sgv2.mic.raw.*`, 3 × AUX): the DSP's input, not a mic for apps.
// Picked once in the Input list it stayed the default (WirePlumber remembers it): calls got the unprocessed array.
function isRawMicArray(node) {
  return /^sgv2\.mic\.raw\./.test(String((node && node.name) || ""))
}

// A playback stream's name and what it plays, for the mixer (idea: omarchy audio Model.js streamLabel / mprisLabelsFor).
// Firefox puts the tab title in media.name; Chromium names every stream "Playback", so the one playing MPRIS player of
// that app names it (Apple Music is a Chromium app). players: [{ name, identity, title, playing }]. Ambiguous = no guess.
var GENERIC_MEDIA = /^(playback|audio ?stream|output|sound|media|webrtc.*)$/i
function streamInfo(node, players) {
  var p = nodeProps(node)
  var app = String(p["application.name"] || "")
  var name = friendlyDeviceLabel(rawStreamLabel(node)) || "Stream"
  var media = String(p["media.name"] || "").trim()
  if (media && !GENERIC_MEDIA.test(media) && media !== app && media !== name) return { name: name, detail: media }
  var a = app.toLowerCase()
  var hits = !a ? [] : (players || []).filter(function(pl) {
    var id = String(pl.identity || "").toLowerCase()
    return pl.playing && id && (id.indexOf(a) >= 0 || a.indexOf(id) >= 0)
  })
  if (hits.length !== 1) return { name: name, detail: "" }
  return { name: hits[0].name || name, detail: hits[0].title || "" }
}

function audioNodeKey(node) {
  if (!node) return ""
  if (node.id != null && String(node.id) !== "") return "id:" + String(node.id)
  if (node.name) return "name:" + String(node.name)
  return "desc:" + String(node.description || "")
}

function matchNodeByName(nodes, name) {
  var want = String(name || "").trim()
  if (!want) return null
  var list = nodes || []
  var i, node
  for (i = 0; i < list.length; i++) {
    node = list[i]
    if (node && node.name === want) return node
  }
  for (i = 0; i < list.length; i++) {
    node = list[i]
    if (!node || !node.name) continue
    if (node.name.indexOf(want) !== -1 || want.indexOf(node.name) !== -1) return node
  }
  return null
}

// Prefer pactl/wpctl default name (Quickshell defaultAudioSink can stick on
// the Asahi DSP/speaker node while EarPods is the actual default).
function resolveDefaultNode(pwDefault, held, candidates, nameHint) {
  var byName = matchNodeByName(candidates, nameHint)
  if (byName) return byName
  var list = candidates || []
  var k = audioNodeKey(pwDefault)
  var i
  if (k) {
    for (i = 0; i < list.length; i++) {
      if (audioNodeKey(list[i]) === k) return list[i]
    }
    return pwDefault
  }
  k = audioNodeKey(held)
  if (k) {
    for (i = 0; i < list.length; i++) {
      if (audioNodeKey(list[i]) === k) return list[i]
    }
  }
  return held || pwDefault || null
}

function audioNodeKeys(list) {
  var keys = []
  var i
  if (!list) return keys
  for (i = 0; i < list.length; i++) keys.push(audioNodeKey(list[i]))
  keys.sort()
  return keys
}

function sameAudioNodes(prev, next) {
  if (prev === next) return true
  var a = audioNodeKeys(prev)
  var b = audioNodeKeys(next)
  var i
  if (a.length !== b.length) return false
  for (i = 0; i < a.length; i++) if (a[i] !== b[i]) return false
  return true
}

// Keep the previous snapshot when PipeWire republishes the same nodes
// (volume/peak ticks). A fresh array of the same ids rebuilds Repeaters.
function adoptAudioNodes(prev, next) {
  var incoming = Array.isArray(next) ? next : []
  var current = Array.isArray(prev) ? prev : []
  var i
  if (incoming.length === current.length) {
    for (i = 0; i < incoming.length; i++) {
      if (incoming[i] !== current[i]) break
    }
    if (i === incoming.length) return current
  }
  if (sameAudioNodes(current, incoming)) {
    for (i = 0; i < current.length; i++) {
      if (incoming.indexOf(current[i]) === -1) return incoming.slice()
    }
    return current
  }
  return incoming.slice()
}

// ---------- monitors (omarchy.monitor) ----------

// Floor 4 %: the panel's lowest lit level on the slider's -e2 curve (1–3 % round to level 0 = dark).
function clampBrightness(value) {
  var n = Number(value)
  if (!isFinite(n)) return 4
  return Math.max(4, Math.min(100, Math.round(n)))
}

function formatScale(scale) {
  var n = Number(scale)
  if (!isFinite(n)) return ""
  var rounded = Math.round(n * 1000) / 1000
  if (Math.abs(rounded - Math.round(rounded)) < 0.0005) return String(Math.round(rounded))
  return String(rounded).replace(/(\.\d*?[1-9])0+$/, "$1")
}

function gcd(a, b) {
  while (b) {
    var remainder = a % b
    a = b
    b = remainder
  }
  return a
}

// Hyprland only accepts scales whose logical size divides the mode evenly;
// snap a requested scale to the nearest 1/120 divisor (omarchy's units).
// Walk both directions: rounding only upward turned 1.88 into 2 and 1.5
// on the 3024x1964 notch panel into 2 instead of 4/3.
function cleanScale(scale, width, height) {
  var requested = Number(scale)
  var modeWidth = Number(width)
  var modeHeight = Number(height)
  if (!isFinite(requested) || !isFinite(modeWidth) || !isFinite(modeHeight)
      || requested <= 0 || modeWidth <= 0 || modeHeight <= 0) return ""

  var divisor = gcd(Math.round(modeWidth * 120), Math.round(modeHeight * 120))
  var scaleUnits = Math.round(requested * 120)
  if (scaleUnits > divisor) scaleUnits = divisor
  if (scaleUnits < 1) scaleUnits = 1

  var down = scaleUnits
  var up = scaleUnits
  while (down > 1 && divisor % down !== 0) down--
  while (up < divisor && divisor % up !== 0) up++
  if (divisor % down !== 0) down = 1
  if (divisor % up !== 0) up = divisor
  var pick = (Math.abs(up - scaleUnits) < Math.abs(scaleUnits - down)) ? up : down
  return formatScale(pick / 120)
}

function logicalSize(width, height, scale) {
  var s = Number(scale)
  if (!isFinite(s) || s <= 0) s = 1
  return { w: (Number(width) || 0) / s, h: (Number(height) || 0) / s }
}

// After a scale/mode change, snap this output onto the nearest neighbor
// so a stale x/y cannot open a cursor gap (HDMI at -2560 with logical
// width 2048 left a 512px hole next to eDP-1).
function abutPosition(monitor, newW, newH, others) {
  var x = Number(monitor && monitor.x) || 0
  var y = Number(monitor && monitor.y) || 0
  var nw = Number(newW)
  var nh = Number(newH)
  if (!isFinite(nw) || nw <= 0 || !isFinite(nh) || nh <= 0) {
    return Math.round(x) + "x" + Math.round(y)
  }
  // Origin stays put (eDP-1 is 0x0). Closing a gap by shifting the laptop
  // would drag every mapped workspace off the committed layout.
  if (x === 0 && y === 0) return "0x0"

  var old = logicalSize(monitor && monitor.width, monitor && monitor.height, monitor && monitor.scale)
  var bestDist = Infinity
  var bestX = x
  var bestY = y
  var name = monitor && monitor.name

  function consider(dist, nx, ny) {
    if (dist < bestDist) {
      bestDist = dist
      bestX = nx
      bestY = ny
    }
  }

  var list = others || []
  for (var i = 0; i < list.length; i++) {
    var other = list[i]
    if (!other || other.disabled || (name && other.name === name)) continue
    var os = logicalSize(other.width, other.height, other.scale)
    if (!(os.w > 0) || !(os.h > 0)) continue
    var ox = Number(other.x) || 0
    var oy = Number(other.y) || 0
    consider(Math.abs((x + old.w) - ox), ox - nw, y)
    consider(Math.abs(x - (ox + os.w)), ox + os.w, y)
    consider(Math.abs((y + old.h) - oy), x, oy - nh)
    consider(Math.abs(y - (oy + os.h)), x, oy + os.h)
  }
  return Math.round(bestX) + "x" + Math.round(bestY)
}

// Drop position along another display's edge: at least 1 px shared, snapped to its start / centre / end within `snap`.
function alignAlong(v, size, start, len, snap) {
  v = Math.max(start - size + 1, Math.min(v, start + len - 1))
  var best = v
  var bestDist = Infinity
  var stops = [start, start + (len - size) / 2, start + len - size]
  for (var i = 0; i < stops.length; i++) {
    var d = Math.abs(stops[i] - v)
    if (d <= snap && d < bestDist) { best = stops[i]; bestDist = d }
  }
  return best
}

// Drop snapping (omarchy dropDisplay): the dragged box `b` ({x, y, w, h}, x/y = drop point) goes flush against a side of
// one of `others`, slid along that edge (alignAlong); candidates overlapping any display are out, the one nearest the
// drop point wins. null = nowhere free (snap back). Rounded: logical px.
function dropPosition(b, others, snap) {
  var best = null
  var bestDist = Infinity
  function free(c) {
    return others.every(function(o) { return c.x >= o.x + o.w || o.x >= c.x + b.w || c.y >= o.y + o.h || o.y >= c.y + b.h })
  }
  for (var i = 0; i < others.length; i++) {
    var o = others[i]
    var ax = alignAlong(b.x, b.w, o.x, o.w, snap)
    var ay = alignAlong(b.y, b.h, o.y, o.h, snap)
    var cands = [[o.x - b.w, ay], [o.x + o.w, ay], [ax, o.y - b.h], [ax, o.y + o.h]]
    for (var j = 0; j < cands.length; j++) {
      var c = { x: Math.round(cands[j][0]), y: Math.round(cands[j][1]) }
      var d = Math.hypot(c.x - b.x, c.y - b.y)
      if (d < bestDist && free(c)) { best = c; bestDist = d }
    }
  }
  return best
}

function matchingScaleIndex(scales, currentScale, width, height) {
  var current = Number(currentScale)
  if (!Array.isArray(scales) || !isFinite(current)) return -1

  var currentClean = cleanScale(current, width, height) || formatScale(current)
  var bestIndex = -1
  var bestDistance = Infinity
  for (var i = 0; i < scales.length; i++) {
    if (cleanScale(scales[i], width, height) !== currentClean) continue
    var distance = Math.abs(Number(scales[i]) - current)
    if (distance < bestDistance) {
      bestIndex = i
      bestDistance = distance
    }
  }
  return bestIndex
}

// How far a named preset may snap and still be offered. 1.25 → 4/3 on
// the notch panel is 0.08 — too far, that slot is the 1.33 preset.
var SCALE_SNAP_MAX = 0.06

// Dedup presets that collapse onto the same Hyprland-legal scale, and
// drop ones that only land there by a long snap (3 → 3.2, 1.875 → 2).
function availableScales(scales, width, height) {
  if (!Array.isArray(scales) || Number(width) <= 0 || Number(height) <= 0) return scales || []

  var byEffectiveScale = {}
  for (var i = 0; i < scales.length; i++) {
    var requested = Number(scales[i])
    var cleaned = cleanScale(requested, width, height)
    var effective = Number(cleaned)
    if (!isFinite(requested) || !isFinite(effective) || !cleaned) continue
    var distance = Math.abs(requested - effective)
    if (distance > SCALE_SNAP_MAX) continue

    var key = cleaned
    var existing = byEffectiveScale[key]
    if (!existing || distance < existing.distance) {
      byEffectiveScale[key] = {
        value: cleaned,
        index: i,
        distance: distance
      }
    }
  }

  return Object.keys(byEffectiveScale)
    .map(function(key) { return byEffectiveScale[key] })
    .sort(function(a, b) { return Number(a.value) - Number(b.value) || a.index - b.index })
    .map(function(candidate) { return candidate.value })
}

function monitorLayoutKey(m) {
  if (!m) return ""
  var desc = String(m.description || "").trim()
  if (/ULTRAFINE/i.test(desc)) return "lg-ultrafine"
  if (/P2723DE/i.test(desc)) return "dell-p2723de"
  if (desc) return desc
  return m.name || ""
}

// Shared candidates: omarchy's 1/1.25/1.6/2/3/4 plus the steps this
// setup actually commits (eDP 4/3, UltraFine 1.875, a 1.5 mid).
// availableScales keeps only values Hyprland accepts for the mode.
var SCALE_PRESETS = ["1", "1.25", "1.33", "1.5", "1.6", "1.875", "2", "3", "4"]

function scalePresetsFor(m) {
  var presets = SCALE_PRESETS.slice()
  var width = Number(m && m.width) || 0
  var height = Number(m && m.height) || 0
  var current = cleanScale(m && m.scale, width, height)
  if (!current) return presets
  var i
  for (i = 0; i < presets.length; i++) {
    if (cleanScale(presets[i], width, height) === current) return presets
  }
  presets.push(current)
  presets.sort(function(a, b) { return Number(a) - Number(b) })
  return presets
}

function monitorModeString(m) {
  if (!m) return "preferred"
  var w = Number(m.width) || 0
  var h = Number(m.height) || 0
  if (w <= 0 || h <= 0) return "preferred"
  var rr = m.refreshRate ? "@" + Number(m.refreshRate).toFixed(3) : ""
  return w + "x" + h + rr
}

function monitorPositionString(m) {
  if (!m) return "auto"
  return (Number(m.x) || 0) + "x" + (Number(m.y) || 0)
}

// Snapshot geometry of an enabled output so Enable can restore it after
// Disable. Hyprland's disabled JSON often zeros width/height.
function rememberEnabledMonitor(saved, m) {
  var next = saved || {}
  if (!m || m.disabled) return next
  var key = monitorLayoutKey(m)
  if (!key) return next
  var mode = monitorModeString(m)
  if (mode === "preferred") return next
  next = Object.assign({}, next)
  next[key] = {
    mode: mode,
    position: monitorPositionString(m),
    scale: m.scale || 1
  }
  return next
}

function modeAllowed(mode, availableModes) {
  if (!mode || mode === "preferred") return true
  if (!Array.isArray(availableModes) || !availableModes.length) return true
  var want = parseModeString(mode)
  if (!want) return true
  var i, p
  for (i = 0; i < availableModes.length; i++) {
    p = parseModeString(availableModes[i])
    if (p && p.width === want.width && p.height === want.height) return true
  }
  return false
}

// Fields for hl.monitor(..., disabled = false). Last-known beats a zeroed
// disabled probe; never omit disabled = false (the off rule would stick).
// If saved/live mode is not in availableModes, drop it (stale 4K after a
// Dell plug is EINVAL). Fall back to preferred, not another guessed mode.
function enableMonitorFields(m, saved) {
  var rec = (saved && m && (saved[monitorLayoutKey(m)] || saved[m.name])) || {}
  var modes = m && m.availableModes
  if (rec.mode && !modeAllowed(rec.mode, modes)) rec = {}
  var liveMode = monitorModeString(m)
  if (liveMode !== "preferred" && !modeAllowed(liveMode, modes)) liveMode = "preferred"
  return {
    mode: rec.mode || (liveMode !== "preferred" ? liveMode : "preferred"),
    position: rec.position || monitorPositionString(m),
    scale: rec.scale || (m && m.scale) || 1
  }
}

// `hyprctl monitors all -j` lists disabled outputs too. Every action that
// picks a monitor must filter them out: mirroring onto a clamshell'd eDP-1,
// or "external only" onto a still-disabled HDMI, leaves zero live outputs.
function enabledMonitors(mons) {
  return (mons || []).filter(function(m) { return m && !m.disabled })
}

function isMirroring(m) {
  return !!m && !!m.mirrorOf && m.mirrorOf !== "none"
}

// Hyprland 0.57 reports `mirrorOf` as the source's monitor id ("1"), older ones as its name: the source's name either way.
function mirrorSourceName(mons, m) {
  if (!isMirroring(m)) return ""
  var src = (mons || []).find(function(o) { return String(o.id) === String(m.mirrorOf) || o.name === m.mirrorOf })
  return src ? src.name : String(m.mirrorOf)
}

// A tile's title: the EDID model for an external (each USB-C port is its own DP-n), the connector otherwise.
// A hex-looking model (some panels) falls back to the make (idea: omarchy monitor Model.js displayTitle).
function monitorTitle(m) {
  if (!m || m.name === "eDP-1") return (m && m.name) || ""
  var model = String(m.model || "").trim()
  if (model && !/^(0x)?[0-9a-f]+$/i.test(model)) return model
  return String(m.make || "").trim() || m.name || ""
}

// Source = what stays real and keeps the workspaces. eDP-1 when it is on.
function mirrorSource(mons) {
  var on = enabledMonitors(mons)
  return on.find(function(m) { return m.name === "eDP-1" })
    || on.find(function(m) { return m.focused })
    || on[0] || null
}

// Targets become mirrors: dropped from the layout, no workspace, no input.
function mirrorTargets(mons, src) {
  if (!src) return []
  return enabledMonitors(mons).filter(function(m) {
    return m.name !== src.name && mirrorSourceName(mons, m) !== src.name
  })
}

// ---------- modes (resolution / refresh, hyprctl availableModes) ----------

function parseModeString(mode) {
  var m = String(mode || "").match(/^(\d+)x(\d+)@([\d.]+)/)
  if (!m) return null
  return { width: parseInt(m[1], 10), height: parseInt(m[2], 10), refresh: parseFloat(m[3]) }
}

// Unique resolutions in Hyprland's preference order, each with its refresh
// rates sorted high-to-low and `best` = the highest one.
// Pills keep the first (preferred) mode's shape and ≥ 1080 lines (omarchy #19583): a 4:3 mode stretches a 16:9
// screen, 720p and below are no use on a desk. The live mode (`current`) always stays, whatever its shape.
function resolutionOptions(modes, limit, current) {
  var byRes = {}
  var order = []
  var list = modes || []
  for (var i = 0; i < list.length; i++) {
    var p = parseModeString(list[i])
    if (!p) continue
    var key = p.width + "x" + p.height
    if (!byRes[key]) {
      byRes[key] = { width: p.width, height: p.height, refreshes: [] }
      order.push(key)
    }
    if (byRes[key].refreshes.indexOf(p.refresh) === -1) byRes[key].refreshes.push(p.refresh)
  }
  var max = limit == null ? 6 : limit
  var first = byRes[order[0]]
  var live = current ? byRes[Number(current.width) + "x" + Number(current.height)] : null
  var out = order.map(function(k) { return byRes[k] }).filter(function(r) {
    return r === first || r === live || (Math.abs(r.width / r.height - first.width / first.height) <= 0.01 && r.height >= 1080)
  })
  // Past the limit the live mode takes the last slot (a 5K list has 6 larger modes before 1920×1080).
  if (out.length > max) out = out.slice(0, max - 1).concat(out.indexOf(live) >= max - 1 ? [live] : out.slice(max - 1, max))
  out.forEach(function(r) {
    r.refreshes.sort(function(a, b) { return b - a })
    r.best = r.refreshes[0]
    r.label = r.width + "\u00d7" + r.height
  })
  return out
}

function refreshOptions(modes, width, height, limit) {
  var w = Number(width)
  var h = Number(height)
  var list = modes || []
  var out = []
  for (var i = 0; i < list.length; i++) {
    var p = parseModeString(list[i])
    if (!p || p.width !== w || p.height !== h) continue
    if (out.indexOf(p.refresh) === -1) out.push(p.refresh)
  }
  out.sort(function(a, b) { return b - a })
  var max = limit == null ? 6 : limit
  return out.slice(0, max)
}

function formatRefresh(hz) {
  var n = Number(hz)
  if (!isFinite(n)) return ""
  var rounded = Math.round(n * 100) / 100
  var s = rounded % 1 === 0 ? String(rounded) : String(rounded).replace(/0+$/, "").replace(/\.$/, "")
  return s + " Hz"
}

// hyprctl reports refreshRate with extra precision (59.951) vs the mode
// string's 2 decimals (59.95) — compare with tolerance.
function sameRefresh(a, b) {
  return isFinite(Number(a)) && isFinite(Number(b)) && Math.abs(Number(a) - Number(b)) < 0.05
}

function brightnessName(percent) {
  var p = Math.round(percent)
  if (p >= 95) return "Sun blast"
  if (p >= 80) return "Solar flare"
  if (p >= 65) return "Golden hour"
  if (p >= 45) return "Even day"
  if (p >= 30) return "Soft glow"
  if (p >= 20) return "Lamp light"
  if (p >= 10) return "Candlelit"
  return "Night owl"
}

// Auto-brightness (Aurora's aurora-display-light): its status file ("key=value" lines) and settings file
// ([General] Enabled / Profile, inline "# …" comments allowed) in words for the Displays pane.
function keyValues(text) {
  var o = {}
  String(text || "").split("\n").forEach(function(l) {
    var i = l.indexOf("=")
    if (i > 0) o[l.slice(0, i).trim()] = l.slice(i + 1).replace(/\s+#.*$/, "").trim()
  })
  return o
}
var AUTO_LIGHT_MODES = ["off", "dimmer", "balanced", "brighter"]
function autoLightMode(rcText) {
  var kv = keyValues(rcText)
  if (kv.Enabled === "false") return "off"
  var p = String(kv.Profile || "balanced").toLowerCase()
  return AUTO_LIGHT_MODES.indexOf(p) > 0 ? p : "balanced"   // "custom": shown as Balanced, kept until a pick
}
function autoLightHint(st, mode) {
  if (mode === "off") return "slider only"
  var lux = Number(st && st.lux)
  return isFinite(lux) && st.lux !== undefined ? Math.round(lux) + " lx room light" : ""
}
// Beside the curve picker: what the service does right now (its status `state`: holding = a level you set, kept until
// the light changes ~3×; off = Enabled=false: no sensor reads, no writes; waiting = panel asleep / lid shut).
function autoLightState(st, mode) {
  if (mode === "off" || !st || !st.state || st.state === "off") return ""
  return st.state === "holding" ? "Holding your level" : st.state === "waiting" ? "Waiting for the display"
    : "Following the room"
}

// ---------- bluetooth (omarchy panels/bluetooth) ----------

function cloneMap(map) {
  var next = {}
  for (var key in map || {}) next[key] = map[key]
  return next
}

function pendingAction(actions, address) {
  return address && actions && actions[address] ? actions[address] : ""
}

function withPendingAction(actions, address, action) {
  var next = cloneMap(actions)
  if (!address) return next
  if (action) next[address] = action
  else delete next[address]
  return next
}

// Drop pending entries the live device list has caught up with. Returns null
// when nothing changed so callers can skip the property write.
function settledPendingActions(actions, devices) {
  var next = cloneMap(actions)
  var changed = false
  for (var address in next) {
    var action = next[address]
    var found = null
    for (var i = 0; i < (devices || []).length; i++) {
      var d = devices[i]
      if (d && d.address === address) { found = d; break }
    }
    var remembered = found && (found.paired || found.bonded || found.trusted)
    if ((action === "connecting" && found && found.connected)
        || (action === "disconnecting" && found && !found.connected)
        || (action === "forgetting" && (!found || !remembered))) {
      delete next[address]
      changed = true
    }
  }
  return changed ? next : null
}

// ---------- network (omarchy panels/network) ----------

function formatHeaderFreq(mhz) {
  var v = parseFloat(mhz)
  if (!v) return ""
  if (v >= 2400 && v < 2500) return "2.4 GHz"
  if (v >= 4900 && v < 5925) return "5 GHz"
  if (v >= 5925 && v < 7125) return "6 GHz"
  if (v >= 57000 && v < 71000) return "60 GHz"
  var ghz = v / 1000
  return ghz.toFixed(ghz % 1 === 0 ? 0 : 1) + " GHz"
}

// Unique band labels for one SSID. Rows are nmcli fields [in-use, ssid, signal, security, freq].
// One label is not a choice: pinning the other band on this radio fails for about 20 s.
function ssidBands(rows, ssid) {
  var want = String(ssid || "")
  if (!want) return []
  var seen = {}
  var out = []
  for (var i = 0; i < (rows || []).length; i++) {
    var p = rows[i]
    if (!p || String(p[1] || "") !== want) continue
    var label = formatHeaderFreq(p[4] || "")
    if (!label || seen[label]) continue
    seen[label] = true
    out.push(label)
  }
  return out
}

// A later scan that sees fewer bands (only the active AP answered) keeps the longer list.
// The caller clears it when the SSID changes.
function holdBands(prev, next) {
  var a = prev || []
  var b = next || []
  return b.length >= a.length ? b.slice() : a.slice()
}

// The pill's next band: auto, then 5, then 2.4, only through bands this SSID has shown. A band it lacks always failed
// and reverted, so a pinned 5 GHz on a 5-only name never got back to auto.
function nextBand(band, choices) {
  var steps = ["auto"].concat(["5", "2.4"].filter(function(b) { return (choices || []).indexOf(b + " GHz") >= 0 }))
  var i = steps.indexOf(band || "auto")
  return i < 0 ? "auto" : steps[(i + 1) % steps.length]
}

// Show the band pill while a switch is running, while a band is pinned, or when this AP
// is on more than one band (5 and 2.4, or a 6 GHz name beside one of those).
function showBandControl(band, choices, busy) {
  if (busy) return true
  if (band && band !== "auto") return true
  return (choices || []).length > 1
}

// ---------- vpn (jkoestinger/omarchy-vpn NetworkManager model) ----------
// Glyphs from codepoints so the file survives editors that mangle nerd-font chars.
var GLYPH_LOCK = String.fromCodePoint(0xF033E)
var GLYPH_SHIELD = String.fromCodePoint(0xF0498)
var GLYPH_SHIELD_LOCK = String.fromCodePoint(0xF099D)

function parsePublicIp(raw) {
  var text = String(raw || "").trim()
  if (text === "" || text.length > 45) return ""
  if (/^\d{1,3}(\.\d{1,3}){3}$/.test(text)) {
    var octets = text.split(".")
    for (var i = 0; i < octets.length; i++) {
      if (parseInt(octets[i], 10) > 255) return ""
    }
    return text
  }
  if (/^[0-9a-fA-F:]+$/.test(text) && text.indexOf("::") === text.lastIndexOf("::")) {
    if (text.indexOf(":") !== -1 && !/:::/.test(text)) return text.toLowerCase()
  }
  return ""
}

function splitNmcliLine(line) {
  var text = String(line || "")
  for (var i = 0; i < text.length; i++) {
    if (text[i] === "\\") { i++; continue }
    if (text[i] === ":") return [unescapeNmcli(text.substring(0, i)), unescapeNmcli(text.substring(i + 1))]
  }
  return [unescapeNmcli(text), ""]
}

function nmcliFields(line) {
  var fields = []
  var rest = String(line || "")
  while (true) {
    var cut = -1
    for (var i = 0; i < rest.length; i++) {
      if (rest[i] === "\\") { i++; continue }
      if (rest[i] === ":") { cut = i; break }
    }
    if (cut < 0) {
      fields.push(unescapeNmcli(rest))
      return fields
    }
    fields.push(unescapeNmcli(rest.substring(0, cut)))
    rest = rest.substring(cut + 1)
  }
}

function unescapeNmcli(value) {
  return String(value || "").replace(/\\(.)/g, "$1")
}

function isVolatileConnection(filename) {
  return String(filename || "").indexOf("/run/") === 0
}

function parseNmcliConnections(raw) {
  var connections = []
  var lines = String(raw || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i]
    if (line.trim() === "") continue
    var fields = []
    var rest = line
    for (var f = 0; f < 4; f++) {
      var pair = splitNmcliLine(rest)
      fields.push(pair[0])
      rest = pair[1]
    }
    fields.push(unescapeNmcli(rest))
    if (fields[2] !== "vpn" && fields[2] !== "wireguard") continue
    if (isVolatileConnection(fields[4])) continue
    connections.push({
      name: fields[0],
      uuid: fields[1],
      kind: fields[2] === "wireguard" ? "wireguard" : "vpn",
      active: fields[3] === "yes"
    })
  }
  return connections
}

function parseNmcliVpnDetails(raw) {
  var details = {}
  var current = null
  var lines = String(raw || "").split("\n")

  function flush() {
    if (current && current.uuid !== "") details[current.uuid] = current
    current = null
  }

  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].trim()
    if (line === "") {
      flush()
      continue
    }
    var pair = splitNmcliLine(line)
    if (!current) current = { uuid: "", serviceType: "", hasUsername: false, gateway: "" }
    if (pair[0] === "connection.uuid") current.uuid = pair[1]
    else if (pair[0] === "vpn.service-type") current.serviceType = pair[1]
    else if (pair[0] === "vpn.data") {
      current.hasUsername = hasVpnUsername(pair[1])
      current.gateway = vpnDataValue(pair[1], "gateway") || vpnDataValue(pair[1], "IPSec gateway")
    }
  }
  flush()
  return details
}

function vpnDataValue(data, wanted) {
  var entries = String(data || "").split(",")
  for (var i = 0; i < entries.length; i++) {
    var entry = entries[i]
    var eq = entry.indexOf("=")
    if (eq === -1) continue
    if (entry.substring(0, eq).trim() !== wanted) continue
    return entry.substring(eq + 1).trim()
  }
  return ""
}

function hasVpnUsername(data) {
  var entries = String(data || "").split(",")
  for (var i = 0; i < entries.length; i++) {
    var entry = entries[i].trim()
    var eq = entry.indexOf("=")
    if (eq === -1) continue
    var key = entry.substring(0, eq).trim().toLowerCase()
    if (key !== "username" && key !== "xauth username") continue
    if (entry.substring(eq + 1).trim() !== "") return true
  }
  return false
}

function isOpenVpnService(serviceType) {
  return String(serviceType || "").toLowerCase().indexOf("openvpn") !== -1
}

function isOpenConnectService(serviceType) {
  return String(serviceType || "").toLowerCase().indexOf("openconnect") !== -1
}

function isVpncService(serviceType) {
  return String(serviceType || "").toLowerCase().indexOf("networkmanager.vpnc") !== -1
}

function isWireGuard(profile) {
  return profile && profile.kind === "wireguard"
}

function isOpenConnect(profile) {
  return profile && profile.kind === "openconnect"
}

function isVpnc(profile) {
  return profile && profile.kind === "vpnc"
}

function needsUsername(profile) {
  return !isWireGuard(profile) && !isOpenConnect(profile)
}

function nmKindLabel(profile) {
  if (isWireGuard(profile)) return "WireGuard"
  if (isOpenConnect(profile)) return "OpenConnect"
  if (isVpnc(profile)) return "VPNC"
  return "OpenVPN"
}

function mergeVpnDetails(connections, details) {
  var usable = []
  for (var i = 0; i < (connections || []).length; i++) {
    var candidate = connections[i]
    if (candidate.kind === "wireguard") {
      usable.push(candidate)
      continue
    }
    var detail = details && details[candidate.uuid]
    if (!detail) continue
    if (isOpenConnectService(detail.serviceType)) candidate.kind = "openconnect"
    else if (isVpncService(detail.serviceType)) candidate.kind = "vpnc"
    else if (!isOpenVpnService(detail.serviceType)) continue
    candidate.hasUsername = detail.hasUsername
    candidate.gateway = detail.gateway
    usable.push(candidate)
  }
  return usable
}

function nmTargets(profiles) {
  var targets = []
  for (var i = 0; i < (profiles || []).length; i++) {
    var profile = profiles[i]
    var glyph = GLYPH_LOCK
    if (isWireGuard(profile)) glyph = GLYPH_SHIELD
    else if (isOpenConnect(profile) || isVpnc(profile)) glyph = GLYPH_SHIELD_LOCK
    targets.push({
      key: "profile:" + profile.uuid,
      label: profile.name,
      detail: profile.active
        ? "Connected"
        : (!needsUsername(profile) || profile.hasUsername
          ? nmKindLabel(profile) + " profile"
          : "No username set"),
      glyph: glyph,
      args: ["connection", "up", "uuid", profile.uuid],
      uuid: profile.uuid,
      kind: profile.kind,
      hasUsername: profile.hasUsername,
      gateway: profile.gateway || "",
      active: !!profile.active
    })
  }
  return targets
}

function nmSummary(profiles) {
  for (var i = 0; i < (profiles || []).length; i++) {
    if (profiles[i].active) return profiles[i].name
  }
  return (profiles || []).length === 0 ? "No profiles" : "Not connected"
}

function activeNmProfile(profiles) {
  for (var i = 0; i < (profiles || []).length; i++) {
    if (profiles[i].active) return profiles[i]
  }
  return null
}

function vpnRunnable(profile, tools) {
  var t = tools || {}
  if (profile.kind === "wireguard") return true   // NetworkManager's own WireGuard: no `wg` tool needed
  if (profile.kind === "openconnect") return !!t.openconnect
  if (profile.kind === "vpnc") return !!t.vpnc
  return !!t.openvpn
}

function filterRunnableProfiles(profiles, tools) {
  var out = []
  for (var i = 0; i < (profiles || []).length; i++) {
    if (vpnRunnable(profiles[i], tools)) out.push(profiles[i])
  }
  return out
}

function parseExternalTunnels(raw, profileNames) {
  var names = profileNames || {}
  var tunnels = []
  var lines = String(raw || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    if (!lines[i]) continue
    var p = nmcliFields(lines[i])
    var type = p[1] || ""
    var state = p[2] || ""
    var conn = p.slice(3).join(":")
    if (type !== "tun" && type !== "vpn" && type !== "wireguard") continue
    if (state.indexOf("connected") !== 0) continue
    if (names[conn]) continue
    tunnels.push({ device: p[0] || "", type: type, connection: conn })
  }
  return tunnels
}

function formatRate(bps) {
  var n = Number(bps)
  if (n !== n || n < 0) n = 0
  if (n < 1024) return Math.round(n) + " B/s"
  if (n < 1048576) return (n / 1024).toFixed(1) + " KB/s"
  return (n / 1048576).toFixed(1) + " MB/s"
}

// Data used on a metered link, in a data plan's decimal units: "0 MB", "850 MB", "1.2 GB".
function formatData(bytes) {
  var n = Number(bytes)
  if (n !== n || n < 0) n = 0
  return n < 999.5e6 ? Math.round(n / 1e6) + " MB" : (n / 1e9).toFixed(1) + " GB"
}

// Chip pixel width for Tx/Rx: sized to the longest rate label so the stats
// row does not reflow as throughput changes. Independent of the current bps.
var RATE_CHIP_CHARS = 12

function rateChipWidth(labelPx) {
  var px = Math.max(8, Number(labelPx) || 10)
  return Math.round(20 + 12 + 6 + RATE_CHIP_CHARS * px * 0.68)
}

function wifiRadioStatus(enabled, ssid) {
  if (!enabled) return "Off"
  if (ssid) return "Connected"
  return "Not connected"
}

// nmcli SECURITY, in words. 802.1X is the campus sign-in.
function wifiSecurityLabel(sec) {
  var s = String(sec || "").trim()
  if (s === "" || s === "--") return "Open"
  if (s === "OWE" || s === "OWE-TM") return "Enhanced Open"  // -TM: the open half of a transition pair
  var eap = s.indexOf("802.1X") !== -1
  var name = s.indexOf("WPA3") !== -1 ? "WPA3"
    : s.indexOf("WPA2") !== -1 ? "WPA2"
    : s.indexOf("WPA") !== -1 ? "WPA"
    : s.indexOf("WEP") !== -1 ? "WEP"
    : s.slice(0, 24)
  return eap ? name + " · 802.1X" : name
}

// Home password, campus sign-in, or a network anyone can join. Read from nmcli SECURITY only.
function wifiPlaceKind(sec) {
  var label = wifiSecurityLabel(sec)
  if (label.indexOf("802.1X") !== -1) return "signin"
  if (label === "Open" || label === "WEP" || label === "Enhanced Open") return "public"
  return "private"
}

function wifiPlaceWord(sec) {
  var kind = wifiPlaceKind(sec)
  return kind === "signin" ? "Sign-in" : kind === "public" ? "Public" : "Private"
}

// Shown only when the connected network is not a password lock. Empty at home.
function wifiPlaceNote(sec) {
  var label = wifiSecurityLabel(sec)
  if (label === "WEP") return "WEP is an old lock. Treat this network like a public one."
  if (label === "Open") return "Open network. Anyone nearby can read what is not encrypted on its own."
  if (label === "Enhanced Open") return "Enhanced Open. Anyone can join. The air is encrypted against people just listening."
  if (label.indexOf("802.1X") !== -1) return "Sign-in network. Whoever runs it can see traffic that is not encrypted on its own."
  return ""
}

// "Connected · Private · WPA3 · 5 GHz", "Saved · Sign-in · WPA2 · 802.1X", "Public · Open · 2.4 GHz".
function wifiRowDetail(net, connecting) {
  if (connecting) return "Connecting…"
  var parts = []
  if (net && net.active) parts.push("Connected")
  else if (net && net.known) parts.push("Saved")
  parts.push(wifiPlaceWord(net && net.sec))
  parts.push(wifiSecurityLabel(net && net.sec))
  if (net && net.band) parts.push(net.band)
  return parts.join(" · ")
}

// Wi-Fi list order (omarchy quattro "held order"): connected, then known, then the rows already shown keep their order;
// new rows follow them by signal. A plain signal sort swapped rows on every ~6 s scan while the pointer aimed at one.
// `max` rows are picked first (connected, known, signal): cut after the held order, 20 rows on screen kept every new
// network out, whatever its signal.
function wifiOrder(rows, prev, max) {
  var at = Object.create(null)
  for (var i = 0; prev && i < prev.length; i++) at[prev[i].ssid] = i
  function held(n) { return n.ssid in at ? at[n.ssid] : Infinity }
  function rank(a, b) {
    if (a.active !== b.active) return a.active ? -1 : 1
    if (a.known !== b.known) return a.known ? -1 : 1
    return 0
  }
  return rows.slice().sort(function(a, b) { return rank(a, b) || (b.signal - a.signal) }).slice(0, max || rows.length)
    .sort(function(a, b) { return rank(a, b) || (held(a) - held(b)) || (b.signal - a.signal) })
}

// "Other networks" caption on the first never-joined row (rows are copied: the list compares old and new by JSON).
function wifiSections(list) {
  return list.map(function(n, i) {
    var prev = list[i - 1]
    var sec = !(n.active || n.known) && (i === 0 || prev.active || prev.known) ? "Other networks" : ""
    return Object.assign({}, n, { section: sec })
  })
}

// List rows: the connected network, one "Known networks" row standing for every other known / saved profile (folded
// by default: the list does not show where you have been; `open` unfolds it), then the networks nearby never joined.
function wifiListRows(nets, saved, open) {
  var active = [], known = [], other = []
  for (var i = 0; i < nets.length; i++) (nets[i].active ? active : nets[i].known ? known : other).push(nets[i])
  known = known.concat(saved)
  // The fold row carries a scan row's fields (the hidden row template still binds them).
  var head = known.length ? [{ ssid: "\u0001known", header: true, count: known.length, open: !!open, signal: 0, known: false, sec: "" }] : []
  return active.concat(head, open ? known : [], other)
}

// asahi-speedtest --live lines → numbers for the dials (null = not measured yet): "12 ms · measuring download…",
// "↓ 245 Mbit/s · 12 ms · measuring upload…", "↓ 245 Mbit/s  ↑ 38 Mbit/s  12 ms".
function parseSpeedLine(line) {
  var s = String(line || "")
  function num(re) { var m = s.match(re); return m ? Number(m[1]) : null }
  return { down: num(/↓ (\d+) Mbit/), up: num(/↑ (\d+) Mbit/), ping: num(/(\d+) ms/) }
}

// Open and Enhanced Open have no password (asking for one on OWE looped on "wrong password").
// Everything else (WEP, WPA*, 802.1X) asks.
function wifiNeedsPassword(sec) {
  var label = wifiSecurityLabel(sec)
  return label !== "Open" && label !== "Enhanced Open"
}

// A passphrase NetworkManager takes: WPA 8–63 characters or 64 hex digits, WEP 5 / 13 characters or 10 / 26 hex. Checked
// before the connect, so an impossible one never costs an attempt (idea: omarchy-network-wifi validate_secret).
function passphraseOk(sec, pass) {
  var p = String(pass || "")
  if (p === "" || /[\r\n]/.test(p)) return false
  var label = wifiSecurityLabel(sec)
  if (label === "WEP") return p.length === 5 || p.length === 13 || /^([0-9a-fA-F]{10}|[0-9a-fA-F]{26})$/.test(p)
  if (/^WPA/.test(label) && label.indexOf("802.1X") === -1) return (p.length >= 8 && p.length <= 63) || /^[0-9a-fA-F]{64}$/.test(p)
  return true
}

// nmcli's error text → the line to show and whether to ask for a typed passphrase again. Out of range and DHCP say so
// and do not re-prompt; anything else does (a refused key may also end as a timeout or a bare exit: nmcli's --ask agent
// finds stdin at EOF on NM's second secrets request). Idea: omarchy Model.js networkFailureReason.
function connectFailure(text) {
  var t = String(text || "")
  if (/secrets were required|802-1x supplicant|supplicant.*(timed out|took too long)|\.psk:/i.test(t)) return { reprompt: true, message: "Wrong password — try again" }
  if (/no network with ssid|could not be found/i.test(t)) return { reprompt: false, message: "Out of range" }
  if (/ip configuration|dhcp/i.test(t)) return { reprompt: false, message: "No address from the network (DHCP)" }
  if (/timeout|timed out/i.test(t)) return { reprompt: true, message: "No answer in 30 s — check the password" }
  var lines = t.trim().split("\n").filter(function(l) { return l.trim() !== "" })
  var last = (lines[lines.length - 1] || "").replace(/^Error:\s*/, "").replace(/^Connection activation failed:\s*/, "")
  return { reprompt: true, message: last || "Could not connect — check the password" }
}

// ---------- storage: the internal disk as one strip ----------

// lsblk -b -J -o NAME,SIZE,FSTYPE,MOUNTPOINTS → the disk holding "/" as [macOS, system, Linux] segments
// (size-weighted): macOS = its largest APFS partition, Linux = the partition whose tree mounts "/", system = the rest
// folded (iBoot, Recovery, the APFS stub, EFI, /boot: ~1 % here). null without an APFS partition (not a dual boot).
function diskStrip(lsblk) {
  var mountsRoot = function(d) {
    return (d.mountpoints || []).indexOf("/") >= 0 || (d.children || []).some(mountsRoot)
  }
  var disk = ((lsblk && lsblk.blockdevices) || []).filter(mountsRoot)[0]
  if (!disk) return null
  var parts = disk.children || []
  var apfs = parts.filter(function(p) { return p.fstype === "apfs" }).sort(function(a, b) { return b.size - a.size })[0]
  var linux = parts.filter(mountsRoot)[0]
  if (!apfs || !linux) return null
  var rest = parts.reduce(function(s, p) { return p === apfs || p === linux ? s : s + (Number(p.size) || 0) }, 0)
  return [{ kind: "macos", size: Number(apfs.size) }, { kind: "system", size: rest }, { kind: "linux", size: Number(linux.size) }]
}

if (typeof module !== "undefined") {
  module.exports = {
    mirrorSourceName: mirrorSourceName,
    monitorTitle: monitorTitle,
    passphraseOk: passphraseOk,
    connectFailure: connectFailure,
    wifiNeedsPassword: wifiNeedsPassword,
    nodeProps: nodeProps,
    friendlyDeviceLabel: friendlyDeviceLabel,
    nodeLabel: nodeLabel,
    isHeadphones: isHeadphones,
    sinkGlyph: sinkGlyph,
    sourceGlyph: sourceGlyph,
    rawStreamLabel: rawStreamLabel,
    isPlaybackStream: isPlaybackStream,
    isAudioSource: isAudioSource,
    isDspStream: isDspStream,
    streamInfo: streamInfo,
    isRawMicArray: isRawMicArray,
    audioNodeKey: audioNodeKey,
    matchNodeByName: matchNodeByName,
    resolveDefaultNode: resolveDefaultNode,
    sameAudioNodes: sameAudioNodes,
    adoptAudioNodes: adoptAudioNodes,
    clampBrightness: clampBrightness,
    cleanScale: cleanScale,
    formatScale: formatScale,
    logicalSize: logicalSize,
    abutPosition: abutPosition,
    monitorLayoutKey: monitorLayoutKey,
    SCALE_PRESETS: SCALE_PRESETS,
    scalePresetsFor: scalePresetsFor,
    matchingScaleIndex: matchingScaleIndex,
    availableScales: availableScales,
    monitorModeString: monitorModeString,
    monitorPositionString: monitorPositionString,
    rememberEnabledMonitor: rememberEnabledMonitor,
    enableMonitorFields: enableMonitorFields,
    enabledMonitors: enabledMonitors,
    isMirroring: isMirroring,
    mirrorSource: mirrorSource,
    mirrorTargets: mirrorTargets,
    alignAlong: alignAlong,
    dropPosition: dropPosition,
    parseModeString: parseModeString,
    resolutionOptions: resolutionOptions,
    refreshOptions: refreshOptions,
    formatRefresh: formatRefresh,
    sameRefresh: sameRefresh,
    brightnessName: brightnessName,
    cloneMap: cloneMap,
    pendingAction: pendingAction,
    withPendingAction: withPendingAction,
    settledPendingActions: settledPendingActions,
    formatHeaderFreq: formatHeaderFreq,
    ssidBands: ssidBands,
    holdBands: holdBands,
    showBandControl: showBandControl,
    nextBand: nextBand,
    parsePublicIp: parsePublicIp,
    splitNmcliLine: splitNmcliLine,
    nmcliFields: nmcliFields,
    unescapeNmcli: unescapeNmcli,
    isVolatileConnection: isVolatileConnection,
    parseNmcliConnections: parseNmcliConnections,
    parseNmcliVpnDetails: parseNmcliVpnDetails,
    vpnDataValue: vpnDataValue,
    hasVpnUsername: hasVpnUsername,
    isOpenVpnService: isOpenVpnService,
    isOpenConnectService: isOpenConnectService,
    isVpncService: isVpncService,
    needsUsername: needsUsername,
    nmKindLabel: nmKindLabel,
    mergeVpnDetails: mergeVpnDetails,
    nmTargets: nmTargets,
    nmSummary: nmSummary,
    activeNmProfile: activeNmProfile,
    filterRunnableProfiles: filterRunnableProfiles,
    parseExternalTunnels: parseExternalTunnels,
    GLYPH_LOCK: GLYPH_LOCK,
    GLYPH_SHIELD: GLYPH_SHIELD,
    GLYPH_SHIELD_LOCK: GLYPH_SHIELD_LOCK,
    formatRate: formatRate,
    formatData: formatData,
    RATE_CHIP_CHARS: RATE_CHIP_CHARS,
    rateChipWidth: rateChipWidth,
    wifiRadioStatus: wifiRadioStatus,
    wifiSecurityLabel: wifiSecurityLabel,
    wifiPlaceKind: wifiPlaceKind,
    wifiPlaceWord: wifiPlaceWord,
    wifiPlaceNote: wifiPlaceNote,
    wifiRowDetail: wifiRowDetail,
    wifiOrder: wifiOrder,
    parseSpeedLine: parseSpeedLine,
    wifiListRows: wifiListRows,
    wifiSections: wifiSections,
    keyValues: keyValues,
    autoLightMode: autoLightMode,
    autoLightHint: autoLightHint,
    autoLightState: autoLightState,
    diskStrip: diskStrip
  }
}
