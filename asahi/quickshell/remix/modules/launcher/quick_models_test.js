// node asahi/quickshell/remix/modules/launcher/quick_models_test.js
const assert = require("assert")
const M = require("./quick_models.js")

// --- audio labels/glyphs ---
assert.strictEqual(M.friendlyDeviceLabel("Built-in Audio Speaker Output"), "Speaker")
assert.strictEqual(M.friendlyDeviceLabel("sof-soundwire Headphones"), "Headphones")
assert.strictEqual(M.friendlyDeviceLabel("Internal Microphones"), "Internal Microphone")

const bound = (props, extra) => Object.assign({ ready: true, properties: props || {} }, extra || {})
assert.strictEqual(M.nodeLabel(bound({ "node.nick": "Speakers Output" })), "Speakers")
assert.strictEqual(M.nodeLabel(bound({}, { description: "MacBook Speaker" })), "MacBook Speaker")
assert.strictEqual(M.nodeLabel(null), "Unknown")

assert.strictEqual(M.sinkGlyph(bound({}, { name: "bluez_output.AA_BB.1" })), "󰂯")
assert.strictEqual(M.sinkGlyph(bound({}, { description: "AirPods Pro" })), "󰋋")
assert.strictEqual(M.sinkGlyph(bound({}, { description: "HDMI Output" })), "󰍹")
assert.strictEqual(M.sinkGlyph(bound({}, { description: "Speaker" })), "󰓃")
assert.strictEqual(M.sourceGlyph(bound({}, { description: "USB Webcam Analog" })), "󰄀")

assert.strictEqual(M.rawStreamLabel(bound({ "application.name": "Firefox" }, { name: "x" })), "Firefox")
assert.strictEqual(M.rawStreamLabel(bound({}, { description: "mpv", name: "y" })), "mpv")

assert.strictEqual(M.isPlaybackStream({ isStream: true, isSink: true }), true)
assert.strictEqual(M.isPlaybackStream({ isStream: true, isSink: false, type: "Stream/Input/Audio" }), false)
assert.strictEqual(M.isPlaybackStream({ isStream: false, isSink: true }), false)

assert.strictEqual(M.isDspStream({ name: "effect_output.j414-convolver", isStream: true }), true)
assert.strictEqual(M.isDspStream({ name: "Firefox", isStream: true }), false)
assert.strictEqual(M.isDspStream({ name: "sgv2.voicing.j414.out", isStream: true }), true)   // speakerguardd-v2

assert.strictEqual(M.isRawMicArray({ name: "sgv2.mic.raw.j414" }), true)
assert.strictEqual(M.isRawMicArray({ name: "sgv2.mic.j414" }), false)

// Mixer rows: Firefox's tab title; Chromium's generic stream named by its one playing player (Apple Music).
const ff = bound({ "application.name": "Firefox", "media.name": "patatman (@Patatman1) / X" }, { name: "Firefox" })
assert.deepStrictEqual(M.streamInfo(ff, []), { name: "Firefox", detail: "patatman (@Patatman1) / X" })
const cr = bound({ "application.name": "Chromium", "media.name": "Playback" }, { name: "Chromium" })
const am = { name: "Apple Music", identity: "Chromium", title: "Teardrop — Massive Attack", playing: true }
assert.deepStrictEqual(M.streamInfo(cr, [am]), { name: "Apple Music", detail: "Teardrop — Massive Attack" })
assert.deepStrictEqual(M.streamInfo(cr, [am, Object.assign({}, am, { name: "Chromium" })]), { name: "Chromium", detail: "" })
assert.deepStrictEqual(M.streamInfo(cr, [Object.assign({}, am, { playing: false })]), { name: "Chromium", detail: "" })

const sinkA = { id: 12, name: "alsa_output.speaker" }
const sinkB = { id: 13, name: "bluez_output.AA" }
const sameSinks = [sinkA, sinkB]
assert.strictEqual(M.audioNodeKey(sinkA), "id:12")
assert.ok(M.sameAudioNodes(sameSinks, [sinkB, sinkA]), "membership ignores order")
assert.strictEqual(M.adoptAudioNodes(sameSinks, [sinkA, sinkB]), sameSinks, "identical refs keep the snapshot")
assert.strictEqual(M.adoptAudioNodes(sameSinks, [sinkB, sinkA]), sameSinks, "reorder keeps the snapshot")
const tick = [sinkA, sinkB] // new array, same refs
assert.strictEqual(M.adoptAudioNodes(sameSinks, tick), sameSinks, "volume-tick array does not replace")
const added = M.adoptAudioNodes(sameSinks, [sinkA, sinkB, { id: 14, name: "hdmi" }])
assert.strictEqual(added.length, 3)
assert.notStrictEqual(added, sameSinks)

