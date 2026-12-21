import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.VectorImage
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import "../../menu" as Menu
import "../../wallpaper" as Wallpaper
import "../../wallpaper/wallpaper_thumbs.js" as WallThumbs
import "../../../"
import "../quick_models.js" as QuickModels

// Monitors pane: layout preview, per-display scale / mode / refresh, brightness, on/off.
// `root` is the LauncherWindow (fontPx, uiFont/uiSans, launcherGeom, quickMode, quickPaneKey, binDir, ...).
Item {
  property var root
  id: quickMonitorsRoot
  anchors.fill: parent
  implicitHeight: monLayout.implicitHeight
  // full port monitors (hypr all-j, list, mirror/extend/external/rescan, status, canvas, procs, guards; exact)
  property var mons: []
  property string monRaw: ""
  property var monSaved: ({})
  property string monStatus: ""

  function luaString(value) { return "\"" + String(value || "").replace(/\\/g, "\\\\").replace(/"/g, "\\\"") + "\"" }
  // Display text only; QuickModels.monitorModeString is the Hyprland mode string.
  function monitorModeLabel(m) {
    if (!m) return ""
    const hz = m.refreshRate ? " · " + Math.round(Number(m.refreshRate) * 100) / 100 + " Hz" : ""
    // Panel size + density for the built-in only: external EDIDs lie about mm (the LG says 700×400 for a 24").
    const pw = Number(m.physicalWidth) || 0, ph = Number(m.physicalHeight) || 0
    const panel = String(m.name || "").indexOf("eDP") === 0 && pw > 0 && ph > 0
      ? " · " + (Math.hypot(pw, ph) / 25.4).toFixed(1) + "″ · " + Math.round((m.width || 0) * 25.4 / pw) + " ppi" : ""
    return (m.width || 0) + "×" + (m.height || 0) + hz + panel
  }
  // Enabled only: `monitors all -j` lists disabled outputs, and picking one as
  // the mirror source (clamshell'd eDP-1) points the live display at nothing.
  function monitorPrimary() {
    return QuickModels.mirrorSource(quickMonitorsRoot.mons) || (quickMonitorsRoot.mons || [])[0] || null
  }
  // Logical footprint: mode / scale, sides swapped for a 90°/270° transform.
  function monitorLogicalWidth(m) { return ((m.transform || 0) % 2 ? (m.height || 1080) : (m.width || 1920)) / Math.max(0.25, m.scale || 1) }
  function monitorLogicalHeight(m) { return ((m.transform || 0) % 2 ? (m.width || 1920) : (m.height || 1080)) / Math.max(0.25, m.scale || 1) }
  readonly property bool anyMirrored: (quickMonitorsRoot.mons || []).some(QuickModels.isMirroring)
  // Nothing but eDP-1 plugged in (`monitors all` lists connected outputs only; FALLBACK is
  // Hyprland's placeholder). Greys out the mode row: Extend's reload would just blink eDP-1.
  readonly property bool builtinOnly: (quickMonitorsRoot.mons || []).length > 0
    && quickMonitorsRoot.mons.every(m => m.name === "eDP-1" || m.name === "FALLBACK")
  // The layout mode the header highlights: mirror, external only (eDP-1 off), extend (2+ outputs).
  readonly property string displayMode: {
    const list = quickMonitorsRoot.mons || []
    if (quickMonitorsRoot.anyMirrored) return "mirror"
    const edp = list.find(m => m && m.name === "eDP-1")
    if (edp && edp.disabled && quickMonitorsRoot.enabledMonCount > 0) return "external"
    return quickMonitorsRoot.enabledMonCount > 1 ? "extend" : ""
  }

  // Mirror carries the mirror field and nothing else. A mode here forces a DCP
  // modeset (see asahi-hdmi: an HDMI modeset at the wrong moment freezes the
  // laptop) and a pinned position = "0x0" drops the target on top of the source
  // whenever the mirror does not take ("layout is set up incorrectly").
  // Hyprland owns a mirror's geometry.
  function mirrorMonitors() {
    if (quickMonitorsRoot.blockedByRevert()) return
    const src = QuickModels.mirrorSource(quickMonitorsRoot.mons)
    const targets = QuickModels.mirrorTargets(quickMonitorsRoot.mons, src)
    if (!src || !targets.length) { quickMonitorsRoot.monStatus = "Nothing to mirror"; return }
    const calls = targets.map(m => "hl.monitor({ output = " + quickMonitorsRoot.luaString(m.name)
      + ", mirror = " + quickMonitorsRoot.luaString(src.name) + " })")
    quickMonitorsRoot.keepLauncherOn(src)
    quickMonitorsRoot.applyRevertable(calls.join("\n"), "Mirroring to " + src.name + "…")
  }
  // A mirrored output leaves the layout, so the workspace rules pinned to it
  // (ws 1-5 → the external in monitors.lua) have no display. Reload is the way
  // back: it wipes eval'd rules and its config.reloaded hook re-runs
  // asahi-hdmi sync / monitor-scale apply / clamshell apply.
  // A mode pick / arrange on probation: its undo Lua would run instead of the reload (the mirror stayed).
  function unmirrorMonitors() {
    if (quickMonitorsRoot.revertLua && quickMonitorsRoot.blockedByRevert()) return
    quickMonitorsRoot.revertLayout("Unmirroring…")
  }
  // Extend = back to the configured layout: drop kept HDMI / DP positions first,
  // then reload (config.reloaded runs asahi-hdmi sync, which reads the layout file).
  // External only leaves the clamshell flag (also once kept) and the reload's clamshell apply
  // would turn eDP-1 off again: open it first, unless the lid really is closed (then the flag's
  // inhibitor is what keeps the closed lid from suspending).
  function extendMonitors() {
    const scale = quickMonitorsRoot.revertScale   // a mode pick on probation: its scale must not outlive its mode
    quickMonitorsRoot.keepPositions = ({})
    quickMonitorsRoot.revertClamshell = false
    quickMonitorsRoot.revertLua = ""
    quickMonitorsRoot.disarmRevert()
    quickMonitorsRoot.monStatus = "Reloading monitors…"
    const resets = (quickMonitorsRoot.mons || []).filter(m => /^(HDMI|DP)/.test(m.name))
      .map(m => root.binDir + "/asahi-hdmi reset " + m.name)
    const cs = root.binDir + "/asahi-clamshell"
    const open = ". " + root.binDir + "/lib/common.sh; " + cs + " status && ! lid_closed && " + cs + " open"
    const rescale = scale.length ? [root.binDir + "/asahi-monitor-scale remember " + scale[0] + " " + scale[1]] : []
    Quickshell.execDetached(["bash", "-c", rescale.concat(resets, [open, "hyprctl reload"]).join("; ")])
    monDelay.restart()
  }
  property bool revertClamshell: false
  function externalOnlyMonitors() {
    if (quickMonitorsRoot.blockedByRevert()) return
    const list = quickMonitorsRoot.mons || []
    const edp = list.find(m => m && m.name === "eDP-1")
    const external = QuickModels.enabledMonitors(list).find(m => m.name !== "eDP-1")
    if (!external) { quickMonitorsRoot.monStatus = "No enabled external"; return }
    if (!edp || edp.disabled) { quickMonitorsRoot.monStatus = "Already external only"; return }
    quickMonitorsRoot.keepLauncherOn(external)
    quickMonitorsRoot.monStatus = "External only…"
    quickMonitorsRoot.revertClamshell = true
    Quickshell.execDetached([root.binDir + "/asahi-clamshell", "close"])
    quickMonitorsRoot.revertLeft = 15
    revertTimer.restart()
    monDelay.restart()
  }
  function rescanMonitors() {
    quickMonitorsRoot.monStatus = "Rescanning…"
    if (!monScan.running) monScan.running = true
  }

  // ---- Topology changes: apply, then revert unless kept ----
  // Mirror / external-only / disable can strand the session on an output that
  // no longer takes input, and the pill that undoes it is then unreachable. So
  // every such change is on probation: `Keep` disarms it, silence reverts it.
  // Closing the launcher keeps the pane and its countdown; destroying the pane (tile switch,
  // reopen) reverts at once, never leaving an unconfirmed mirror / eDP-off behind.
  property int revertLeft: 0
  function applyRevertable(lua, status) {
    quickMonitorsRoot.keepPositions = ({})
    quickMonitorsRoot.revertClamshell = false
    quickMonitorsRoot.revertLua = ""
    quickMonitorsRoot.monStatus = status
    Quickshell.execDetached(["hyprctl", "eval", lua])
    quickMonitorsRoot.revertLeft = 15
    revertTimer.restart()
    monDelay.restart()
  }
  // Lua that undoes a position-only change (arrange) or a mode pick; reload would re-modeset HDMI.
  property string revertLua: ""
  property var revertScale: []   // [scale, output] a reverted mode pick remembers again (asahi-monitor-scale)
  function revertLayout(status) {
    quickMonitorsRoot.keepPositions = ({})
    const clamshell = quickMonitorsRoot.revertClamshell
    const lua = quickMonitorsRoot.revertLua
    const scale = quickMonitorsRoot.revertScale
    quickMonitorsRoot.revertClamshell = false
    quickMonitorsRoot.revertLua = ""
    quickMonitorsRoot.disarmRevert()
    quickMonitorsRoot.monStatus = status
    if (scale.length) Quickshell.execDetached([root.binDir + "/asahi-monitor-scale", "remember"].concat(scale))
    if (lua)
      Quickshell.execDetached(["hyprctl", "eval", lua])
    else if (clamshell)
      Quickshell.execDetached([root.binDir + "/asahi-clamshell", "open"])
    else
      Quickshell.execDetached(["hyprctl", "reload"])
    monDelay.restart()
  }
  function disarmRevert() {
    quickMonitorsRoot.revertScale = []
    quickMonitorsRoot.revertLeft = 0
    quickMonitorsRoot.refused = false
    revertTimer.stop()
  }
  // One change on probation at a time: a second one would overwrite the first one's undo.
  property bool refused: false
  function blockedByRevert() {
    if (quickMonitorsRoot.revertLeft > 0) quickMonitorsRoot.refused = true
    return quickMonitorsRoot.revertLeft > 0
  }
  // Arranged positions waiting for Keep; Keep writes them via asahi-hdmi save
  // (~/.local/state/asahi/monitor-layout.json) so replug / reload keep them. A kept mode pick goes there too
  // (`keep`: the live mode, scale and position); eDP-1's lasts until the reload.
  property var keepPositions: ({})
  function keepChange() {
    const kp = quickMonitorsRoot.keepPositions
    for (const n of Object.keys(kp))
      if (/^(HDMI|DP)/.test(n)) Quickshell.execDetached([root.binDir + "/asahi-hdmi", "save", n, kp[n].x + "x" + kp[n].y])
    const picked = quickMonitorsRoot.revertScale[1] || ""
    if (/^(HDMI|DP)/.test(picked)) Quickshell.execDetached([root.binDir + "/asahi-hdmi", "keep", picked])
    quickMonitorsRoot.keepPositions = ({})
    quickMonitorsRoot.revertClamshell = false
    quickMonitorsRoot.revertLua = ""
    quickMonitorsRoot.disarmRevert()
    quickMonitorsRoot.monStatus = picked === "eDP-1" ? "Kept until the next reload" : "Kept"
  }
  // Park the launcher on an output that survives the change, so Keep / Unmirror
  // stay visible and clickable (the panel is pinned to root.launcherScreen).
  function keepLauncherOn(m) {
    const scr = m ? Quickshell.screens.find(s => s.name === m.name) : null
    if (scr) root.launcherScreen = scr
  }
  Component.onCompleted: root.paneSeed("monitors", quickMonitorsRoot)
  Component.onDestruction: {
    root.paneKeep("monitors", quickMonitorsRoot, ["mons", "monRaw", "monSaved", "brightness"])
    if (quickMonitorsRoot.revertLeft > 0) quickMonitorsRoot.revertLayout("Reverted")
  }
  Timer {
    id: revertTimer
    interval: 1000; repeat: true
    onTriggered: {
      quickMonitorsRoot.revertLeft -= 1
      if (quickMonitorsRoot.revertLeft <= 0) quickMonitorsRoot.revertLayout("Reverted")
    }
  }

  // ---- Brightness (omarchy.monitor's slider, via brightnessctl) ----
  // -e2: the keys' and OSD's perceptual % (BRIGHTNESS_EXP in bin/lib/common.sh): 79 of 500 nits reads 40 %, not 16 %.
  property int brightness: -1  // percent; -1 = no controllable backlight
  function setBrightness(pct) {
    quickMonitorsRoot.brightness = QuickModels.clampBrightness(pct)
    if (!brightSet.running) brightSet.start()   // at most every 90 ms while dragging; the last value lands too
  }
  Process {
    id: brightProc
    command: ["bash", "-c", "brightnessctl -e2 -m 2>/dev/null | awk -F, '{gsub(/%/,\"\",$4); print $4}'"]
    stdout: StdioCollector {
      onStreamFinished: {
        const v = parseInt((text || "").trim(), 10)
        if (Number.isFinite(v) && !brightSet.running) quickMonitorsRoot.brightness = v
      }
    }
  }
  // Throttled write so dragging the slider doesn't spawn a process per pixel (the panel follows the drag).
  Timer {
    id: brightSet
    interval: 90
    onTriggered: Quickshell.execDetached(["brightnessctl", "-e2", "set", quickMonitorsRoot.brightness + "%"])
  }

  // ---- Externals: no DDC on Asahi, so the keys dim them with a black shade (DimOverlay; asahi-brightness-soft keeps
  // the level per output). The same level here, from that state file (key presses show too). ----
  readonly property string shadeFile: Quickshell.env("XDG_RUNTIME_DIR") + "/asahi-brightness/"
    + String(quickMonitorsRoot.focusedMon ? quickMonitorsRoot.focusedMon.name : "").replace(/[^A-Za-z0-9._-]/g, "_")
  property int shade: 100
  FileView {
    path: quickMonitorsRoot.shadeFile
    watchChanges: true; printErrors: false; blockLoading: true   // the slider starts at the level, no ease from 100
    onFileChanged: reload()
    // A read mid-rewrite (echo / printf truncate first) is empty: keep the last level, no jump to 100.
    onLoaded: { const v = parseInt(text(), 10); if (v > 0 && !shadeSet.running) quickMonitorsRoot.shade = v }
    onLoadFailed: quickMonitorsRoot.shade = 100
  }
  property string shadeMon: ""   // the output the slider moved for (taken at the move: the selection may change within 90 ms)
  function setShade(pct) {
    quickMonitorsRoot.shade = pct
    quickMonitorsRoot.shadeMon = quickMonitorsRoot.focusedMon ? quickMonitorsRoot.focusedMon.name : ""
    if (!shadeSet.running) shadeSet.start()
  }
  Timer {
    id: shadeSet
    interval: 90
    onTriggered: if (quickMonitorsRoot.shadeMon)   // the keys' script: state file + DimOverlay
      Quickshell.execDetached([root.binDir + "/asahi-brightness-soft", quickMonitorsRoot.shadeMon, String(quickMonitorsRoot.shade)])
  }

  // ---- Auto-brightness: Aurora's aurora-display-light (ambient light → built-in level) ----
  // Settings: ~/.config/aurora-display-lightrc (Enabled / Profile via asahi-display-auto; the service re-reads it).
  // Status: its runtime file (lux, state: holding = a level someone set, kept until the light changes ~3×).
  property var autoLight: ({})
  property string autoMode: ""
  readonly property bool autoLightShown: quickMonitorsRoot.autoLight.state !== undefined || quickMonitorsRoot.autoMode === "off"
  FileView {
    path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/aurora-display-light/status"
    watchChanges: true; printErrors: false
    onFileChanged: reload()
    onLoaded: quickMonitorsRoot.autoLight = QuickModels.keyValues(text())
    onLoadFailed: quickMonitorsRoot.autoLight = ({})
  }
  FileView {
    path: Quickshell.env("HOME") + "/.config/aurora-display-lightrc"
    watchChanges: true; printErrors: false
    onFileChanged: reload()
    onLoaded: quickMonitorsRoot.autoMode = QuickModels.autoLightMode(text())
    onLoadFailed: quickMonitorsRoot.autoMode = "balanced"   // no file: the service's defaults (on, balanced)
  }
  function setAutoLight(mode) {
    quickMonitorsRoot.autoMode = mode
    Quickshell.execDetached([root.binDir + "/asahi-display-auto", "set", mode])
  }

  // ---- Scale presets for the focused monitor (omarchy.monitor) ----
  // cleanScale snaps to values Hyprland actually accepts for the mode.
  readonly property var scalePresets: QuickModels.scalePresetsFor(quickMonitorsRoot.focusedMon)
  // Clicking a monitor in the preview / list selects it; falls back to Hyprland focus.
  property string selectedName: ""
  readonly property var focusedMon: {
    const list = quickMonitorsRoot.mons || []
    return list.find(m => m && m.name === quickMonitorsRoot.selectedName)
      || list.find(m => m && m.focused && !m.disabled) || quickMonitorsRoot.monitorPrimary()
  }
  readonly property var scaleValues: {
    const m = quickMonitorsRoot.focusedMon
    if (!m) return quickMonitorsRoot.scalePresets
    return QuickModels.availableScales(quickMonitorsRoot.scalePresets, m.width, m.height)
  }
  readonly property int activeScaleIdx: {
    const m = quickMonitorsRoot.focusedMon
    if (!m) return -1
    return QuickModels.matchingScaleIndex(quickMonitorsRoot.scaleValues, m.scale, m.width, m.height)
  }
  function setScale(scale) {
    const m = quickMonitorsRoot.focusedMon
    if (!m) { quickMonitorsRoot.monStatus = "No focused monitor"; return }
    const clean = QuickModels.cleanScale(scale, m.width, m.height)
    if (!clean) { quickMonitorsRoot.monStatus = "Invalid scale"; return }
    quickMonitorsRoot.applyMonitorConfig(m, QuickModels.monitorModeString(m), clean, m.name + " scale " + clean + "…")
  }

  // ---- Resolution / refresh for the focused monitor ----
  readonly property var resolutionOpts: {
    const m = quickMonitorsRoot.focusedMon
    return m ? QuickModels.resolutionOptions(m.availableModes, 6, m) : []
  }
  readonly property var refreshOpts: {
    const m = quickMonitorsRoot.focusedMon
    return m ? QuickModels.refreshOptions(m.availableModes, m.width, m.height, 6) : []
  }
  function applyMode(w, h, hz) {
    const m = quickMonitorsRoot.focusedMon
    if (!m) { quickMonitorsRoot.monStatus = "No focused monitor"; return }
    if (w === m.width && h === m.height && QuickModels.sameRefresh(hz, m.refreshRate)) return   // the live mode tapped
    // A mirror takes its source's picture (its eval carries only `mirror =`), and the undo below skips mirrors.
    if (QuickModels.isMirroring(m)) { quickMonitorsRoot.monStatus = "Unmirror first"; return }
    if (quickMonitorsRoot.blockedByRevert()) return
    const mode = w + "x" + h + "@" + Number(hz).toFixed(2)
    // The scale must stay legal for the NEW mode dimensions.
    const scale = QuickModels.cleanScale(m.scale || 1, w, h) || "1"
    // A mode the cable or the screen cannot carry leaves it black while Hyprland says "set" (omarchy #18105): on
    // probation like mirror. Revert puts back the old mode and scale and every display where it was.
    const undo = QuickModels.enabledMonitors(quickMonitorsRoot.mons).filter(o => !QuickModels.isMirroring(o))
      .map(o => "hl.monitor({ output = " + quickMonitorsRoot.luaString(o.name)
        + (o.name === m.name ? ", mode = " + quickMonitorsRoot.luaString(QuickModels.monitorModeString(o)) + ", scale = " + (o.scale || 1) : "")
        + ", position = " + quickMonitorsRoot.luaString((o.x || 0) + "x" + (o.y || 0)) + " })")
    quickMonitorsRoot.applyMonitorConfig(m, mode, scale, m.name + " → " + mode + "…")
    quickMonitorsRoot.revertLua = undo.join("\n")
    quickMonitorsRoot.revertScale = [String(m.scale || 1), m.name]
    quickMonitorsRoot.revertLeft = 15
    revertTimer.restart()
  }
  // Lua config (Hyprland 0.56): `hyprctl keyword` is legacy-parser only —
  // apply through hl.monitor via eval, like mirror/external-only do. The
  // position stays explicit (omarchy uses "auto", but this setup pins
  // monitor positions in monitors.lua — auto would rearrange the layout).
  // Re-abut after a size change so a leftover x/y cannot open a cursor gap. eDP-1 anchors the externals: once
  // its eval is in, `asahi-monitor-scale place` re-places them against its new size (like its `set` does).
  property bool placeAfter: false
  function applyMonitorConfig(m, mode, scale, status) {
    if (quickMonitorsRoot.blockedByRevert()) return
    const parsed = QuickModels.parseModeString(mode)
    const s = Math.max(0.25, Number(scale) || 1)
    const newW = parsed ? parsed.width / s : quickMonitorsRoot.monitorLogicalWidth(m)
    const newH = parsed ? parsed.height / s : quickMonitorsRoot.monitorLogicalHeight(m)
    const pos = QuickModels.abutPosition(m, newW, newH, quickMonitorsRoot.mons)
    quickMonitorsRoot.monStatus = status
    Quickshell.execDetached([root.binDir + "/asahi-monitor-scale", "remember", String(scale), m.name])
    quickMonitorsRoot.placeAfter = m.name === "eDP-1"
    monAction.command = ["hyprctl", "eval",
      "hl.monitor({ output = " + quickMonitorsRoot.luaString(m.name)
      + ", mode = " + quickMonitorsRoot.luaString(mode)
      + ", position = " + quickMonitorsRoot.luaString(pos)
      + ", scale = " + scale + " })"]
    monAction.running = true
  }

  // ---- Rotation (transform 0-3 = 0/90/180/270°), on probation like mirror ----
  function setRotation(t) {
    const m = quickMonitorsRoot.focusedMon
    if (!m || (m.transform || 0) === t || quickMonitorsRoot.blockedByRevert()) return
    quickMonitorsRoot.applyRevertable("hl.monitor({ output = " + quickMonitorsRoot.luaString(m.name) + ", transform = " + t + " })",
      m.name + " rotate " + (t * 90) + "°…")
  }

  // ---- Arrangement: drag a tile, snap on release, Apply sends positions ----
  // draft = { name: {x, y} } logical px, only for outputs that moved.
  property var draft: ({})
  readonly property bool draftDirty: Object.keys(quickMonitorsRoot.draft).length > 0
  // Applied positions hold the tiles until the next scan shows them (clearing the draft at Apply slid them back to the
  // old spot for the ~0.9 s until the rescan, then forward again).
  property var appliedPos: ({})
  function pos(m) { return quickMonitorsRoot.draft[m.name] || quickMonitorsRoot.appliedPos[m.name] || { x: m.x || 0, y: m.y || 0 } }
  function box(m) { const p = quickMonitorsRoot.pos(m); return { x: p.x, y: p.y, w: quickMonitorsRoot.monitorLogicalWidth(m), h: quickMonitorsRoot.monitorLogicalHeight(m) } }
  function dragTo(m, x, y) {
    const d = Object.assign({}, quickMonitorsRoot.draft)
    d[m.name] = { x: x, y: y }
    quickMonitorsRoot.draft = d
  }
  // Drop like omarchy's dropDisplay (QuickModels.dropPosition): flush against a side of another display, snapped
  // along it within 8 map px; nowhere free → back to where the drag started. Then shift everything so the mirror
  // source (eDP-1) stays at 0,0: another display's drop never moves it.
  function endDrag(m, s, start) {
    const r = b => ({ x: Math.round(b.x), y: Math.round(b.y), w: Math.round(b.w), h: Math.round(b.h) })
    const others = QuickModels.enabledMonitors(quickMonitorsRoot.mons).filter(o => o.name !== m.name && !QuickModels.isMirroring(o))
      .map(o => r(quickMonitorsRoot.box(o)))
    const p = QuickModels.dropPosition(r(quickMonitorsRoot.box(m)), others, 8 / Math.max(0.0001, s)) || start
    quickMonitorsRoot.dragTo(m, p.x, p.y)
    const main = quickMonitorsRoot.monitorPrimary(), o0 = main ? quickMonitorsRoot.pos(main) : { x: 0, y: 0 }
    const d = {}
    for (const mon of QuickModels.enabledMonitors(quickMonitorsRoot.mons)) {
      const q = quickMonitorsRoot.pos(mon), nx = q.x - o0.x, ny = q.y - o0.y
      if (nx !== (mon.x || 0) || ny !== (mon.y || 0)) d[mon.name] = { x: nx, y: ny }
    }
    quickMonitorsRoot.draft = d
  }
  function applyDraft() {
    if (quickMonitorsRoot.blockedByRevert()) return
    const d = quickMonitorsRoot.draft
    const calls = Object.keys(d).map(n => "hl.monitor({ output = " + quickMonitorsRoot.luaString(n)
      + ", position = " + quickMonitorsRoot.luaString(d[n].x + "x" + d[n].y) + " })")
    const undo = Object.keys(d).map(n => { const m = quickMonitorsRoot.mons.find(x => x.name === n)
      return "hl.monitor({ output = " + quickMonitorsRoot.luaString(n) + ", position = " + quickMonitorsRoot.luaString((m.x || 0) + "x" + (m.y || 0)) + " })" })
    quickMonitorsRoot.draft = ({})
    if (!calls.length) return
    quickMonitorsRoot.appliedPos = d
    quickMonitorsRoot.applyRevertable(calls.join("\n"), "Arranging…")
    quickMonitorsRoot.revertLua = undo.join("\n")
    quickMonitorsRoot.keepPositions = d
  }

  // ---- Per-display enable/disable (guarded: never the last one) ----
  readonly property int enabledMonCount: QuickModels.enabledMonitors(quickMonitorsRoot.mons).length
  function toggleMonitor(m) {
    if (!m || !m.name || quickMonitorsRoot.blockedByRevert()) return
    if (!m.disabled && quickMonitorsRoot.enabledMonCount <= 1) {
      quickMonitorsRoot.monStatus = "Won't disable the last display"
      return
    }
    if (m.disabled) {
      const f = QuickModels.enableMonitorFields(m, quickMonitorsRoot.monSaved)
      quickMonitorsRoot.monStatus = "Enabling " + m.name + "…"
      monAction.command = ["hyprctl", "eval",
        "hl.monitor({ output = " + quickMonitorsRoot.luaString(m.name)
        + ", disabled = false"
        + ", mode = " + quickMonitorsRoot.luaString(f.mode)
        + ", position = " + quickMonitorsRoot.luaString(f.position)
        + ", scale = " + f.scale + " })"]
      monAction.running = true
      return
    }
    quickMonitorsRoot.monSaved = QuickModels.rememberEnabledMonitor(quickMonitorsRoot.monSaved, m)
    quickMonitorsRoot.keepLauncherOn(QuickModels.enabledMonitors(quickMonitorsRoot.mons).find(x => x.name !== m.name))
    quickMonitorsRoot.applyRevertable(
      "hl.monitor({ output = " + quickMonitorsRoot.luaString(m.name) + ", disabled = true })",
      "Disabling " + m.name + "…")
  }

  Process {
    id: monScan
    command: ["hyprctl", "monitors", "all", "-j"]
    stdout: StdioCollector {
      onStreamFinished: {
        // A "…" status (rescan, mirror, external only) is done once a scan answers.
        if (quickMonitorsRoot.monStatus.endsWith("…")) quickMonitorsRoot.monStatus = ""
        // The scan is the truth now (also when the apply changed nothing); only when set: every pos() binding re-reads it.
        if (Object.keys(quickMonitorsRoot.appliedPos).length) quickMonitorsRoot.appliedPos = ({})
        // Same JSON → keep the array (every binding on mons would re-evaluate).
        const raw = (text || "").trim() || "[]"
        if (raw === quickMonitorsRoot.monRaw) return
        quickMonitorsRoot.monRaw = raw
        try { quickMonitorsRoot.mons = JSON.parse(raw) } catch(_) { quickMonitorsRoot.mons = [] }
        let saved = quickMonitorsRoot.monSaved || {}
        for (const mon of (quickMonitorsRoot.mons || []))
          saved = QuickModels.rememberEnabledMonitor(saved, mon)
        quickMonitorsRoot.monSaved = saved
      }
    }
  }
  Process {
    id: monAction
    stdout: StdioCollector { id: monOut }
    stderr: StdioCollector { id: monErr }
    onExited: (code) => {
      const out = ((monOut.text || "") + (monErr.text || "")).trim()
      quickMonitorsRoot.monStatus = (code === 0 ? (out || "ok") : (out || ("fail " + code)))
      if (code === 0 && quickMonitorsRoot.placeAfter) { Quickshell.execDetached([root.binDir + "/asahi-monitor-scale", "place"]); monDelay.restart() }
      quickMonitorsRoot.placeAfter = false
      Qt.callLater(function(){ if (!monScan.running) monScan.running = true })
    }
  }
  Timer { interval: 900; id: monDelay; onTriggered: monScan.running = true }
  Timer {
    interval: 3000; running: root.shouldShow && root.quickMode && root.quickPaneKey === "monitors"; repeat: true; triggeredOnStart: true
    onTriggered: {
      if (!monScan.running) monScan.running = true
      if (!brightProc.running) brightProc.running = true
    }
  }

  // ---- Span wallpaper (asahi-wallpaper-span, idea: omarchy-wallpaper-cutter) ----
  // One image across the layout; the bezel gap (logical px) widens every seam. The script writes
  // its state atomically; the tiles show the real slices while spanning.
  property var span: ({})
  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/asahi/wallpaper-span.json"
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      try { quickMonitorsRoot.span = JSON.parse(text()) } catch (_) { quickMonitorsRoot.span = ({}) }
      if (!gapSet.running) quickMonitorsRoot.spanGap = quickMonitorsRoot.span.gap || 0
    }
    onLoadFailed: quickMonitorsRoot.span = ({})
  }
  function spanSlice(name) { const sp = quickMonitorsRoot.span; return sp.enabled && sp.outputs ? (sp.outputs[name] || "") : "" }
  function spanRun(args) { Quickshell.execDetached([root.binDir + "/asahi-wallpaper-span"].concat(args)) }
  // Bezel gap slider: 0-128 logical px in 8 px steps, cut once the drag rests (a cut is ~0.7 s).
  property int spanGap: 0
  readonly property int spanGapMax: 128
  readonly property int spanGapStep: 8
  Timer { id: gapSet; interval: 400; onTriggered: quickMonitorsRoot.spanRun(["gap", String(quickMonitorsRoot.spanGap)]) }

  // Header / footer action pill (Mirror / Extend / External / Rescan / Keep / Apply). With `icon`
  // (white pictogram, alpha for the dim parts) the pictogram sits left of label + hint, colorized to it.
  component ActionPill: Rectangle {
    id: actPill
    property string label: ""
    property string hint: ""
    property string icon: ""
    property bool tonal: false
    signal tapped()
    readonly property color fg: actPill.tonal ? Style.m3onPrimary : Style.m3onSurface
    implicitWidth: actPillRow.implicitWidth + 26
    implicitHeight: actPill.icon ? actPillRow.implicitHeight + 16 : 28
    radius: actPill.icon ? Style.menuRadiusLg : Style.menuRadiusFull
    color: actPill.tonal ? (actPillMa.containsMouse ? Qt.tint(Style.m3primary, Style.m3stateHover) : Style.m3primary)
      : (actPillMa.containsMouse ? Style.m3stateHover : "transparent")
    border.width: actPill.tonal ? 0 : 1
    border.color: actPillMa.containsMouse ? Style.m3outline : Style.m3outlineVariant
    Behavior on color { ColorAnimation { duration: Style.menuStateMs } }
    Row {
      id: actPillRow
      anchors.centerIn: parent
      spacing: 12
      VectorImage {
        visible: actPill.icon !== ""
        anchors.verticalCenter: parent.verticalCenter
        width: root.fontPx(54); height: root.fontPx(22.5)
        source: actPill.icon
        fillMode: VectorImage.PreserveAspectFit
        preferredRendererType: VectorImage.CurveRenderer
        layer.enabled: visible
        layer.effect: MultiEffect { colorization: 1; colorizationColor: actPill.fg }
      }
      Column {
        anchors.verticalCenter: parent.verticalCenter
        Text { text: actPill.label; color: actPill.fg; font.pixelSize: root.fontPx(10); font.family: root.uiSans; font.weight: Font.Medium }
        Text { visible: text !== ""; text: actPill.hint; color: actPill.fg; opacity: 0.7; font.pixelSize: root.fontPx(8); font.family: root.uiSans }
      }
    }
    MouseArea {
      id: actPillMa
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: actPill.tapped()
    }
  }

  // Settings row: label (+ hint) on the left, control on the right, hairline divider above.
  component SettingRow: Rectangle {
    id: setRow
    property string label: ""
    property string hint: ""
    property bool divider: true
    default property alias control: setRowSlot.data
    Layout.fillWidth: true
    implicitHeight: Math.max(40, setRowSlot.childrenRect.height + 8, setRowText.implicitHeight + 8)
    color: setRowHover.hovered ? Style.menuRowHi : "transparent"
    HoverHandler { id: setRowHover }
    Rectangle { visible: setRow.divider; anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right; anchors.leftMargin: 16; anchors.rightMargin: 16; height: 1; color: Style.menuHairline }
    Column {
      id: setRowText
      anchors.left: parent.left; anchors.leftMargin: 16
      anchors.verticalCenter: parent.verticalCenter
      width: root.fontPx(84)
      Text { text: setRow.label; color: Style.m3onSurface; font.pixelSize: root.fontPx(10); font.family: root.uiSans; font.weight: Font.Medium }
      Text { visible: text !== ""; text: setRow.hint; color: Style.m3onSurfaceVariant; font.pixelSize: root.fontPx(8); font.family: root.uiSans }
    }
    Item {
      id: setRowSlot
      anchors.left: setRowText.right; anchors.right: parent.right; anchors.rightMargin: 16
      anchors.verticalCenter: parent.verticalCenter
      height: childrenRect.height
    }
  }

  // Identify: while this pane shows, each display names itself in its bottom-left corner (model + connector, as on its
  // tile) in its tile's colour: the selected one primary. Made with the pane; hidden while the launcher is closed.
  Variants {
    model: Quickshell.screens
    PanelWindow {
      id: idWin
      required property var modelData
      readonly property var mon: (quickMonitorsRoot.mons || []).find(m => m.name === idWin.modelData.name) || null
      readonly property bool sel: !!idWin.mon && !!quickMonitorsRoot.focusedMon && quickMonitorsRoot.focusedMon.name === idWin.mon.name
      screen: idWin.modelData
      visible: !!idWin.mon && !idWin.mon.disabled && root.shouldShow && root.quickPaneKey === "monitors"
      color: "transparent"
      focusable: false
      mask: Region {}
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.namespace: "quickshell-identify"
      anchors { bottom: true; left: true }
      margins { bottom: 28; left: 28 }
      implicitWidth: idRow.implicitWidth + 44
      implicitHeight: idRow.implicitHeight + 32
      Rectangle {
        anchors.fill: parent
        radius: Style.menuRadiusLg
        color: idWin.sel ? Style.m3primary : Style.m3surfaceSolid
        border.width: idWin.sel ? 0 : 1
        border.color: Style.m3outlineVariant
        RowLayout {
          id: idRow
          anchors.centerIn: parent
          spacing: 16
          Text {
            text: idWin.mon && idWin.mon.name === "eDP-1" ? "󰌢" : "󰍹"
            color: idWin.sel ? Style.m3onPrimary : Style.m3primary
            font.family: Style.fontMono; font.pixelSize: 34
          }
          Column {
            spacing: 2
            Text {
              textFormat: Text.PlainText   // EDID text, here and in the tiles
              text: !idWin.mon ? "" : idWin.mon.name === "eDP-1" ? "Built-in display" : QuickModels.monitorTitle(idWin.mon)
              color: idWin.sel ? Style.m3onPrimary : Style.m3onSurface
              font.family: Style.menuSans; font.pixelSize: 26; font.weight: Font.DemiBold
            }
            Text {
              text: !idWin.mon ? "" : idWin.mon.name + " · " + Math.round(quickMonitorsRoot.monitorLogicalWidth(idWin.mon)) + "×"
                + Math.round(quickMonitorsRoot.monitorLogicalHeight(idWin.mon)) + " · " + QuickModels.formatScale(idWin.mon.scale || 1) + "×"
              color: idWin.sel ? Style.m3onPrimary : Style.m3onSurfaceVariant
              opacity: idWin.sel ? 0.85 : 1
              font.family: Style.menuSans; font.pixelSize: 14; font.features: Style.fontTabular
            }
          }
        }
      }
    }
  }

  ColumnLayout {
    id: monLayout
    anchors.fill: parent; spacing: 12
    clip: true

    // Header: title + count, action pills.
    RowLayout {
      Layout.fillWidth: true; spacing: 8
      Menu.MenuGlyphTile { glyph: "󰍹"; fontScale: root.uiFontScale }
      Text {
        text: "Displays"
        color: Style.m3onSurface; font.pixelSize: root.fontPx(13); font.family: root.uiSans; font.weight: Font.DemiBold
      }
      Menu.MenuBadge {
        fontScale: root.uiFontScale
        text: QuickModels.enabledMonitors(quickMonitorsRoot.mons).length + "/" + (quickMonitorsRoot.mons || []).length
      }
      Item { Layout.fillWidth: true }
      Menu.MenuPill { fontScale: root.uiFontScale; label: "Rescan"; onClicked: quickMonitorsRoot.rescanMonitors() }
    }

    // One mode at a time, the current one filled. Tapping a filled Mirror unmirrors. Span is a
    // wallpaper setting, not a layout mode: it is the switch above the bezel gap below.
    // Equal thirds: preferredWidth 1 + fillWidth splits the row evenly whatever the label widths.
    RowLayout {
      Layout.fillWidth: true; spacing: 8
      enabled: !quickMonitorsRoot.builtinOnly
      opacity: enabled ? 1 : 0.45
      ActionPill {
        Layout.fillWidth: true; Layout.preferredWidth: 1
        label: "Mirror"; hint: "Same picture on both"; icon: "icons/mirror.svg"
        tonal: quickMonitorsRoot.displayMode === "mirror"
        onTapped: quickMonitorsRoot.anyMirrored ? quickMonitorsRoot.unmirrorMonitors() : quickMonitorsRoot.mirrorMonitors()
      }
      ActionPill {
        Layout.fillWidth: true; Layout.preferredWidth: 1
        label: "Extend"; hint: "One desktop across both"; icon: "icons/extend.svg"
        tonal: quickMonitorsRoot.displayMode === "extend"
        onTapped: quickMonitorsRoot.extendMonitors()
      }
      ActionPill {
        Layout.fillWidth: true; Layout.preferredWidth: 1
        label: "External"; hint: "Built-in display off"; icon: "icons/external.svg"
        tonal: quickMonitorsRoot.displayMode === "external"
        onTapped: quickMonitorsRoot.externalOnlyMonitors()
      }
    }

    // Arrangement canvas — uniform scale in logical coordinates fitted to 84%
    // of the frame. Drag a tile to re-arrange (snaps on release, Apply below).
    Rectangle {
      Layout.fillWidth: true
      Layout.fillHeight: true
      Layout.minimumHeight: root.launcherGeom.vizMin
      Layout.maximumHeight: root.launcherGeom.vizMax
      Layout.preferredHeight: root.launcherGeom.vizMax
      radius: Style.menuRadiusLg
      color: Style.m3container
      border.width: 1; border.color: Style.m3outlineVariant
      Menu.MenuRunner {
        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: parent.radius; rightMargin: parent.radius; topMargin: 1 }
        z: 1
        busy: monScan.running && !(quickMonitorsRoot.mons || []).length
      }
      clip: true
      // Dot grid, like a design canvas.
      Canvas {
        id: dotGrid
        anchors.fill: parent
        readonly property color dot: Style.m3outlineVariant
        onDotChanged: requestPaint()
        onWidthChanged: requestPaint(); onHeightChanged: requestPaint()
        onPaint: {
          const ctx = getContext("2d"); ctx.reset(); ctx.fillStyle = dotGrid.dot
          for (let x = 12; x < width; x += 18) for (let y = 12; y < height; y += 18) ctx.fillRect(x, y, 2, 2)
        }
      }
      Item {
        id: vizArea
        anchors.fill: parent; anchors.margins: 12
        // Boxes snap while the card is still opening/laying out; only later
        // topology changes (mirror, scale, toggle) glide.
        property bool animate: false
        Timer { interval: 700; running: vizArea.width > 0 && vizArea.height > 0; onTriggered: vizArea.animate = true }
        // Fitted to the draft layout; frozen while a drag is live so nothing
        // rescales under the pointer.
        property var frozen: null
        readonly property var liveGeom: {
          const mons = quickMonitorsRoot.mons || []
          let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity
          for (const m of mons) {
            if (QuickModels.isMirroring(m)) continue   // drawn on its source
            const p = quickMonitorsRoot.pos(m)
            minX = Math.min(minX, p.x); minY = Math.min(minY, p.y)
            maxX = Math.max(maxX, p.x + quickMonitorsRoot.monitorLogicalWidth(m))
            maxY = Math.max(maxY, p.y + quickMonitorsRoot.monitorLogicalHeight(m))
          }
          if (!mons.length) { minX = minY = 0; maxX = maxY = 1 }
          const spanX = Math.max(1, maxX - minX), spanY = Math.max(1, maxY - minY)
          // Uniform scale keeps logical aspect; 84% leaves room to drag; center leftover.
          const s = Math.min(width * 0.84 / spanX, height * 0.84 / spanY)
          return { s: s, minX: minX, minY: minY, ox: (width - spanX * s) / 2, oy: (height - spanY * s) / 2 }
        }
        readonly property var geom: vizArea.frozen || vizArea.liveGeom
        Menu.MenuEmptyState {
          visible: !(quickMonitorsRoot.mons || []).length
          anchors.centerIn: parent
          fontScale: root.uiFontScale
          glyph: "󰍹"
          tint: Style.m3primary
          title: "Loading displays…"
          actionIcon: "󰑐"
          actionLabel: "Rescan"
          onAction: quickMonitorsRoot.rescanMonitors()
        }
        Repeater {
          // Diffed by output name: boxes keep their delegates (and glide) when a scan changes them.
          model: ScriptModel { objectProp: "name"; values: quickMonitorsRoot.mons || [] }
          delegate: Rectangle {
            id: vizMon
            required property var modelData
            readonly property bool sel: !!quickMonitorsRoot.focusedMon && quickMonitorsRoot.focusedMon.name === modelData.name
            readonly property bool off: !!modelData.disabled
            readonly property bool builtin: modelData.name === "eDP-1"
            readonly property bool mirrored: QuickModels.isMirroring(modelData)
            // A mirror is a card tucked behind its source, offset up-right (idea: omarchy's rebuilt display panel);
            // it used to sit at 0,0 in its own size, half hidden under the source with "MIRROR ← 1" (an id) on it.
            readonly property var srcMon: vizMon.mirrored
              ? (quickMonitorsRoot.mons || []).find(o => o.name === QuickModels.mirrorSourceName(quickMonitorsRoot.mons, modelData)) || null : null
            readonly property var shown: vizMon.srcMon || modelData
            readonly property var mirrorNames: (quickMonitorsRoot.mons || [])
              .filter(o => QuickModels.mirrorSourceName(quickMonitorsRoot.mons, o) === modelData.name).map(o => QuickModels.monitorTitle(o))
            readonly property int tuck: vizMon.srcMon ? 10 : 0
            readonly property var p: quickMonitorsRoot.pos(vizMon.shown)
            readonly property real h: height
            x: vizArea.geom.ox + (vizMon.p.x - vizArea.geom.minX) * vizArea.geom.s + 1 + vizMon.tuck
            y: vizArea.geom.oy + (vizMon.p.y - vizArea.geom.minY) * vizArea.geom.s + 1 - vizMon.tuck
            width: Math.max(36, quickMonitorsRoot.monitorLogicalWidth(vizMon.shown) * vizArea.geom.s - 2)
            height: Math.max(28, quickMonitorsRoot.monitorLogicalHeight(vizMon.shown) * vizArea.geom.s - 2)
            z: vizMon.srcMon ? -1 : vizDrag.active ? 2 : vizMon.sel ? 1 : 0
            radius: Style.menuRadiusMd
            color: Style.m3containerHigh
            opacity: vizMon.off ? 0.45 : 1
            Behavior on x { enabled: vizArea.animate && !vizDrag.active; Menu.MenuAnim {} }
            Behavior on y { enabled: vizArea.animate && !vizDrag.active; Menu.MenuAnim {} }
            Behavior on width { enabled: vizArea.animate; Menu.MenuAnim {} }
            Behavior on height { enabled: vizArea.animate; Menu.MenuAnim {} }
            // The live wallpaper as the "screen", dimmed so labels read on it.
            ClippingRectangle {
              anchors.fill: parent; anchors.margins: vizMon.sel ? 3 : 1
              radius: Math.max(0, vizMon.radius - anchors.margins)
              color: "transparent"
              visible: !vizMon.off && Wallpaper.WallpaperService.currentWallpaper !== ""
              // Cached picker thumbnail first (a 5K JPEG takes seconds to decode), original if missing.
              // Spanning: this output's own slice.
              Image {
                readonly property string wall: Wallpaper.WallpaperService.currentWallpaper
                readonly property string slice: quickMonitorsRoot.spanSlice(vizMon.modelData.name)
                property bool full: false
                anchors.fill: parent
                source: slice ? "file://" + slice
                  : !wall ? "" : full ? "file://" + wall : "file://" + WallThumbs.thumbPath(wall, Wallpaper.WallpaperService.thumbCacheDir)
                onWallChanged: full = false
                onStatusChanged: if (status === Image.Error && !full) full = true
                sourceSize.width: 480
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
              }
              Rectangle {
                anchors.fill: parent; color: Style.m3surface; opacity: vizMon.sel ? 0.35 : vizHover.hovered ? 0.45 : 0.6
                Behavior on opacity { NumberAnimation { duration: Style.menuStateMs } }
              }
            }
            Rectangle {
              anchors.fill: parent; radius: parent.radius; color: "transparent"
              border.width: vizMon.sel ? 2 : 1
              border.color: vizMon.sel ? Style.m3primary : vizHover.hovered ? Style.m3outline : Style.m3outlineVariant
              Behavior on border.color { ColorAnimation { duration: Style.menuStateMs } }
            }
            // Centered label chip: name, logical size · scale.
            Rectangle {
              anchors.centerIn: parent
              width: Math.min(vizMon.width - 12, Math.max(vizName.implicitWidth, vizSub.implicitWidth) + 28)
              height: vizLbl.implicitHeight + 10
              radius: Style.menuRadiusMd
              color: Style.m3surface
              visible: vizMon.h >= 44 && !vizMon.srcMon
              Column {
                id: vizLbl
                anchors.centerIn: parent
                width: parent.width - 16
                spacing: 1
                Text {
                  id: vizName
                  width: parent.width; horizontalAlignment: Text.AlignHCenter
                  textFormat: Text.PlainText
                  text: [QuickModels.monitorTitle(modelData) || "mon"].concat(vizMon.mirrorNames).join(" + ")
                  color: Style.m3onSurface; font.family: root.uiSans; font.weight: Font.DemiBold
                  font.pixelSize: root.fontPx(vizMon.h >= 72 ? 12 : 10)
                  elide: Text.ElideRight
                }
                Text {
                  id: vizSub
                  width: parent.width; horizontalAlignment: Text.AlignHCenter
                  // The connector beside the size where the title is a model name.
                  text: (QuickModels.monitorTitle(modelData) !== modelData.name ? modelData.name + " · " : "")
                    + (vizMon.off ? "OFF" : (vizMon.mirrorNames.length ? "mirrored · " : "")
                    + Math.round(quickMonitorsRoot.monitorLogicalWidth(modelData)) + "×"
                      + Math.round(quickMonitorsRoot.monitorLogicalHeight(modelData)) + " · " + QuickModels.formatScale(modelData.scale || 1) + "×")
                  color: Style.m3onSurfaceVariant; font.family: root.uiSans; font.pixelSize: root.fontPx(9)
                  elide: Text.ElideRight
                }
              }
            }
            Text {
              visible: vizMon.h < 44 && !vizMon.srcMon
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: QuickModels.monitorTitle(modelData) || "mon"
              color: Style.m3onSurface; font.family: root.uiSans; font.weight: Font.DemiBold; font.pixelSize: root.fontPx(9)
            }
            // BUILT-IN badge (top-left) and active workspace (top-right).
            Rectangle {
              visible: vizMon.builtin && vizMon.h >= 72
              anchors.left: parent.left; anchors.top: parent.top; anchors.margins: 8
              width: builtinLbl.implicitWidth + 12; height: 16; radius: 8
              color: Style.m3primary
              Menu.MenuCaption {
                id: builtinLbl; anchors.centerIn: parent; text: "BUILT-IN"; color: Style.m3onPrimary; font.pixelSize: root.fontPx(7)
              }
            }
            Rectangle {
              visible: !vizMon.off && !vizMon.srcMon && vizMon.h >= 72 && !!modelData.activeWorkspace
              anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 8
              width: wsLbl.implicitWidth + 12; height: 16; radius: 8
              color: Style.m3surface
              Menu.MenuCaption {
                id: wsLbl; anchors.centerIn: parent; font.pixelSize: root.fontPx(7)
                text: "WS " + (modelData.activeWorkspace ? modelData.activeWorkspace.name : "")
              }
            }
            HoverHandler { id: vizHover; cursorShape: vizDrag.active ? Qt.ClosedHandCursor : Qt.PointingHandCursor }
            // A mirror card answers only on its exposed strip: TapHandlers grab passively, so the one under the source
            // tile fired too (last) and a tap on the source selected the mirror.
            TapHandler {
              onTapped: ep => {
                if (vizMon.srcMon && ep.position.x < vizMon.width - vizMon.tuck && ep.position.y > vizMon.tuck) return
                quickMonitorsRoot.selectedName = modelData.name
              }
            }
            DragHandler {
              id: vizDrag
              target: null
              enabled: !vizMon.off && !vizMon.mirrored && quickMonitorsRoot.revertLeft === 0
              property point start
              onActiveChanged: {
                if (active) { vizArea.frozen = vizArea.liveGeom; quickMonitorsRoot.selectedName = modelData.name; start = Qt.point(vizMon.p.x, vizMon.p.y) }
                else { quickMonitorsRoot.endDrag(modelData, vizArea.geom.s, start); vizArea.frozen = null }
              }
              onTranslationChanged: if (active) quickMonitorsRoot.dragTo(modelData,
                start.x + translation.x / vizArea.geom.s, start.y + translation.y / vizArea.geom.s)
            }
          }
        }
      }
    }

    // Wallpaper span (one image across the displays) and, while on, its bezel gap: one value for every seam.
    Rectangle {
      Layout.fillWidth: true
      // Not while mirroring: span skips mirrored outputs, the switch would do nothing visible.
      visible: (quickMonitorsRoot.enabledMonCount > 1 && quickMonitorsRoot.displayMode !== "mirror") || !!quickMonitorsRoot.span.enabled
      implicitHeight: spanCol.implicitHeight
      radius: Style.menuRadiusLg
      color: Style.m3container
      ColumnLayout {
        id: spanCol
        anchors.left: parent.left; anchors.right: parent.right
        spacing: 0
        SettingRow {
          divider: false
          label: "Span"; hint: "one wallpaper across"
          Menu.MenuSwitch {
            anchors.right: parent.right
            checked: !!quickMonitorsRoot.span.enabled
            onToggled: quickMonitorsRoot.spanRun([checked ? "off" : "on"])
          }
        }
        SettingRow {
          visible: !!quickMonitorsRoot.span.enabled
          label: "Bezel gap"; hint: "between displays"
          RowLayout {
            width: parent.width; spacing: 12
            Menu.MenuSlider {
              Layout.fillWidth: true
              fontScale: root.uiFontScale
              value: Math.min(1, quickMonitorsRoot.spanGap / quickMonitorsRoot.spanGapMax)
              onMoved: function(v) {
                const step = quickMonitorsRoot.spanGapStep
                quickMonitorsRoot.spanGap = Math.round(v * quickMonitorsRoot.spanGapMax / step) * step
                gapSet.restart()
              }
            }
            Text {
              text: quickMonitorsRoot.spanGap ? quickMonitorsRoot.spanGap + " px" : "None"
              color: Style.m3onSurface; font.pixelSize: root.fontPx(10); font.family: root.uiSans; font.weight: Font.DemiBold
              Layout.preferredWidth: root.fontPx(40); horizontalAlignment: Text.AlignRight
            }
          }
        }
      }
    }

    // Selected display: header + label | control rows.
    Rectangle {
      Layout.fillWidth: true
      visible: !!quickMonitorsRoot.focusedMon
      implicitHeight: dispCol.implicitHeight + 8
      radius: Style.menuRadiusLg
      color: Style.m3container
      clip: true
      ColumnLayout {
        id: dispCol
        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
        anchors.topMargin: 4
        spacing: 0
        readonly property var fm: quickMonitorsRoot.focusedMon
        RowLayout {
          Layout.fillWidth: true; Layout.leftMargin: 16; Layout.rightMargin: 16
          Layout.preferredHeight: Math.max(44, dispHead.implicitHeight + 14)   // three lines: name, mode, refresh
          spacing: 10
          Text {
            text: dispCol.fm && dispCol.fm.name === "eDP-1" ? "󰌢" : "󰍹"
            color: Style.m3primary; font.pixelSize: root.fontPx(14); font.family: root.uiFont
          }
          Column {
            id: dispHead
            Layout.fillWidth: true
            Text {
              width: parent.width
              text: dispCol.fm ? dispCol.fm.name + (dispCol.fm.name === "eDP-1" ? "  Built-in display" : (dispCol.fm.make ? "  " + dispCol.fm.make + " " + (dispCol.fm.model || "") : "")) : ""
              textFormat: Text.PlainText   // EDID make / model
              color: Style.m3onSurface; font.pixelSize: root.fontPx(11); font.family: root.uiSans; font.weight: Font.DemiBold; elide: Text.ElideRight
            }
            Text {
              width: parent.width
              text: dispCol.fm ? quickMonitorsRoot.monitorModeLabel(dispCol.fm) + " · " + QuickModels.formatScale(dispCol.fm.scale || 1) + "× · "
                + (dispCol.fm.x || 0) + "," + (dispCol.fm.y || 0) : ""
              color: Style.m3onSurfaceVariant; font.pixelSize: root.fontPx(9); font.family: root.uiSans; elide: Text.ElideRight
            }
            // Read-only VRR state (`vrr` in monitors -j). eDP-1 asks for it (monitors.lua); off there = kernel lacks it.
            Text {
              width: parent.width
              text: !dispCol.fm ? "" : dispCol.fm.vrr ? "Variable refresh (ProMotion) on"
                : dispCol.fm.name === "eDP-1" ? "Fixed refresh · ProMotion not exposed by the kernel yet" : "Fixed refresh"
              color: Style.m3onSurfaceVariant; font.pixelSize: root.fontPx(9); font.family: root.uiSans; elide: Text.ElideRight
            }
          }
          Text {
            text: dispCol.fm && dispCol.fm.disabled ? "Off" : "On"
            color: Style.m3onSurfaceVariant; font.pixelSize: root.fontPx(10); font.family: root.uiSans
          }
          // Locked on the last enabled display.
          Menu.MenuSwitch {
            checked: !!dispCol.fm && !dispCol.fm.disabled
            locked: checked && quickMonitorsRoot.enabledMonCount <= 1
            onToggled: quickMonitorsRoot.toggleMonitor(dispCol.fm)
          }
        }
        // Brightness: the built-in backlight only (brightnessctl).
        SettingRow {
          label: "Brightness"; hint: QuickModels.brightnessName(quickMonitorsRoot.brightness)
          visible: quickMonitorsRoot.brightness >= 0 && !!dispCol.fm && dispCol.fm.name === "eDP-1"
          RowLayout {
            width: parent.width; spacing: 12
            Menu.MenuSlider {
              Layout.fillWidth: true
              fontScale: root.uiFontScale; detents: true
              value: Math.max(0, quickMonitorsRoot.brightness) / 100
              onMoved: function(v) { quickMonitorsRoot.setBrightness(Math.round(v * 100)) }
            }
            Text {
              text: quickMonitorsRoot.brightness + "%"
              color: Style.m3onSurface; font.pixelSize: root.fontPx(10); font.family: root.uiSans; font.weight: Font.DemiBold
              font.features: Style.fontTabular
              Layout.preferredWidth: root.fontPx(30); horizontalAlignment: Text.AlignRight
            }
          }
        }
        // Externals: the software shade (the keys' level).
        SettingRow {
          label: "Brightness"; hint: "software shade"
          visible: !!dispCol.fm && dispCol.fm.name !== "eDP-1" && !dispCol.fm.disabled
          RowLayout {
            width: parent.width; spacing: 12
            Menu.MenuSlider {
              Layout.fillWidth: true
              fontScale: root.uiFontScale; detents: true
              value: quickMonitorsRoot.shade / 100
              onMoved: function(v) { quickMonitorsRoot.setShade(Math.max(1, Math.round(v * 100))) }
            }
            Text {
              text: quickMonitorsRoot.shade + "%"
              color: Style.m3onSurface; font.pixelSize: root.fontPx(10); font.family: root.uiSans; font.weight: Font.DemiBold
              font.features: Style.fontTabular
              Layout.preferredWidth: root.fontPx(30); horizontalAlignment: Text.AlignRight
            }
          }
        }
        // Auto-brightness (Aurora's light-sensor service) for the built-in panel: off or one of its three curves.
        SettingRow {
          label: "Auto"; hint: QuickModels.autoLightHint(quickMonitorsRoot.autoLight, quickMonitorsRoot.autoMode)
          visible: quickMonitorsRoot.autoLightShown && quickMonitorsRoot.brightness >= 0 && !!dispCol.fm && dispCol.fm.name === "eDP-1"
          RowLayout {
            width: parent.width; spacing: 12
            Menu.MenuSegmented {
              fontScale: root.uiFontScale
              segHeight: 24
              labelPx: root.fontPx(9)
              model: [{ label: "Off" }, { label: "Dimmer" }, { label: "Balanced" }, { label: "Brighter" }]
              current: ["off", "dimmer", "balanced", "brighter"].indexOf(quickMonitorsRoot.autoMode)
              onActivated: index => quickMonitorsRoot.setAutoLight(["off", "dimmer", "balanced", "brighter"][index])
            }
            Item { Layout.fillWidth: true }
            Text {
              text: QuickModels.autoLightState(quickMonitorsRoot.autoLight, quickMonitorsRoot.autoMode)
              color: Style.m3onSurfaceVariant; font.pixelSize: root.fontPx(9); font.family: root.uiSans
            }
          }
        }
        // Scale pills are the Hyprland-legal values for this mode.
        Repeater {
          model: [
            { label: "Resolution", key: "res" },
            { label: "Scale", key: "scale", hint: "logical size" },
            { label: "Refresh", key: "hz" },
            { label: "Rotation", key: "rot" }
          ]
          delegate: SettingRow {
            id: optRow
            required property var modelData
            readonly property var opts: modelData.key === "scale" ? (quickMonitorsRoot.scaleValues || [])
              : modelData.key === "res" ? (quickMonitorsRoot.resolutionOpts || [])
              : modelData.key === "rot" ? [0, 1, 2, 3] : (quickMonitorsRoot.refreshOpts || [])
            label: modelData.label; hint: modelData.hint || ""
            // A disabled output takes no mode / scale / rotation (the rule would enable it): enable it first.
            enabled: !!quickMonitorsRoot.focusedMon && !quickMonitorsRoot.focusedMon.disabled
            opacity: enabled ? 1 : 0.45
            // Rotation on externals only: a rotated eDP-1 breaks the bar's notch cutout.
            visible: modelData.key === "scale" || opts.length > 1
              && (modelData.key !== "rot" || (!!quickMonitorsRoot.focusedMon && quickMonitorsRoot.focusedMon.name !== "eDP-1"))
            // One segmented control per setting (≤ 6 options each): the handle slides to the live value.
            Menu.MenuSegmented {
              readonly property var fm: quickMonitorsRoot.focusedMon
              readonly property string key: optRow.modelData.key
              fontScale: root.uiFontScale
              segHeight: 24
              labelPx: root.fontPx(9)
              model: optRow.opts.map(o => ({
                label: key === "scale" ? QuickModels.formatScale(fm ? QuickModels.cleanScale(o, fm.width, fm.height) : o) + "×"
                  : key === "res" ? o.label : key === "rot" ? (o * 90) + "°" : QuickModels.formatRefresh(o)
              }))
              current: key === "scale" ? quickMonitorsRoot.activeScaleIdx
                : optRow.opts.findIndex(o => key === "res" ? (!!fm && o.width === fm.width && o.height === fm.height)
                  : key === "rot" ? (!!fm && (fm.transform || 0) === o) : (!!fm && QuickModels.sameRefresh(o, fm.refreshRate)))
              onActivated: index => {
                const o = optRow.opts[index]
                if (key === "scale") quickMonitorsRoot.setScale(o)
                else if (key === "res") quickMonitorsRoot.applyMode(o.width, o.height, o.best)
                else if (key === "rot") quickMonitorsRoot.setRotation(o)
                else quickMonitorsRoot.applyMode(fm.width, fm.height, o)
              }
            }
          }
        }
      }
    }

    Item { Layout.fillHeight: true }

    // Status bar: pulsing dot while a change is pending (unapplied drag or
    // probation), status text, then Revert / Apply or Keep.
    RowLayout {
      id: statusBar
      Layout.fillWidth: true; Layout.preferredHeight: 30
      spacing: 10
      readonly property bool pending: quickMonitorsRoot.draftDirty || quickMonitorsRoot.revertLeft > 0
      Rectangle {
        id: pulseDot
        width: 8; height: 8; radius: 4
        color: statusBar.pending ? Style.m3primary : Style.m3outline
        SequentialAnimation on opacity {
          id: pulse
          running: root.shouldShow && statusBar.pending; loops: Animation.Infinite
          onRunningChanged: if (!running) pulseDot.opacity = 1
          NumberAnimation { to: 0.3; duration: 600 }
          NumberAnimation { to: 1; duration: 600 }
        }
      }
      Text {
        Layout.fillWidth: true
        readonly property bool bad: quickMonitorsRoot.refused
          || quickMonitorsRoot.monStatus.indexOf("fail") >= 0 || quickMonitorsRoot.monStatus.indexOf("No ") >= 0
        text: quickMonitorsRoot.draftDirty ? "Unapplied layout changes"
          : quickMonitorsRoot.revertLeft > 0
            ? (quickMonitorsRoot.refused ? "Keep or revert first · reverting in " : "Keep this layout? Reverting in ")
              + quickMonitorsRoot.revertLeft + "s"
          : quickMonitorsRoot.monStatus && quickMonitorsRoot.monStatus !== "ok" ? quickMonitorsRoot.monStatus
          : quickMonitorsRoot.builtinOnly ? "Only the built-in display is connected"
          : "Layout matches your displays · drag to arrange"
        color: bad ? Style.red : Style.m3onSurfaceVariant
        font.pixelSize: root.fontPx(9); font.family: root.uiSans; elide: Text.ElideRight
      }
      Menu.MenuPill {
        visible: quickMonitorsRoot.draftDirty || quickMonitorsRoot.revertLeft > 0
        fontScale: root.uiFontScale
        label: "Revert"
        onClicked: quickMonitorsRoot.draftDirty ? (quickMonitorsRoot.draft = ({})) : quickMonitorsRoot.revertLayout("Reverted")
      }
      Menu.MenuPill {
        visible: quickMonitorsRoot.draftDirty || quickMonitorsRoot.revertLeft > 0
        fontScale: root.uiFontScale
        bg: Style.m3primary; fg: Style.m3onPrimary
        numeric: true
        label: quickMonitorsRoot.draftDirty ? "Apply" : "Keep " + quickMonitorsRoot.revertLeft + "s"
        onClicked: quickMonitorsRoot.draftDirty ? quickMonitorsRoot.applyDraft() : quickMonitorsRoot.keepChange()
      }
    }
  }
}
