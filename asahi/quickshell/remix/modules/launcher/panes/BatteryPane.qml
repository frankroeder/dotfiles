import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import "../../menu" as Menu
import "../../../"
import "../watts_overview.js" as Watts

// Battery pane: charge, health, power draw.
// `root` is the LauncherWindow (fontPx, uiFont/uiSans, launcherGeom, quickMode, quickPaneKey, binDir, ...).
// M3 look (caelestia Performance): hero card with a charge ring gauge, fact chips, key/value facts card.
Item {
  property var root
  id: quickBatteryRoot
  anchors.fill: parent

  property string batIcon: "󰁹"
  property string batStatus: ""
  // Until asahi-battery answers: the sysfs capacity it reports (UPower's display device read 4 % off); -1 = none (no "0%").
  FileView { id: capFile; path: "/sys/class/power_supply/macsmc-battery/capacity"; blockLoading: true; printErrors: false }
  property int batPercentage: { const v = parseInt(capFile.text()); return Number.isFinite(v) ? v : -1 }
  property var batClass: []
  property var batLines: []
  property string batTimeRemaining: ""
  property bool batHolding: false
  property var smcPower: []
  // Charger input from the SMC (asahi-temperature volts / amps); NaN until read.
  property real chargerV: NaN
  property real chargerA: NaN
  // Last 24 h of charge, oldest first ({t: unix s, v: %}): UPower's own history, one D-Bus call per open.
  property var history: []
  property var unplug: null   // { t, v }: when and at what level the battery took over (UPower history, read on open)
  readonly property string sinceUnplug: {
    const u = quickBatteryRoot.unplug
    // onBattery: a drain to the limit discharges on the charger (UPower logs that as discharging too).
    if (!u || !UPower.onBattery || quickBatteryRoot.batCharging || quickBatteryRoot.batPercentage < 0) return ""
    const m = Math.max(0, Math.round((Date.now() / 1000 - u.t) / 60))
    const drop = Math.round(u.v - quickBatteryRoot.batPercentage)
    return "On battery " + (m >= 60 ? Math.floor(m / 60) + "h " + (m % 60) + "m" : m + "m") + (drop > 0 ? " · used " + drop + "%" : "")
  }
  // Battery draw over the same 24 h ({t, w}; 0 while charging / holding): UPower's "rate" history, same call.
  property var rateHistory: []
  // 15-min means, held through empty bins (UPower logs a rate only when it changes); -1 = before the first sample.
  readonly property var rateBins: {
    const n = 96, from = Date.now() / 1000 - 86400, sum = new Array(n).fill(0), cnt = new Array(n).fill(0)
    for (const p of quickBatteryRoot.rateHistory) {
      const i = Math.floor((p.t - from) / 900)
      if (i >= 0 && i < n) { sum[i] += p.w; cnt[i]++ }
    }
    const out = []
    let last = -1
    for (let i = 0; i < n; i++) { if (cnt[i]) last = sum[i] / cnt[i]; out.push(last) }
    return Watts.maskSleep(out, quickBatteryRoot.sleepSpans, from, 900)   // held across a sleep: not awake draw
  }
  readonly property real ratePeak: {
    let m = 0
    const bins = quickBatteryRoot.rateBins
    for (let i = 0; i < bins.length; i++) if (bins[i] > m) m = bins[i]
    const sleeps = quickBatteryRoot.sleeps || []
    for (let i = 0; i < sleeps.length; i++) if (sleeps[i].w > m) m = sleeps[i].w
    return m
  }
  // Placeholder rows until the first read so the facts card below does not jump.
  property bool smcLoaded: false

  readonly property var batDetailLines: {
    const lines = quickBatteryRoot.batLines || []
    return lines.filter(function(l) {
      if (!l) return false
      if (l.indexOf("Power:") === 0) return false
      if (l.indexOf("Time to ") === 0) return false
      return true
    })
  }
  // "Key: value | Key: value" tooltip lines → [{k, v}] pairs.
  function factPairs(lines) {
    const out = []
    for (let i = 0; i < (lines || []).length; i++) {
      const parts = lines[i].split("|")
      for (let j = 0; j < parts.length; j++) {
        const idx = parts[j].indexOf(":")
        if (idx <= 0) continue
        const k = parts[j].substring(0, idx).trim()
        const v = parts[j].substring(idx + 1).trim()
        // Mode is sysfs charge_behaviour: every mode, the active one in brackets ("[auto] inhibit-charge").
        const active = k === "Mode" ? /\[([^\]]+)\]/.exec(v) : null
        out.push({ k: k, v: active ? active[1] : v })
      }
    }
    return out
  }
  function factGlyph(key) {
    const g = { "Energy": "󱐋", "Design": "󰂎", "Health": "󰓙", "Cycles": "󰑐", "Temp": "󰔏", "Voltage": "󰚥", "Current": "󰢝",
      "Charge limits": "󰂅", "Mode": "󰒓", "AC online": "󰚥", "Input limit": "󰚥", "Model": "󰘚", "Mfg": "󰃭", "Power": "󱐋" }
    return g[key] || "󰋼"
  }
  readonly property var batChips: {
    const all = factPairs(quickBatteryRoot.batLines)
    return all.filter(function(f) { return ["Health", "Cycles", "Power", "Temp"].indexOf(f.k) >= 0 })
  }
  // The chip row already shows Health / Cycles / Power / Temp.
  readonly property var batFacts: {
    const chipKeys = quickBatteryRoot.batChips.map(function(f) { return f.k })
    return factPairs(quickBatteryRoot.batDetailLines).filter(function(f) { return f.k.indexOf("Time") !== 0 && chipKeys.indexOf(f.k) < 0 })
  }
  readonly property bool batCharging: (quickBatteryRoot.batClass || []).indexOf("charging") >= 0
  function ringColor() {
    if (quickBatteryRoot.batCharging) return Style.green   // charging = green everywhere (bar chip, Bluetooth pane)
    if (quickBatteryRoot.batPercentage < 0) return Style.m3onSurfaceVariant
    if (quickBatteryRoot.batPercentage < 20) return Style.red
    return Style.green
  }

  function batColor() {
    const cls = quickBatteryRoot.batClass || []
    if (cls.indexOf("critical") >= 0) return Style.red
    if (cls.indexOf("warning") >= 0) return Style.orange
    if (cls.indexOf("charging") >= 0) return Style.green
    return Style.green
  }
  function parseBattery(jsonText) {
    try {
      const data = JSON.parse((jsonText || "").trim())
      quickBatteryRoot.batPercentage = Number(data.percentage) || 0
      quickBatteryRoot.batClass = data.class || []

      const text = data.text || "󰁹 —"
      const iconMatch = text.match(/^(.+?)\s+\d+%/)
      quickBatteryRoot.batIcon = iconMatch ? iconMatch[1].trim() : "󰁹"

      const raw = (data.tooltip || "").split("\n").filter(function(line) { return line.length > 0 })
      const statusMatch = (raw[0] || "").match(/\(([^)]+)\)/)
      quickBatteryRoot.batStatus = statusMatch ? statusMatch[1] : ""

      quickBatteryRoot.batLines = raw.slice(1)
      const time = quickBatteryRoot.batLines.find(function(line) { return line.indexOf("Time") === 0 })
      quickBatteryRoot.batTimeRemaining = time ? time.replace(/^Time[^:]*:\s*/, "") : ""
      quickBatteryRoot.batHolding = !!data.holding
    } catch (_) {}
  }

  Process {
    id: batProc
    command: ["bash", root.binDir + "/asahi-battery"]
    stdout: StdioCollector { onStreamFinished: quickBatteryRoot.parseBattery(text) }
  }
  Process {
    id: smcProc
    command: [root.binDir + "/asahi-temperature", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const data = JSON.parse(String(text || "").trim() || "{}")
          quickBatteryRoot.smcPower = data.power || []
          const v = (data.volts || []).find(x => /charger/i.test(x.label))
          const a = (data.amps || []).find(x => /ac input/i.test(x.label))
          quickBatteryRoot.chargerV = v ? Number(v.value) : NaN
          quickBatteryRoot.chargerA = a ? Number(a.value) : NaN
        } catch (e) { quickBatteryRoot.smcPower = [] }
        quickBatteryRoot.smcLoaded = true
      }
    }
  }
  // Charge limit = UPower's (Aurora: the only writer of the SMC thresholds; 75-80 % from its hwdb, state kept by UPower).
  // EnableChargeThreshold needs no password in the active session. Read once per open and after a change, not polled.
  // limitEnd / limitStart = what holds now (100 = no limit), limitHold = the end UPower would hold at.
  property int limitEnd: -1
  property int limitStart: -1
  property int limitHold: 80
  property string limitMsg: ""
  // The SMC hold only stops charging: above the limit the battery stayed there on the charger (99 % for hours). Aurora's
  // macsmc offers charge_behaviour `auto-discharge` (drain on the charger down to the limit, then hold; not in UPower):
  // Hold sets it, Full sets `auto`. Wheel writes it (udev rule, `./install.sh asahi-charge-limit`). "" = no such mode.
  readonly property string behaviourPath: "/sys/class/power_supply/macsmc-battery/charge_behaviour"
  property string limitMode: ""
  readonly property bool limitBusy: limitApply.running || limitProc.running
  readonly property string limitHint: {
    if (limitEnd < 0) return " "
    // On battery the limit waits for the charger (the pills still show it): this line says how today is going
    // instead (idea: omarchy power panel usage, f3efe08).
    if (sinceUnplug !== "") return sinceUnplug
    if (limitEnd >= 100) return "No limit · charges to 100%"
    if (limitMode !== "" && batPercentage > limitEnd) return limitMode === "auto-discharge"
      ? "Draining to " + limitEnd + "% on the charger" : "Above the limit, not draining · Hold drains to " + limitEnd + "%"
    return (batHolding ? "Holding at " : "Stops at ") + limitEnd + "% · recharges below " + limitStart + "%"
  }
  readonly property string upowerBat: "d=$(upower -e | grep -m1 /battery_) || exit 1; busctl --system --json=short "
  function setLimit(on) {
    // Hold again while the mode is not auto-discharge yet = only the drain is missing.
    if (limitBusy || limitEnd < 0 || on === (limitEnd < 100) && (!on || limitMode === "" || limitMode === "auto-discharge")) return
    limitMsg = ""
    limitApply.command = ["sh", "-c", upowerBat + 'call org.freedesktop.UPower "$d" org.freedesktop.UPower.Device EnableChargeThreshold b ' + on
      + ' && { ! grep -q auto-discharge "$1" || { echo ' + (on ? "auto-discharge" : "auto") + ' >"$1"; } 2>/dev/null'
      + ' || { echo "Limit set, but charge_behaviour is not writable: ./install.sh asahi-charge-limit" >&2; exit 1; }; }', "sh", behaviourPath]
    limitApply.running = true
  }
  Process {
    id: limitProc
    command: ["sh", "-c", quickBatteryRoot.upowerBat + 'get-property org.freedesktop.UPower "$d" org.freedesktop.UPower.Device '
      + "ChargeThresholdEnabled ChargeEndThreshold ChargeStartThreshold | jq -sc 'map(.data)'; cat \"$1\" 2>/dev/null || true",
      "sh", quickBatteryRoot.behaviourPath]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const lines = String(text || "").trim().split("\n")
          const d = JSON.parse(lines[0])   // [enabled, end, start]
          quickBatteryRoot.limitHold = Number(d[1])
          quickBatteryRoot.limitEnd = d[0] ? Number(d[1]) : 100
          quickBatteryRoot.limitStart = d[0] ? Number(d[2]) : 100
          // "[auto] inhibit-charge force-discharge auto-discharge": the bracketed one is active.
          const m = /auto-discharge/.test(lines[1] || "") ? /\[([^\]]+)\]/.exec(lines[1]) : null
          quickBatteryRoot.limitMode = m ? m[1] : ""
        } catch (_) {}
      }
    }
  }
  Process {
    id: limitApply
    stderr: StdioCollector { id: limitErrOut }
    onExited: function(code) {
      quickBatteryRoot.limitMsg = code === 0 ? "" : (String(limitErrOut.text || "").trim() || ("Failed (exit " + code + ")"))
      if (code !== 0) limitMsgClear.restart()
      if (!limitProc.running) limitProc.running = true
      if (!batProc.running) batProc.running = true
    }
  }
  // Low Power = the Power Saver profile (Aurora's power-profiles-daemon; the kernel caps the performance cores); off =
  // Balanced. Performance is not offered: measured the same as Balanced on this Mac (2026-12-10). "" = no daemon: no pill.
  property string profile: ""
  Process {
    id: profProc
    command: ["powerprofilesctl", "get"]
    stdout: StdioCollector { onStreamFinished: quickBatteryRoot.profile = String(text || "").trim() }
  }
  Process { id: profApply; onExited: if (!profProc.running) profProc.running = true }
  function setProfile(p) {
    if (profApply.running || p === profile) return
    profApply.command = ["powerprofilesctl", "set", p]
    profApply.running = true
  }
  // Shown in the hint line while the pill is hovered.
  readonly property string profileHint: "CPU capped at 2.4 of 3.5 GHz · fewer animations"
  property string profileTip: ""
  Timer { id: limitMsgClear; interval: 8000; onTriggered: quickBatteryRoot.limitMsg = "" }

  Process {
    id: histProc
    command: ["sh", "-c", "d=$(upower -e | grep -m1 /battery_) || exit 1; for k in charge rate; do busctl --system --json=short call "
      + "org.freedesktop.UPower \"$d\" org.freedesktop.UPower.Device GetHistory suu $k 86400 240 || echo '{}'; done"]   // a line per call
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const lines = String(text || "").trim().split("\n")
          const rows = i => ((JSON.parse(lines[i] || "{}").data || [])[0] || []).slice().reverse()
          // Value-0 rows are UPower markers (one per daemon start): plotted, the line dived to 0 % and back.
          const ch = rows(0).filter(r => r[1] > 0)
          quickBatteryRoot.history = ch.map(r => ({ t: r[0], v: r[1] }))
          // Since the unplug: the oldest row of the newest discharging run (state 2), its time and level. UPower's newest
          // row can be state 0 (unknown, a fresh reading): skipped.
          let i = ch.length - 1
          while (i > 0 && ch[i][2] === 0) i--
          while (i > 0 && ch[i][2] === 2 && ch[i - 1][2] === 2) i--
          quickBatteryRoot.unplug = i >= 0 && ch[i][2] === 2 ? { t: ch[i][0], v: ch[i][1] } : null
          // State 2 = discharging; a 0 W discharging row is the same daemon marker (it pulled 15-min means down).
          quickBatteryRoot.rateHistory = rows(1).filter(r => !(r[2] === 2 && r[1] === 0)).map(r => ({ t: r[0], w: r[2] === 2 ? r[1] : 0 }))
        } catch (e) { quickBatteryRoot.history = []; quickBatteryRoot.rateHistory = [] }
      }
    }
  }

  // Every logged sleep of the last day (idle.log) masks the draw line; the measured battery ones (≥ 30 min)
  // are the marks (blue s2idle, green deep). The Sleep card names the latest. The whole log feeds the per-mode watts.
  property var sleepAll: []
  property var sleepSpans: []
  readonly property var sleeps: Watts.sleepMarks(sleepSpans)
  readonly property string lastSleep: {
    const s = (quickBatteryRoot.sleeps || [])
    if (!s.length) return ""
    const last = s[s.length - 1]
    const mins = Math.round((last.t1 - last.t0) / 60)
    const h = Math.floor(mins / 60)
    const m = mins % 60
    // What the charge in the battery now lasts asleep at that draw (idea: omarchy's battery panel "Stand-by").
    const e = quickBatteryRoot.factPairs(quickBatteryRoot.batLines).find(f => f.k === "Energy")
    const hrs = e ? parseFloat(e.v) / last.w : NaN
    const left = !isFinite(hrs) ? "" : " · ~" + (hrs < 48 ? Math.round(hrs) + " h" : Math.round(hrs / 24) + " d") + " stand-by"
    return "last " + h + "h" + (m < 10 ? "0" : "") + m + "m · " + last.w.toFixed(2) + " W" + left
  }
  Process {
    id: sleepProc
    command: ["grep", "-h", " slept ", (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/asahi/idle.log"]
    stdout: StdioCollector {
      onStreamFinished: {
        quickBatteryRoot.sleepAll = Watts.sleepRows(text)
        quickBatteryRoot.sleepSpans = Watts.sleepSpans(text, Date.now())
      }
    }
  }
  // How deep this boot can sleep (`asahi-idle modes`, once per open: fixed within a boot) → the Sleep card.
  property var sleepMode: ({ kernel: "", steps: [], facts: [], idle: { source: "", battery: [], ac: [] } })
  // One colour per mode everywhere (graph marks, rails, dots): s2idle blue, deep green. Deep listed but not used: orange.
  function modeColor(name) { return name === "deep" ? Style.green : name === "s2idle" ? Style.blue : Style.m3onSurfaceVariant }
  function stepColor(s) {
    if (s.state === "offered" && s.name === "deep") return Style.orange
    return s.state === "off" ? Style.m3onSurfaceVariant : modeColor(s.name)
  }
  // The full charge (asahi-battery "Energy: now / full") is the base of %/h.
  readonly property real fullWh: {
    const e = factPairs(batLines).find(f => f.k === "Energy")
    return e ? parseFloat(e.v.split("/")[1]) : NaN
  }
  readonly property var modeStats: Watts.modeStats(sleepAll, fullWh)
  readonly property string curMode: (sleepMode.steps.find(s => s.state === "on") || {}).name || ""
  readonly property var idleHold: Watts.idleHolds(holds)
  function since(t) { return new Date(t * 1000).toLocaleDateString(Qt.locale("en_US"), "MMM d") }
  // Sleep card rows: what each mode measured ("1.49 W · 2.7 %/h") and the idle steps of the power source now (idle never
  // sleeps), paused by a hold (stay-awake / idle inhibitors).
  function statLine(name) {
    const m = quickBatteryRoot.modeStats[name]
    return m ? m.w.toFixed(2) + " W · " + m.pctH.toFixed(1) + " %/h" : ""
  }
  function holdText(list) { return list.length === 1 ? list[0] : list.length + " holds" }
  readonly property var idleNow: {
    const idle = sleepMode.idle || {}
    return idle[idle.source] || []
  }
  // Ledger: a row per mode (W, %/h, sleeps measured) and a row per power source (when each idle step fires).
  readonly property var idleCols: ["saver", "dim", "lock", "off"]
  function idleCell(source, name) {
    const s = ((sleepMode.idle || {})[source] || []).find(x => x.name === name)
    return s ? s.at : "—"
  }
  function idlePaused(source) { return (sleepMode.idle || {}).source === source && idleHold.all.length > 0 }
  // Bars: the idle steps of both sources on one time axis (to a bit past the later lock), each step a segment; the
  // modes on one watt axis (0–4 W): a tick per measured sleep, the bar to the time-weighted mean.
  readonly property real idleAxis: {
    const idle = sleepMode.idle || {}
    const ends = (idle.battery || []).concat(idle.ac || []).map(s => s.t)
    return ends.length ? Math.max.apply(null, ends) * 1.15 : 1
  }
  readonly property real wattAxis: 4
  function idleSegments(source) {
    const steps = ((sleepMode.idle || {})[source] || [])
    const now = (sleepMode.idle || {}).source === source
    const out = [{ name: "", at: "", t0: 0, t1: steps.length ? steps[0].t : 0 }]
    for (let i = 0; i < steps.length; i++)
      out.push({ name: steps[i].name, at: steps[i].at, t0: steps[i].t, t1: i + 1 < steps.length ? steps[i + 1].t : idleAxis,
        paused: now && idleHold.all.length > 0 })
    return out
  }
  function segColor(seg) {
    if (seg.paused && seg.name) return Qt.alpha(Style.orange, 0.25)
    return ({ saver: Qt.alpha(Style.mauve, 0.35), dim: Qt.alpha(Style.yellow, 0.35), lock: Qt.alpha(Style.m3onSurfaceVariant, 0.35),
      off: Qt.alpha(Style.m3onSurfaceVariant, 0.35) })[seg.name] || Style.menuMeterTrack
  }
  Process {
    id: sleepModeProc
    command: [root.binDir + "/asahi-idle", "modes"]
    stdout: StdioCollector { onStreamFinished: quickBatteryRoot.sleepMode = Watts.sleepModes(text) }
  }

  // What keeps the Mac awake (idea: serpantinum's inhibitor list): `asahi-idle why --json` on open and after each
  // chip click, never polled. Holds: stay-awake, windows inhibiting idle, logind blocks, portal holds (Firefox kept
  // three for hours) (chips beside the key facts).
  property var holds: []
  Process {
    id: holdsProc
    command: [root.binDir + "/asahi-idle", "why", "--json"]
    stdout: StdioCollector {
      onStreamFinished: { try { quickBatteryRoot.holds = JSON.parse(text.trim() || "[]") } catch (e) { quickBatteryRoot.holds = [] } }
    }
  }
  Timer { id: holdsAgain; interval: 700; onTriggered: if (!holdsProc.running) holdsProc.running = true }
  function releaseHold(h) {
    if (h.kind === "window") { root.focusWindowAfterClose(h.address); return }
    if (h.kind === "portal") Quickshell.execDetached([root.binDir + "/asahi-idle", "release", h.sender])
    // "turn off", never toggle: a timed hold that ran out while the chip showed came back open-ended.
    else if (h.kind === "stay-awake") Quickshell.execDetached([root.binDir + "/asahi-stay-awake", "off"])
    holdsAgain.restart()
  }

  // Awake draw is the orange line. Sleep watts are the blue marks. No catalog idle band.
  readonly property var dayDraw: Watts.dayDraw(rateBins)
  readonly property string drawCaption: {   // the draw's own peak: ratePeak also holds the sleep marks
    const d = quickBatteryRoot.dayDraw
    if (!d) return ""
    return "draw ≤ " + d.max.toFixed(d.max < 10 ? 1 : 0) + " · avg " + d.avg.toFixed(1) + " W"
  }
  readonly property string sleepCaption: Watts.sleepLabel(sleeps)

  readonly property bool paneLive: root.shouldShow && root.quickMode && root.quickPaneKey === "battery"
  onPaneLiveChanged: if (paneLive) {
    if (!limitProc.running) limitProc.running = true
    if (!profProc.running) profProc.running = true
    if (!histProc.running) histProc.running = true
    if (!sleepProc.running) sleepProc.running = true
    if (!holdsProc.running) holdsProc.running = true
    if (!sleepModeProc.running) sleepModeProc.running = true
  }
  Component.onCompleted: {
    root.paneSeed("battery", quickBatteryRoot)
    if (paneLive) {
      limitProc.running = true; histProc.running = true; sleepProc.running = true; holdsProc.running = true
      profProc.running = true
      sleepModeProc.running = true
    }
  }
  Component.onDestruction: root.paneKeep("battery", quickBatteryRoot, ["profile", "batIcon", "batStatus", "batClass", "batLines",
    "batTimeRemaining", "batHolding", "smcPower", "chargerV", "chargerA", "smcLoaded", "history", "rateHistory", "limitEnd", "limitStart",
    "limitHold", "holds", "sleepMode"])

  Timer {
    interval: 3000
    running: quickBatteryRoot.paneLive
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      if (!batProc.running) batProc.running = true
      if (!smcProc.running) smcProc.running = true
    }
  }

  component Chip: Menu.MenuChip { fontScale: root.uiFontScale }
  component Pill: Menu.MenuPill { fontScale: root.uiFontScale }

  ColumnLayout {
    anchors.fill: parent
    spacing: 12

    // Hero: charge ring, state, time estimate, charge-cap pills.
    Rectangle {
      Layout.fillWidth: true
      implicitHeight: heroRow.implicitHeight + 2 * Style.menuHeroPad
      radius: Style.menuPaneRadius
      color: Style.m3container
      RowLayout {
        id: heroRow
        anchors.fill: parent
        anchors.margins: Style.menuHeroPad
        spacing: Style.menuHeroGap
        Menu.MenuHudDial {
          Layout.preferredWidth: Math.round(100 * root.uiFontScale); Layout.preferredHeight: Layout.preferredWidth
          value: Math.max(0, quickBatteryRoot.batPercentage)
          accent: quickBatteryRoot.ringColor()
          marker: quickBatteryRoot.limitEnd > 0 && quickBatteryRoot.limitEnd < 100 ? quickBatteryRoot.limitEnd : -1
          label: "Battery"
          icon: quickBatteryRoot.batIcon
          fontFamily: root.uiFont
          labelFamily: root.uiSans
        }
        ColumnLayout {
          Layout.fillWidth: true
          spacing: 4
          RowLayout {
            spacing: 12
            Menu.MenuFadeText {
              text: quickBatteryRoot.batPercentage < 0 ? "—" : quickBatteryRoot.batPercentage + "%"
              color: quickBatteryRoot.ringColor()
              font.family: root.uiSans; font.pixelSize: root.fontPx(30); font.weight: Font.DemiBold
              font.variableAxes: Style.opsz(root.fontPx(30))
            }
            Text {
              visible: quickBatteryRoot.batStatus !== ""
              text: quickBatteryRoot.batStatus
              color: quickBatteryRoot.batColor()
              font.family: root.uiSans; font.pixelSize: root.fontPx(14); font.weight: Font.Medium
              Layout.alignment: Qt.AlignBaseline
            }
          }
          Text {   // laid out until the first read (batStatus "")
            visible: quickBatteryRoot.batStatus === "" || quickBatteryRoot.batTimeRemaining !== "" && quickBatteryRoot.batTimeRemaining !== "n/a"
            text: quickBatteryRoot.batStatus === "" ? " "
              : (quickBatteryRoot.batCharging ? "Time to full  " : "Time remaining  ") + quickBatteryRoot.batTimeRemaining
            color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(12)
          }
          Text {
            Layout.fillWidth: true
            elide: Text.ElideRight
            text: quickBatteryRoot.profileTip || quickBatteryRoot.limitHint
            color: Style.m3onSurfaceVariant; font.family: root.uiSans; font.pixelSize: root.fontPx(10)
          }
          // Charge limit (UPower: hold or full), then Low Power: a pill like them (as a facts-row chip it did not read as a
          // button, his call 2026-12-10).
          Flow {
            Layout.fillWidth: true
            Layout.topMargin: 8
            spacing: 8
            Pill {
              icon: "󰁾"; label: "Hold " + quickBatteryRoot.limitHold + "%"
              selected: quickBatteryRoot.limitEnd >= 0 && quickBatteryRoot.limitEnd < 100
              enabled: !quickBatteryRoot.limitBusy && quickBatteryRoot.limitEnd >= 0
              onClicked: quickBatteryRoot.setLimit(true)
            }
            Pill {
              icon: "󰁹"; label: "Full 100%"; selected: quickBatteryRoot.limitEnd >= 100
              enabled: !quickBatteryRoot.limitBusy && quickBatteryRoot.limitEnd >= 0
              onClicked: quickBatteryRoot.setLimit(false)
            }
            // Low Power: click toggles, yellow while on (the bar's dot); hover = what it does, in the hint line above.
            Pill {
              readonly property bool on: quickBatteryRoot.profile === "power-saver"
              visible: quickBatteryRoot.profile !== ""
              icon: "󰌪"; label: "Low Power"
              bg: on ? Qt.alpha(Style.yellow, 0.3) : Style.m3containerHigh
              border.width: on ? 1 : 0
              border.color: Qt.alpha(Style.yellow, 0.6)
              enabled: !profApply.running
              onClicked: quickBatteryRoot.setProfile(on ? "balanced" : "power-saver")
              HoverHandler { onHoveredChanged: quickBatteryRoot.profileTip = hovered ? quickBatteryRoot.profileHint : "" }
            }
          }
          Text {
            Layout.fillWidth: true
            visible: quickBatteryRoot.limitMsg !== ""   // errors only: a row that comes and goes moves the hero
            text: quickBatteryRoot.limitMsg
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: Style.red
            font.family: root.uiSans; font.pixelSize: root.fontPx(10)
          }
        }
        // Last 24 h of charge (UPower history): where the day's energy went, with the hold limit as a hairline.
        Item {
          visible: quickBatteryRoot.history.length > 1
          Layout.preferredWidth: Math.round(150 * root.uiFontScale)
          Layout.fillHeight: true
          RowLayout {
            id: histHead
            anchors { left: parent.left; right: parent.right; top: parent.top }
            spacing: 8
            Text {
              text: "Last 24 h"
              color: Style.m3onSurfaceVariant
              font.family: root.uiSans; font.pixelSize: root.fontPx(10); font.weight: Font.Medium
              Layout.alignment: Qt.AlignTop
            }
            ColumnLayout {
              Layout.fillWidth: true
              spacing: 0
              Text {
                visible: quickBatteryRoot.drawCaption !== ""
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignRight
                text: quickBatteryRoot.drawCaption
                color: Style.orange
                font.family: root.uiSans; font.features: Style.fontTabular; font.pixelSize: root.fontPx(9)
              }
              Text {
                visible: quickBatteryRoot.sleepCaption !== ""
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                text: quickBatteryRoot.sleepCaption
                color: Style.blue
                font.family: root.uiSans; font.features: Style.fontTabular; font.pixelSize: root.fontPx(9)
              }
            }
          }
          Item {
            id: plot
            anchors { left: parent.left; right: parent.right; top: histHead.bottom; topMargin: 6; bottom: axis.top; bottomMargin: 4 }
            // Points in plot px: x = age over 24 h (left = 24 h ago), y = charge %.
            readonly property var pts: {
              const now = Date.now() / 1000
              return quickBatteryRoot.history.map(p => Qt.point(Math.round(plot.width * Math.max(0, 1 - (now - p.t) / 86400)),
                Math.round(plot.height * (1 - p.v / 100))))
            }
            readonly property var ratePts: {   // steps: each bin flat across its 15 min
              const bins = quickBatteryRoot.rateBins, top = Math.max(1, quickBatteryRoot.ratePeak), out = []
              for (let i = 0; i < bins.length; i++) {
                if (bins[i] < 0) continue
                const y = Math.round(plot.height * (1 - bins[i] / top))
                out.push(Qt.point(Math.round(plot.width * i / bins.length), y), Qt.point(Math.round(plot.width * (i + 1) / bins.length), y))
              }
              return out
            }
            // Measured sleep, same watt scale as the orange draw. Each bar is one sleep.
            readonly property var sleepBars: {
              const now = Date.now() / 1000
              const from = now - 86400
              const top = Math.max(1, quickBatteryRoot.ratePeak)
              const bars = []
              for (const s of quickBatteryRoot.sleeps || []) {
                const a = Math.max(s.t0, from)
                const b = Math.min(s.t1, now)
                if (b <= a || !(s.w > 0)) continue
                bars.push({
                  mode: s.mode,
                  x: Math.round(plot.width * (a - from) / 86400),
                  w: Math.max(2, Math.round(plot.width * (b - a) / 86400)),
                  y: Math.round(plot.height * (1 - Math.min(s.w, top) / top))
                })
              }
              return bars
            }
            Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Style.menuHairline }
            Repeater {
              model: plot.sleepBars
              delegate: Rectangle {
                required property var modelData
                x: modelData.x
                y: modelData.y
                width: modelData.w
                height: 2
                color: quickBatteryRoot.modeColor(modelData.mode)
              }
            }
            Rectangle {   // hold limit
              visible: quickBatteryRoot.limitEnd > 0 && quickBatteryRoot.limitEnd < 100
              anchors { left: parent.left; right: parent.right }
              y: Math.round(plot.height * (1 - quickBatteryRoot.limitEnd / 100))
              height: 1
              color: Qt.alpha(Style.m3onSurfaceVariant, 0.35)
            }
            Shape {
              anchors.fill: parent
              preferredRendererType: Shape.CurveRenderer
              ShapePath {
                strokeWidth: 0
                strokeColor: "transparent"
                fillColor: Qt.alpha(quickBatteryRoot.ringColor(), 0.16)
                PathPolyline {
                  path: plot.pts.length < 2 ? [] : [Qt.point(plot.pts[0].x, plot.height)].concat(plot.pts)
                    .concat([Qt.point(plot.pts[plot.pts.length - 1].x, plot.height)])
                }
              }
              ShapePath {
                strokeWidth: 2
                strokeColor: quickBatteryRoot.ringColor()
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathPolyline { path: plot.pts }
              }
              ShapePath {   // battery draw (W), own scale
                strokeWidth: quickBatteryRoot.dayDraw ? 1.25 : 0
                strokeColor: quickBatteryRoot.dayDraw ? Qt.alpha(Style.orange, 0.8) : "transparent"
                fillColor: "transparent"
                joinStyle: ShapePath.RoundJoin
                PathPolyline { path: plot.ratePts.length < 2 ? [] : plot.ratePts }
              }
            }
          }
          RowLayout {
            id: axis
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            Text { text: "−24 h"; color: Style.m3onSurfaceVariant; font.family: root.uiSans; font.pixelSize: root.fontPx(9) }
            Item { Layout.fillWidth: true }
            Text { text: "now"; color: Style.m3onSurfaceVariant; font.family: root.uiSans; font.pixelSize: root.fontPx(9) }
          }
        }
      }
    }

    // Key facts as chips. A Flow, not a RowLayout: a RowLayout's minimum is the chip sum, and with two holds it widened the
    // whole pane past the card (graph, SMC values and fact values cut off at the right).
    Flow {
      Layout.fillWidth: true
      spacing: 8
      visible: quickBatteryRoot.batChips.length > 0
      Repeater {
        model: quickBatteryRoot.batChips
        delegate: Chip {
          required property var modelData
          required property int index
          icon: quickBatteryRoot.factGlyph(modelData.k)
          numeric: true   // Power / Temp tick every 3 s
          // Apple's yardstick (80 % of design capacity at 1000 cycles; service below 80 %): orange within reach of it.
          // real, not int: a missing sysfs value ("n/a") stays NaN and reads as is (an int made it "Health 0%" in orange).
          readonly property real ref: modelData.k === "Health" ? parseInt(modelData.v) : modelData.k === "Cycles" ? parseInt(modelData.v) : NaN
          readonly property bool nearRef: modelData.k === "Health" ? ref < 85 : modelData.k === "Cycles" ? ref >= 900 : false
          label: isNaN(ref) ? modelData.k + " " + modelData.v.split(" (")[0]
            : modelData.k === "Health" ? "Health " + ref + "%" : "Cycles " + ref + "/1000"
          fg: nearRef ? Style.orange : Style.m3onSurface
          bg: nearRef ? Qt.alpha(Style.orange, 0.16) : index % 2 === 0 ? Style.m3secondaryContainer : Style.m3tertiaryContainer
        }
      }
      // Kept awake by: one small amber chip per hold after the facts (his ask: an indicator, not a card). A click runs
      // what helps where something can: show the window, release a portal hold, turn stay-awake off.
      Repeater {
        model: quickBatteryRoot.holds
        delegate: Chip {
          required property var modelData
          readonly property string act: ({ window: "show", portal: "release", "stay-awake": "turn off" })[modelData.kind] || ""
          icon: ({ window: "󰖯", portal: "󰖟", audio: "󰝚", external: "󰍹", inhibitor: "󰒲" })[modelData.kind] || "󰅶"
          label: (modelData.who || "") + (act ? " · " + act : "")
          bg: Qt.alpha(Style.orange, 0.2)
          clickable: act !== ""
          onClicked: quickBatteryRoot.releaseHold(modelData)
        }
      }
    }

    // SMC rails | how this boot sleeps, side by side: full width, the watts sat a pane away from their labels, and the
    // sleep properties as six chips / as a caption line under the chips read as jammed (2026-12-09).
    RowLayout {
      Layout.fillWidth: true
      Layout.fillHeight: false   // a layout in a layout fills by default: it took half of the facts card's height
      spacing: 12
      Rectangle {
        Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1
        visible: !quickBatteryRoot.smcLoaded || (quickBatteryRoot.smcPower || []).length > 0
        implicitHeight: smcCol.implicitHeight + 2 * Style.menuCardPad
        radius: Style.menuRadiusLg
        color: Style.m3container
        ColumnLayout {
          id: smcCol
          anchors.fill: parent
          anchors.margins: Style.menuCardPad
          // 6 between the rows (8 under the title): with the Charger Input row the facts card below scrolled 10 px.
          spacing: 6
          RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: 2
            spacing: 10
            Menu.MenuGlyphTile { glyph: "󰓅"; fontScale: root.uiFontScale }
            Text {
              Layout.fillWidth: true
              text: "SMC Power"
              color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(13); font.weight: Font.DemiBold
            }
          }
          Repeater {
            model: quickBatteryRoot.smcLoaded ? quickBatteryRoot.smcPower : [{ label: " ", value: NaN }, { label: " ", value: NaN }, { label: " ", value: NaN }, { label: " ", value: NaN }]
            delegate: RowLayout {
              required property var modelData
              Layout.fillWidth: true; Layout.fillHeight: true
              spacing: 12
              Text {
                Layout.fillWidth: true
                text: modelData.label || ""
                color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(11); elide: Text.ElideRight
              }
              Text {
                text: isFinite(modelData.value) ? Number(modelData.value).toFixed(2) + " W" : "–"
                color: /heatpipe/i.test(modelData.label || "") ? Style.orange : Style.m3onSurface
                font.family: root.uiSans; font.features: Style.fontTabular; font.pixelSize: root.fontPx(12); font.weight: Font.DemiBold
              }
            }
          }
          // Charger input (SMC): the USB-C PD level the adapter negotiated (20 / 15 / 9 V) and what it draws.
          RowLayout {
            visible: quickBatteryRoot.smcLoaded && isFinite(quickBatteryRoot.chargerV)
            Layout.fillWidth: true; Layout.fillHeight: true
            spacing: 12
            Text {
              Layout.fillWidth: true
              text: "Charger Input"
              color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(11); elide: Text.ElideRight
            }
            Text {
              text: quickBatteryRoot.chargerV >= 1
                ? quickBatteryRoot.chargerV.toFixed(2) + " V · " + (isFinite(quickBatteryRoot.chargerA) ? quickBatteryRoot.chargerA.toFixed(2) : "–") + " A"
                : "unplugged"
              color: quickBatteryRoot.chargerV >= 1 ? Style.m3onSurface : Style.m3onSurfaceVariant
              font.family: root.uiSans; font.features: Style.fontTabular; font.pixelSize: root.fontPx(12); font.weight: Font.DemiBold
            }
          }
        }
      }

      // Sleep, one grid: per mode the ticks of its measured battery sleeps (≥ 30 min, 0–4 W) and their time-weighted mean
      // over the first two columns, W and %/h (units in the cells: no head row) in the last two; the idle table shares those columns; the kernel properties.
      Rectangle {
        Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1
        visible: quickBatteryRoot.sleepMode.steps.length > 0
        implicitHeight: sleepCol.implicitHeight + 2 * Style.menuCardPad
        radius: Style.menuRadiusLg
        color: Style.m3container
        ColumnLayout {
          id: sleepCol
          anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
          anchors.margins: Style.menuCardPad
          spacing: 6
          readonly property int firstW: Math.round(root.fontPx(11) * 6.2)
          readonly property int lastW: Math.round(root.fontPx(9) * 9.4)
          readonly property real colW: (width - firstW - 4 * 12) / 4   // the idle table's columns
          RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: 2
            spacing: 10
            Menu.MenuGlyphTile { glyph: "󰤄"; tint: quickBatteryRoot.modeColor(quickBatteryRoot.curMode); fontScale: root.uiFontScale }
            Text {
              text: "Sleep"
              color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(13); font.weight: Font.DemiBold
            }
            Text {   // the last measured sleep (was a chip beside the holds)
              Layout.fillWidth: true
              horizontalAlignment: Text.AlignRight
              text: quickBatteryRoot.lastSleep
              color: quickBatteryRoot.modeColor((quickBatteryRoot.sleeps[quickBatteryRoot.sleeps.length - 1] || {}).mode)
              font.family: root.uiSans; font.pixelSize: root.fontPx(10)
              elide: Text.ElideRight
            }
          }
          Repeater {
            model: quickBatteryRoot.sleepMode.steps
            delegate: RowLayout {
              id: modeRow
              required property var modelData
              readonly property var m: quickBatteryRoot.modeStats[modelData.name]
              readonly property color tint: quickBatteryRoot.stepColor(modelData)
              Layout.fillWidth: true
              spacing: 12
              Row {
                Layout.preferredWidth: sleepCol.firstW
                spacing: 7
                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  width: root.fontPx(8); height: width; radius: width / 2
                  color: modeRow.modelData.state === "on" ? modeRow.tint : "transparent"
                  border.width: modeRow.modelData.state === "on" ? 0 : 1.5
                  border.color: Qt.alpha(modeRow.tint, modeRow.modelData.state === "off" ? 0.5 : 1)
                }
                Text {
                  text: modeRow.modelData.name
                  color: modeRow.modelData.state === "off" ? Style.m3onSurfaceVariant : Style.m3onSurface
                  font.family: root.uiSans; font.pixelSize: root.fontPx(11)
                  font.weight: modeRow.modelData.state === "on" ? Font.DemiBold : Font.Medium
                }
              }
              Item {
                id: wbar
                Layout.fillWidth: true
                implicitHeight: root.fontPx(14)
                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width; height: 2; radius: 1
                  color: Style.menuMeterTrack
                }
                Repeater {   // one tick per sleep
                  model: modeRow.m ? modeRow.m.dots : []
                  delegate: Rectangle {
                    required property var modelData
                    x: Math.min(wbar.width - 2, modelData.w / quickBatteryRoot.wattAxis * wbar.width)
                    anchors.verticalCenter: parent.verticalCenter
                    width: 1.5; height: 8
                    color: Qt.alpha(modeRow.tint, 0.3)
                  }
                }
                Rectangle {   // mean
                  visible: !!modeRow.m
                  x: modeRow.m ? Math.min(1, modeRow.m.w / quickBatteryRoot.wattAxis) * wbar.width - 1.5 : 0
                  anchors.verticalCenter: parent.verticalCenter
                  width: 3; height: wbar.height; radius: 1.5
                  color: modeRow.tint
                }
              }
              Repeater {
                model: modeRow.m ? [modeRow.m.w.toFixed(2) + " W", modeRow.m.pctH.toFixed(1) + " %/h"] : [modeRow.modelData.note]
                delegate: Text {
                  required property string modelData
                  required property int index
                  Layout.preferredWidth: modeRow.m ? sleepCol.colW : 2 * sleepCol.colW + 12
                  horizontalAlignment: Text.AlignRight
                  text: modelData
                  color: modeRow.m ? Style.m3onSurface : modeRow.tint
                  font.family: root.uiSans; font.features: Style.fontTabular
                  font.pixelSize: root.fontPx(modeRow.m ? 11 : 10); font.weight: modeRow.m && index === 0 ? Font.DemiBold : Font.Normal
                }
              }
            }
          }
          RowLayout {   // watt axis
            Layout.fillWidth: true
            Layout.topMargin: -3
            spacing: 12
            Item { Layout.preferredWidth: sleepCol.firstW; implicitHeight: 1 }
            Item {
              Layout.fillWidth: true
              implicitHeight: root.fontPx(8) + 3
              Repeater {
                model: [0, 1, 2, 3, 4]
                delegate: Text {
                  required property int modelData
                  x: Math.max(0, Math.min(parent.width - width, modelData / 4 * parent.width - width / 2))
                  text: modelData + (modelData === 4 ? " W" : "")
                  color: Style.m3onSurfaceVariant
                  font.family: root.uiSans; font.features: Style.fontTabular; font.pixelSize: root.fontPx(8)
                }
              }
            }
            Text {
              Layout.preferredWidth: 2 * sleepCol.colW + 12
              horizontalAlignment: Text.AlignRight
              readonly property var m: quickBatteryRoot.modeStats[quickBatteryRoot.curMode]
              text: m ? m.n + " sleeps · 8 h ≈ " + Math.round(m.pctH * 8) + " %" : ""
              color: Style.m3onSurfaceVariant
              font.family: root.uiSans; font.pixelSize: root.fontPx(8)
            }
          }
          Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Style.menuHairline }
          GridLayout {
            Layout.fillWidth: true
            columns: 5
            columnSpacing: 12
            rowSpacing: 2
            Item { Layout.preferredWidth: sleepCol.firstW; Layout.maximumWidth: sleepCol.firstW; implicitHeight: 1 }
            Repeater {
              model: quickBatteryRoot.idleCols
              delegate: Menu.MenuCaption {
                required property string modelData
                Layout.fillWidth: true; Layout.preferredWidth: 1
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideNone
                text: modelData
                font.pixelSize: root.fontPx(8)
              }
            }
            Repeater {
              model: ["battery", "ac"]
              delegate: Text {
                required property string modelData
                required property int index
                readonly property bool now: (quickBatteryRoot.sleepMode.idle || {}).source === modelData
                Layout.row: 1 + index; Layout.column: 0
                Layout.preferredWidth: sleepCol.firstW; Layout.maximumWidth: sleepCol.firstW
                text: (modelData === "ac" ? "On AC" : "Battery") + (now ? "  ·  now" : "")
                color: now ? Style.m3onSurface : Style.m3onSurfaceVariant
                font.family: root.uiSans; font.pixelSize: root.fontPx(11); font.weight: now ? Font.DemiBold : Font.Normal
              }
            }
            Repeater {
              model: 8
              delegate: Text {
                required property int index
                readonly property string source: index < 4 ? "battery" : "ac"
                readonly property bool now: (quickBatteryRoot.sleepMode.idle || {}).source === source
                readonly property string cell: quickBatteryRoot.idleCell(source, quickBatteryRoot.idleCols[index % 4])
                Layout.row: 1 + Math.floor(index / 4); Layout.column: 1 + index % 4
                Layout.fillWidth: true; Layout.preferredWidth: 1
                horizontalAlignment: Text.AlignRight
                text: cell
                color: quickBatteryRoot.idlePaused(source) ? Style.orange : now ? Style.m3onSurface : Style.m3onSurfaceVariant
                font.family: root.uiSans; font.features: Style.fontTabular; font.pixelSize: root.fontPx(11)
                font.weight: now ? Font.Medium : Font.Normal
              }
            }
          }
          Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Style.menuHairline }
          // key | value | key | value: the left value takes the slack (and elides), the rest keep their width.
          GridLayout {
            Layout.fillWidth: true
            columns: 4
            columnSpacing: 8
            rowSpacing: 3
            Repeater {
              model: quickBatteryRoot.sleepMode.facts
              delegate: Text {
                required property string modelData
                required property int index
                readonly property bool key: index % 2 === 0
                Layout.fillWidth: index % 4 === 1
                Layout.leftMargin: index % 4 === 2 ? 20 : 0
                Layout.alignment: key ? Qt.AlignLeft : Qt.AlignRight
                horizontalAlignment: Text.AlignRight
                text: modelData
                textFormat: Text.PlainText
                color: key ? Style.m3onSurfaceVariant : Style.m3onSurface
                font.family: Style.fontData; font.pixelSize: root.fontPx(9); font.weight: key ? Font.Normal : Font.Medium
                elide: Text.ElideRight
              }
            }
          }
        }
      }
    }

    // Facts card fills the rest: row gaps flex baseGap..2×baseGap with the rows centred,
    // and a pane too short for the rows scrolls.
    Rectangle {
      Layout.fillWidth: true
      Layout.fillHeight: true
      Layout.minimumHeight: 96
      radius: Style.menuRadiusLg
      color: Style.m3container
      Menu.MenuEmptyState {
        anchors.centerIn: parent
        visible: quickBatteryRoot.batFacts.length === 0
        quiet: true; fontScale: root.uiFontScale
        glyph: "󰁹"
        title: "Reading battery…"
      }
      Flickable {
        id: factFlick
        anchors.fill: parent
        anchors.margins: Style.menuCardPad
        clip: true
        contentHeight: factGrid.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: Menu.MenuScrollBar { id: factScroll }
        Menu.MenuEdgeFade { parent: factFlick; surface: Style.m3container; atTop: true; gutter: factScroll.width }
        Menu.MenuEdgeFade { parent: factFlick; surface: Style.m3container; gutter: factScroll.width }
        GridLayout {
          id: factGrid
          width: factFlick.width - (factScroll.overflow ? factScroll.implicitWidth + 4 : 0)
          y: Math.max(0, Math.round((factFlick.height - implicitHeight) / 2))
          columns: 2
          columnSpacing: 24
          readonly property int rowCount: Math.ceil(quickBatteryRoot.batFacts.length / 2)
          readonly property real rowH: children.reduce((m, c) => Math.max(m, c.implicitHeight), 0)
          rowSpacing: rowCount > 1 ? Math.floor(Math.min(2 * baseGap, Math.max(baseGap, (factFlick.height - rowH * rowCount) / (rowCount - 1)))) : baseGap
          readonly property int baseGap: Math.max(8, Math.round(root.fontPx(6)))
          Repeater {
            model: quickBatteryRoot.batFacts
            delegate: RowLayout {
              required property var modelData
              Layout.fillWidth: true
              spacing: 10
              Rectangle {
                width: Math.max(30, Math.round(root.fontPx(13) * 1.9)); height: width; radius: Style.menuRadiusMd
                color: Style.m3primaryContainer
                Text {
                  anchors.centerIn: parent; text: quickBatteryRoot.factGlyph(modelData.k); color: Style.m3primary
                  font.family: root.uiFont; font.pixelSize: root.fontPx(15)
                }
              }
              Text {
                Layout.preferredWidth: Math.round(root.fontPx(11) * 8.4)
                text: modelData.k; color: Style.m3onSurfaceVariant
                font.family: root.uiSans; font.pixelSize: root.fontPx(11); elide: Text.ElideRight
              }
              Text {
                Layout.fillWidth: true
                text: modelData.v; color: Style.m3onSurface
                font.family: root.uiSans; font.pixelSize: root.fontPx(12); font.weight: Font.Medium; elide: Text.ElideRight
              }
            }
          }
        }
      }
    }
  }
}