// --- monitor scale math ---
assert.strictEqual(M.cleanScale(2, 2560, 1600), "2")
assert.strictEqual(M.cleanScale(1.25, 2560, 1600), "1.25")
// 1.6 => 2560/1.6=1600, 1600/1.6=1000: valid
assert.strictEqual(M.cleanScale(1.6, 2560, 1600), "1.6")
// invalid scale snaps to a divisor-friendly neighbour
const snapped = M.cleanScale(1.3, 2560, 1600)
assert.ok(snapped !== "", "1.3 should snap to something valid")
assert.strictEqual(M.cleanScale(0, 2560, 1600), "")
// nearest divisor, not the next higher: 1.88 → 1.875, 1.5 on the notch
// panel → 4/3 ("1.333"), not 2. Labels keep 3 decimals so 1.875 ≠ 1.88.
assert.strictEqual(M.cleanScale(1.88, 3840, 2160), "1.875")
assert.strictEqual(M.cleanScale(1.875, 3840, 2160), "1.875")
assert.strictEqual(M.cleanScale(1.5, 3024, 1964), "1.333")
assert.strictEqual(M.formatScale(1.3333334), "1.333")
assert.strictEqual(M.formatScale(1.875), "1.875")
assert.strictEqual(M.formatScale(2), "2")

const gapHdmi = { name: "HDMI-A-1", width: 3840, height: 2160, scale: 1.875, x: -2560, y: -360 }
const gapEdp = { name: "eDP-1", width: 3024, height: 1964, scale: 1.333334, x: 0, y: 0 }
assert.strictEqual(
  M.abutPosition(gapHdmi, 2048, 1152, [gapHdmi, gapEdp]),
  "-2048x-360",
  "scale change keeps HDMI's right edge on eDP-1"
)
assert.strictEqual(
  M.abutPosition(gapEdp, 2268, 1473, [gapHdmi, gapEdp]),
  "0x0",
  "abut leaves the origin output at 0x0"
)
const dell = { name: "HDMI-A-1", width: 2560, height: 1440, scale: 1.25, x: 0, y: -1252 }
assert.strictEqual(
  M.abutPosition(dell, 2048, 1152, [gapEdp, dell]),
  "0x-1152",
  "Dell above eDP-1 uses its own logical height"
)

assert.deepStrictEqual(
  M.scalePresetsFor({ description: "LG Electronics LG ULTRAFINE SN0002", width: 3840, height: 2160 }),
  M.SCALE_PRESETS
)
assert.deepStrictEqual(
  M.scalePresetsFor({ description: "Dell Inc. DELL P2723DE SN0001", width: 2560, height: 1440 }),
  M.SCALE_PRESETS
)
assert.ok(M.SCALE_PRESETS.indexOf("1.33") !== -1)
assert.ok(M.SCALE_PRESETS.indexOf("1.875") !== -1)
assert.strictEqual(M.monitorLayoutKey({ name: "HDMI-A-1", description: "LG Electronics LG ULTRAFINE" }), "lg-ultrafine")
assert.strictEqual(M.monitorLayoutKey({ name: "HDMI-A-1", description: "Dell Inc. DELL P2723DE SN0001" }), "dell-p2723de")

const edpScales = M.availableScales(M.scalePresetsFor({ name: "eDP-1", width: 3024, height: 1964, scale: 1.3333334 }), 3024, 1964)
assert.deepStrictEqual(edpScales, ["1", "1.333", "2", "4"])
assert.strictEqual(M.matchingScaleIndex(edpScales, 1.3333334, 3024, 1964), edpScales.indexOf("1.333"))

const lgScales = M.availableScales(M.scalePresetsFor({ width: 3840, height: 2160, scale: 1.875 }), 3840, 2160)
assert.deepStrictEqual(lgScales, ["1", "1.25", "1.333", "1.5", "1.6", "1.875", "2", "3", "4"])
assert.strictEqual(M.matchingScaleIndex(lgScales, 1.875, 3840, 2160), lgScales.indexOf("1.875"))

const dellScales = M.availableScales(M.scalePresetsFor({ width: 2560, height: 1440, scale: 1.25 }), 2560, 1440)
assert.deepStrictEqual(dellScales, ["1", "1.25", "1.333", "1.6", "2", "4"])
assert.ok(dellScales.indexOf("1.875") === -1, "1.875 is not legal on 1440p")
assert.ok(dellScales.indexOf("1.5") === -1, "1.5 snaps too far on 1440p")

const scales = M.availableScales(["1", "1.25", "1.6", "2", "3", "4"], 2560, 1600)
assert.ok(scales.indexOf("1") !== -1 && scales.indexOf("2") !== -1)
assert.strictEqual(M.matchingScaleIndex(scales, "2", 2560, 1600), scales.indexOf("2"))

// --- modes (resolution / refresh) ---
assert.deepStrictEqual(M.parseModeString("2560x1440@59.95Hz"), { width: 2560, height: 1440, refresh: 59.95 })
assert.strictEqual(M.parseModeString("garbage"), null)

const modes = [
  "3024x1890@120.00Hz", "3024x1890@60.00Hz", "3024x1890@59.94Hz",
  "1920x1200@60.00Hz", "1920x1200@50.00Hz", "1280x800@60.00Hz"
]
const resOpts = M.resolutionOptions(modes)
assert.strictEqual(resOpts.length, 2)             // 1280×800: under 1080 lines
assert.strictEqual(resOpts[0].label, "3024\u00d71890")
assert.strictEqual(resOpts[0].best, 120)          // highest refresh per resolution
assert.deepStrictEqual(resOpts[0].refreshes, [120, 60, 59.94])
assert.strictEqual(resOpts[1].width, 1920)
assert.strictEqual(M.resolutionOptions(modes, 1).length, 1)  // limit respected
// The LG's live list: same shape as the preferred mode and ≥ 1080 lines only; the live mode stays whatever it is.
const lg = ["3840x2160@60.00Hz", "3840x2160@30.00Hz", "2560x1440@59.95Hz", "1920x1080@60.00Hz", "1920x1080@59.94Hz",
  "1280x720@60.00Hz", "1024x768@60.00Hz", "800x600@60.00Hz", "640x480@60.00Hz"]
assert.deepStrictEqual(M.resolutionOptions(lg, 6).map(r => r.label), ["3840\u00d72160", "2560\u00d71440", "1920\u00d71080"])
assert.deepStrictEqual(M.resolutionOptions(lg, 6, { width: 1024, height: 768 }).map(r => r.width), [3840, 2560, 1920, 1024])
const fiveK = ["5120x2880@60", "4096x2304@60", "3840x2160@60", "3200x1800@60", "2560x1440@60", "2304x1296@60",
  "2048x1152@60", "1920x1080@60", "1920x1200@60"]
assert.deepStrictEqual(M.resolutionOptions(fiveK, 6, { width: 1920, height: 1080 }).map(r => r.width),
  [5120, 4096, 3840, 3200, 2560, 1920])   // the live mode keeps the last slot past the limit
assert.deepStrictEqual(M.resolutionOptions(fiveK, 6, { width: 1920, height: 1200 }).map(r => r.label).pop(), "1920\u00d71200")
assert.strictEqual(M.resolutionOptions(fiveK, 6).length, 6)
assert.strictEqual(M.resolutionOptions(fiveK, 6, { width: 3840, height: 2160 })[5].width, 2304)   // live already in

assert.deepStrictEqual(M.refreshOptions(modes, 3024, 1890), [120, 60, 59.94])
assert.deepStrictEqual(M.refreshOptions(modes, 1280, 800), [60])
assert.deepStrictEqual(M.refreshOptions(modes, 999, 999), [])

assert.strictEqual(M.formatRefresh(120), "120 Hz")
assert.strictEqual(M.formatRefresh(59.95), "59.95 Hz")
assert.strictEqual(M.formatRefresh(59.951), "59.95 Hz")
assert.strictEqual(M.sameRefresh(59.951, 59.95), true)   // hyprctl precision vs mode string
assert.strictEqual(M.sameRefresh(60, 59.94), false)

// --- drop snapping (omarchy dropDisplay), logical px ---
assert.strictEqual(M.alignAlong(100, 500, 0, 1000, 8), 100)
assert.strictEqual(M.alignAlong(245, 500, 0, 1000, 8), 250, "centre")
assert.strictEqual(M.alignAlong(-3, 500, 0, 1000, 8), 0, "start")
assert.strictEqual(M.alignAlong(2000, 500, 0, 1000, 8), 999, "at least 1 px shared")
const edpBox = { x: 0, y: 0, w: 1512, h: 982 }
const dp = (x, y) => ({ x: x, y: y, w: 2560, h: 1440 })
assert.deepStrictEqual(M.dropPosition(dp(-494, 990), [edpBox], 80), { x: -524, y: 982 }, "below eDP-1, centred")
assert.deepStrictEqual(M.dropPosition(dp(1530, 40), [edpBox], 80), { x: 1512, y: 0 }, "right, top edges flush")
assert.deepStrictEqual(M.dropPosition(dp(1530, 1000), [edpBox], 8), { x: 1512, y: 981 }, "corner: nearest side, 1 px shared")
assert.deepStrictEqual(M.dropPosition(dp(-2600, -1300), [edpBox], 8), { x: -2560, y: -1300 }, "left, no stop in reach: y kept")
const below = { x: -524, y: 982, w: 2560, h: 1440 }
assert.deepStrictEqual(M.dropPosition({ x: -200, y: 1000, w: 1920, h: 1080 }, [edpBox, below], 8),
  { x: -204, y: 2422 }, "below eDP-1 is taken (left / right overlap it too): under that one, centred")
assert.strictEqual(M.dropPosition(dp(0, 0), [], 8), null, "nothing to snap to: snap back")
assert.strictEqual(M.matchingScaleIndex(scales, "9.99", 2560, 1600), -1)

const remembered = M.rememberEnabledMonitor({}, {
  name: "HDMI-A-1", disabled: false, width: 2560, height: 1440,
  description: "Dell Inc. DELL P2723DE SN0001",
  refreshRate: 59.951, scale: 1.25, x: 0, y: -1252
})
assert.deepStrictEqual(remembered["dell-p2723de"], {
  mode: "2560x1440@59.951", position: "0x-1252", scale: 1.25
})
assert.strictEqual(remembered["HDMI-A-1"], undefined, "HDMI-A-1 is shared; remember by sink id")
const rememberedLg = M.rememberEnabledMonitor(remembered, {
  name: "HDMI-A-1", disabled: false, width: 3840, height: 2160,
  description: "LG Electronics LG ULTRAFINE SN0002",
  refreshRate: 60, scale: 1.875, x: -2048, y: -360
})
assert.deepStrictEqual(rememberedLg["dell-p2723de"], remembered["dell-p2723de"], "LG must not clobber Dell")
assert.deepStrictEqual(rememberedLg["lg-ultrafine"], {
  mode: "3840x2160@60.000", position: "-2048x-360", scale: 1.875
})
assert.deepStrictEqual(
  M.rememberEnabledMonitor(remembered, { name: "HDMI-A-1", disabled: true, width: 0, height: 0 }),
  remembered,
  "disabled probe must not wipe last-known geometry"
)
const enable = M.enableMonitorFields({
  name: "HDMI-A-1", disabled: true, width: 0, height: 0, x: 0, y: 0,
  description: "Dell Inc. DELL P2723DE SN0001"
}, rememberedLg)
assert.strictEqual(enable.mode, "2560x1440@59.951")
assert.strictEqual(enable.position, "0x-1252")
assert.strictEqual(enable.scale, 1.25)
const enableLg = M.enableMonitorFields({
  name: "HDMI-A-1", disabled: true, width: 0, height: 0,
  description: "LG Electronics LG ULTRAFINE SN0002"
}, rememberedLg)
assert.strictEqual(enableLg.position, "-2048x-360")
assert.strictEqual(enableLg.scale, 1.875)
assert.strictEqual(M.enableMonitorFields({ name: "eDP-1", width: 3024, height: 1890, refreshRate: 120, scale: 1.5, x: 0, y: 0 }, {}).mode, "3024x1890@120.000")
const staleEnable = M.enableMonitorFields({
  name: "HDMI-A-1", disabled: true, width: 3840, height: 2160, refreshRate: 60,
  description: "LG Electronics LG ULTRAFINE SN0002",
  availableModes: ["2560x1440@59.95Hz", "1920x1080@60.00Hz"],
  x: -2048, y: -360, scale: 1.875
}, rememberedLg)
assert.strictEqual(staleEnable.mode, "preferred", "missing 4K becomes preferred, not a guessed mode")

// --- mirror source / targets (disabled outputs are not candidates) ---
const edp = { name: "eDP-1", disabled: false, focused: true, mirrorOf: "none" }
const hdmi = { name: "HDMI-A-1", disabled: false, focused: false, mirrorOf: "none" }
assert.strictEqual(M.mirrorSource([edp, hdmi]).name, "eDP-1")
assert.deepStrictEqual(M.mirrorTargets([edp, hdmi], edp).map(m => m.name), ["HDMI-A-1"])
assert.strictEqual(
  M.mirrorSource([Object.assign({}, edp, { disabled: true }), hdmi]).name, "HDMI-A-1",
  "clamshell: never mirror onto a disabled eDP-1"
)
assert.deepStrictEqual(M.mirrorTargets([edp], edp), [], "single display has no target")
assert.deepStrictEqual(
  M.mirrorTargets([edp, Object.assign({}, hdmi, { mirrorOf: "eDP-1" })], edp), [],
  "already mirroring this source"
)
assert.strictEqual(M.enabledMonitors([edp, Object.assign({}, hdmi, { disabled: true })]).length, 1)
assert.strictEqual(M.isMirroring({ mirrorOf: "none" }), false)
assert.strictEqual(M.isMirroring({ mirrorOf: "eDP-1" }), true)

assert.strictEqual(M.clampBrightness(150), 100)
assert.strictEqual(M.clampBrightness(-5), 4)
assert.strictEqual(M.clampBrightness("42"), 42)
assert.strictEqual(M.brightnessName(100), "Sun blast")
assert.strictEqual(M.brightnessName(5), "Night owl")
assert.strictEqual(M.autoLightMode(""), "balanced")
assert.strictEqual(M.autoLightMode("[General]\nEnabled=false\nProfile=brighter"), "off")
assert.strictEqual(M.autoLightMode("[General]\nProfile=dimmer   # quieter"), "dimmer")
assert.strictEqual(M.autoLightHint(M.keyValues("state=holding\nlux=522.9"), "balanced"), "523 lx room light")
assert.strictEqual(M.autoLightState(M.keyValues("state=holding\nlux=522.9"), "balanced"), "Holding your level")
assert.strictEqual(M.autoLightState(M.keyValues("state=following"), "off"), "")
assert.strictEqual(M.autoLightHint(M.keyValues("state=waiting\nlux=nan"), "balanced"), "", "no reading yet")
assert.strictEqual(M.autoLightState(M.keyValues("state=waiting"), "balanced"), "Waiting for the display")
assert.strictEqual(M.autoLightHint({}, "balanced"), "")

// --- bluetooth pending actions ---
let acts = M.withPendingAction({}, "AA:BB", "connecting")
assert.strictEqual(M.pendingAction(acts, "AA:BB"), "connecting")
assert.strictEqual(M.pendingAction(acts, "CC:DD"), "")

// connecting settles once the device reports connected
let settled = M.settledPendingActions(acts, [{ address: "AA:BB", connected: true, paired: true }])
assert.ok(settled && !settled["AA:BB"])
// not settled while still disconnected
assert.strictEqual(M.settledPendingActions(acts, [{ address: "AA:BB", connected: false, paired: true }]), null)
// forgetting settles when the device vanishes or loses pairing
acts = M.withPendingAction({}, "AA:BB", "forgetting")
settled = M.settledPendingActions(acts, [])
assert.ok(settled && !settled["AA:BB"])
settled = M.settledPendingActions(acts, [{ address: "AA:BB", connected: false, paired: false }])
assert.ok(settled && !settled["AA:BB"])
assert.strictEqual(M.settledPendingActions(acts, [{ address: "AA:BB", paired: true }]), null)

// --- network freq ---
assert.strictEqual(M.formatHeaderFreq("2437"), "2.4 GHz")
assert.strictEqual(M.formatHeaderFreq("5180"), "5 GHz")
assert.strictEqual(M.formatHeaderFreq("6115"), "6 GHz")
assert.strictEqual(M.formatHeaderFreq(""), "")
assert.deepStrictEqual(M.ssidBands([
  ["*", "eduroam", "70", "WPA2", "5180 MHz"],
  ["", "eduroam", "40", "WPA2", "2437 MHz"],
  ["", "cafe", "80", "WPA2", "2412 MHz"],
], "eduroam"), ["5 GHz", "2.4 GHz"])
assert.deepStrictEqual(M.ssidBands([
  ["*", "home", "70", "WPA2", "5180"],
  ["", "home", "60", "WPA2", "5200"],
], "home"), ["5 GHz"])
assert.deepStrictEqual(M.ssidBands([["", "home", "1", "", "6115"]], ""), [])
assert.deepStrictEqual(M.ssidBands([
  ["*", "lab", "50", "WPA3", "6115"],
  ["", "lab", "40", "WPA3", "5180 MHz"],
], "lab"), ["6 GHz", "5 GHz"])
assert.deepStrictEqual(M.holdBands(["5 GHz", "2.4 GHz"], ["5 GHz"]), ["5 GHz", "2.4 GHz"])
assert.deepStrictEqual(M.holdBands(["5 GHz"], ["5 GHz", "2.4 GHz"]), ["5 GHz", "2.4 GHz"])
assert.deepStrictEqual(M.holdBands([], []), [])
assert.deepStrictEqual(["auto", "5", "2.4"].map(b => M.nextBand(b, ["2.4 GHz", "5 GHz"])), ["5", "2.4", "auto"])
assert.deepStrictEqual(["auto", "5", "2.4"].map(b => M.nextBand(b, ["6 GHz", "5 GHz"])), ["5", "auto", "auto"])   // no 2.4 GHz: straight back
assert.deepStrictEqual(["", "5"].map(b => M.nextBand(b, [])), ["auto", "auto"])
assert.strictEqual(M.showBandControl("auto", ["5 GHz"], false), false)
assert.strictEqual(M.showBandControl("auto", ["5 GHz", "2.4 GHz"], false), true)
assert.strictEqual(M.showBandControl("5", ["5 GHz"], false), true)
assert.strictEqual(M.showBandControl("2.4", [], false), true)
assert.strictEqual(M.showBandControl("auto", ["5 GHz"], true), true)
assert.strictEqual(M.showBandControl("", ["6 GHz", "5 GHz"], false), true)
assert.strictEqual(M.showBandControl("", ["5 GHz"], false), false)

// --- metered data used: a data plan's decimal units ---
assert.strictEqual(M.formatData(0), "0 MB")
assert.strictEqual(M.formatData(-5), "0 MB")
assert.strictEqual(M.formatData(849.6e6), "850 MB")
assert.strictEqual(M.formatData(999.6e6), "1.0 GB")   // never "1000 MB"
assert.strictEqual(M.formatData(1.24e9), "1.2 GB")
assert.strictEqual(M.formatData(23.45e9), "23.4 GB")

// --- public IP ---
assert.strictEqual(M.parsePublicIp("1.2.3.4\n"), "1.2.3.4")
assert.strictEqual(M.parsePublicIp("256.0.0.1"), "")
assert.strictEqual(M.parsePublicIp("<html>nope</html>"), "")
assert.strictEqual(M.parsePublicIp("2001:db8::1"), "2001:db8::1")

// --- NetworkManager vpn listing (jkoestinger/omarchy-vpn) ---
assert.deepStrictEqual(M.splitNmcliLine("home\\:vpn:uuid-1"), ["home:vpn", "uuid-1"])
assert.deepStrictEqual(
  M.nmcliFields("*:Cafe\\:5G:72:WPA2:5180 MHz"),
  ["*", "Cafe:5G", "72", "WPA2", "5180 MHz"]
)
assert.deepStrictEqual(
  M.nmcliFields("eth0:ethernet:connected:Wired\\:home"),
  ["eth0", "ethernet", "connected", "Wired:home"]
)
assert.deepStrictEqual(M.parseNmcliConnections([
  "Work VPN:uuid-1:vpn:yes:/etc/NetworkManager/system-connections/work.nmconnection",
  "Home WG:uuid-2:wireguard:no:/etc/NetworkManager/system-connections/home.nmconnection",
  "Wired:uuid-3:ethernet:yes:/etc/NetworkManager/system-connections/wired.nmconnection",
  "wg0-mullvad:uuid-9:wireguard:yes:/run/NetworkManager/system-connections/wg0-mullvad.nmconnection",
  ""
].join("\n")), [
  { name: "Work VPN", uuid: "uuid-1", kind: "vpn", active: true },
  { name: "Home WG", uuid: "uuid-2", kind: "wireguard", active: false }
])
assert.deepStrictEqual(M.parseNmcliConnections("Work VPN:uuid-1:vpn:yes"), [
  { name: "Work VPN", uuid: "uuid-1", kind: "vpn", active: true }
])

const ocDetails = M.parseNmcliVpnDetails([
  "connection.uuid:uuid-oc",
  "vpn.service-type:org.freedesktop.NetworkManager.openconnect",
  "vpn.data:authtype = password, cookie-flags = 2, gateway = any1.rz.tuhh.de, gateway-flags = 2, protocol = anyconnect",
  ""
].join("\n"))
assert.strictEqual(M.isOpenConnectService(ocDetails["uuid-oc"].serviceType), true)
assert.strictEqual(ocDetails["uuid-oc"].gateway, "any1.rz.tuhh.de")
assert.strictEqual(M.vpnDataValue("gateway-flags = 2, gateway = vpn.example.com", "gateway"), "vpn.example.com")
assert.strictEqual(M.isOpenVpnService("org.freedesktop.NetworkManager.openconnect"), false)
assert.strictEqual(M.hasVpnUsername("username = alice"), true)
assert.strictEqual(M.hasVpnUsername("username = "), false)

const merged = M.mergeVpnDetails(
  [{ name: "TUHH-VPN", uuid: "uuid-oc", kind: "vpn", active: false }],
  ocDetails
)
assert.strictEqual(merged[0].kind, "openconnect")
assert.strictEqual(merged[0].gateway, "any1.rz.tuhh.de")

const ocTargets = M.nmTargets([
  { name: "TUHH-VPN", uuid: "uuid-oc", kind: "openconnect", active: false, gateway: "any1.rz.tuhh.de" },
  { name: "Home", uuid: "uuid-wg", kind: "wireguard", active: false }
])
assert.strictEqual(ocTargets[0].detail, "OpenConnect profile")
assert.strictEqual(ocTargets[0].glyph, M.GLYPH_SHIELD_LOCK)
assert.strictEqual(ocTargets[0].gateway, "any1.rz.tuhh.de")
assert.deepStrictEqual(ocTargets[1].args, ["connection", "up", "uuid", "uuid-wg"])

const ovpn = M.nmTargets([
  { name: "Work", uuid: "uuid-1", kind: "vpn", active: false, hasUsername: false }
])
assert.strictEqual(ovpn[0].detail, "No username set")
assert.strictEqual(M.nmSummary([]), "No profiles")
assert.strictEqual(M.nmSummary([{ name: "Work", active: false }]), "Not connected")
assert.strictEqual(M.nmSummary([{ name: "TUHH-VPN", active: true }]), "TUHH-VPN")

assert.deepStrictEqual(M.filterRunnableProfiles(
  [{ kind: "openconnect" }, { kind: "wireguard" }, { kind: "vpn" }],
  { openconnect: true, wireguard: false, openvpn: false }
), [{ kind: "openconnect" }, { kind: "wireguard" }])   // NM WireGuard needs no `wg` tool

assert.deepStrictEqual(M.parseExternalTunnels(
  "enu1u4:ethernet:connected:Wired\ntun0:tun:connected (externally):tun0\nwld0:wifi:unavailable:\n",
  { "TUHH-VPN": true }
), [{ device: "tun0", type: "tun", connection: "tun0" }])
assert.deepStrictEqual(M.parseExternalTunnels(
  "tun0:tun:connected:TUHH-VPN\n",
  { "TUHH-VPN": true }
), [])

const earpods = { id: 117, name: "alsa_output.usb-Apple__Inc._EarPods_L3P7YLQGXT-00.analog-stereo" }
const speakers = { id: 80, name: "audio_effect.j414-convolver" }
const phones = { id: 54, name: "alsa_output.platform-sound.HiFi__Headphones__sink" }
const cands = [phones, speakers, earpods]
assert.strictEqual(
  M.matchNodeByName(cands, "alsa_output.usb-Apple__Inc._EarPods_L3P7YLQGXT-00.analog-stereo"),
  earpods,
  "matchNodeByName finds EarPods by pactl name"
)
assert.strictEqual(
  M.resolveDefaultNode(speakers, speakers, cands, "alsa_output.usb-Apple__Inc._EarPods_L3P7YLQGXT-00.analog-stereo"),
  earpods,
  "resolveDefaultNode prefers pactl default over a stale Quickshell speaker sink"
)
assert.strictEqual(
  M.resolveDefaultNode(earpods, speakers, cands, ""),
  earpods,
  "resolveDefaultNode falls back to Quickshell default when no name hint"
)
const mic = { id: 55, name: "alsa_input.platform-sound.HiFi__Headset__source" }
const earMic = { id: 114, name: "alsa_input.usb-Apple__Inc._EarPods_L3P7YLQGXT-00.mono-fallback" }
assert.strictEqual(
  M.resolveDefaultNode(mic, mic, [mic, earMic], "alsa_input.usb-Apple__Inc._EarPods_L3P7YLQGXT-00.mono-fallback"),
  earMic,
  "resolveDefaultNode picks EarPods mic from pactl default source"
)

const mediaQml = require("fs").readFileSync(require("path").join(__dirname, "panes/MediaPane.qml"), "utf8")
assert.ok(mediaQml.indexOf("QuickModels.resolveDefaultNode") !== -1, "Media pane uses shipped resolveDefaultNode")
assert.ok(mediaQml.indexOf("pactl") !== -1 && mediaQml.indexOf("get-default-sink") !== -1, "Media pane polls pactl default sink")

// --- storage strip (lsblk of the MacBook: iBoot, macOS, APFS stub, EFI, /boot, LUKS → btrfs / + /home, Recovery) ---
const mbp = {"blockdevices":[{"name":"nvme0n1","size":1000555581440,"fstype":null,"parttypename":null,"mountpoints":[],"children":[
  {"name":"nvme0n1p1","size":524288000,"fstype":"apfs","parttypename":"Apple Silicon boot","mountpoints":[]},
  {"name":"nvme0n1p2","size":94663512064,"fstype":"apfs","parttypename":"Apple APFS","mountpoints":[]},
  {"name":"nvme0n1p3","size":2499805184,"fstype":"apfs","parttypename":"Apple APFS","mountpoints":[]},
  {"name":"nvme0n1p4","size":524288000,"fstype":"vfat","parttypename":"EFI System","mountpoints":["/boot/efi"]},
  {"name":"nvme0n1p5","size":1073741824,"fstype":"ext4","parttypename":"Linux filesystem","mountpoints":["/boot"]},
  {"name":"nvme0n1p6","size":895901237248,"fstype":"crypto_LUKS","parttypename":"Linux filesystem","mountpoints":[],"children":[
    {"name":"root","size":895884460032,"fstype":"btrfs","parttypename":null,"mountpoints":["/home","/"]}]},
  {"name":"nvme0n1p7","size":5368664064,"fstype":"apfs","parttypename":"Apple Silicon recovery","mountpoints":[]}
]}]}
assert.deepStrictEqual(M.diskStrip(mbp).map((s) => s.kind + " " + Math.round(s.size / 1e9)), ["macos 95", "system 10", "linux 896"])
const plain = { blockdevices: [{ name: "sda", size: 5e11, children: [{ name: "sda1", size: 5e11, fstype: "btrfs", mountpoints: ["/"] }] }] }
assert.strictEqual(M.diskStrip(plain), null,
  "no APFS: not a dual boot, no strip")
assert.strictEqual(M.diskStrip({ blockdevices: [] }), null)

console.log("quick_models_test: all assertions passed")
