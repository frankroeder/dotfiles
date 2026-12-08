import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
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
    if (!u || quickBatteryRoot.batCharging || quickBatteryRoot.batPercentage < 0) return ""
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
  // Charge limit: firmware end/start thresholds + the saved value boot applies (asahi-charge-limit).
  // This Mac's SMC is CHLS: any end 10-99 holds, charging resumes at end - 5.
  // Read once per open (each open builds a new pane) and after a change — not polled: only this
  // script (or an SMC reset at boot) moves it. Busy through that read, so a quick second click
  // steps from the new value.
  property int limitEnd: -1
  property int limitStart: -1
  property int limitDesired: -1
  property string limitMsg: ""
  property bool limitErr: false
  readonly property bool limitBusy: limitApply.running || limitProc.running
  // An apply takes ~60 ms: its "Applying…" line and the dimmed steppers flashed for two frames and moved the column.
  // Both show only once it has run for 400 ms.
  property bool limitSlow: false
  onLimitBusyChanged: if (limitBusy) limitSlowT.restart(); else { limitSlowT.stop(); limitSlow = false }
  readonly property bool limitDrift: limitEnd >= 0 && limitDesired >= 0 && limitDesired !== limitEnd
  readonly property string limitHint: {
    if (limitEnd < 0) return " "
    // On battery the limit waits for the charger (stepper and pills still show it): this line says how today is going
    // instead (idea: omarchy power panel usage, f3efe08).
    if (sinceUnplug !== "") return sinceUnplug
    if (limitEnd >= 100) return "No limit · charges to 100%"
    return (batHolding ? "Holding at " : "Stops at ") + limitEnd + "% · recharges below " + limitStart + "%"
  }
  function runLimit(args, msg) {
    if (limitApply.running) return
    limitMsg = msg
    limitErr = false
    limitApply.command = [root.binDir + "/asahi-charge-limit"].concat(args)
    limitApply.running = true
  }
  function setLimit(value) {
    const next = Math.max(60, Math.min(100, Math.round(value / 5) * 5))
    if (next !== limitEnd || limitDrift) runLimit([String(next)], "Applying " + next + "%…")
  }
  Process {
    id: limitProc
    command: [root.binDir + "/asahi-charge-limit", "status", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const d = JSON.parse(String(text || "").trim())
          quickBatteryRoot.limitEnd = Number(d.end)
          quickBatteryRoot.limitStart = Number(d.start)
          quickBatteryRoot.limitDesired = Number(d.desired)
        } catch (_) {}
      }
    }
  }
  Process {
    id: limitApply
    stderr: StdioCollector { id: limitErrOut }
    onExited: function(code) {
      quickBatteryRoot.limitErr = code !== 0
      quickBatteryRoot.limitMsg = code === 0 ? "" : (String(limitErrOut.text || "").trim() || ("Failed (exit " + code + ")"))
      if (code !== 0) limitMsgClear.restart()
      if (!limitProc.running) limitProc.running = true
      if (!batProc.running) batProc.running = true
    }
  }
  Timer { id: limitMsgClear; interval: 8000; onTriggered: quickBatteryRoot.limitMsg = "" }
  Timer { id: limitSlowT; interval: 400; onTriggered: quickBatteryRoot.limitSlow = quickBatteryRoot.limitBusy }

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
  // are the blue marks. The chip names the latest mark.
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
    return "Slept " + h + "h" + (m < 10 ? "0" : "") + m + "m · " + last.w.toFixed(2) + " W" + left
  }
  Process {
    id: sleepProc
    command: ["sh", "-c", "awk -v c=\"$(date -d '26 hours ago' '+%Y-%m-%d %H:%M:%S')\" " +
      "'$0 ~ / slept [0-9]+h[0-9]+m/ && substr($0, 1, 19) >= c' \"$1\"",
      "sh", (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/asahi/idle.log"]
    stdout: StdioCollector {
      onStreamFinished: quickBatteryRoot.sleepSpans = Watts.sleepSpans(text, Date.now())
    }
  }

  // What keeps the Mac awake (idea: serpantinum's inhibitor list): `asahi-idle why --json` on open and after each
  // chip click, never polled. Holds: stay-awake, windows inhibiting idle, logind blocks, portal holds (Firefox kept
  // three for hours), external display, failed suspend, audio that plays (chips beside the key facts).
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
    if (!histProc.running) histProc.running = true
    if (!sleepProc.running) sleepProc.running = true
    if (!holdsProc.running) holdsProc.running = true
  }
  Component.onCompleted: {
    root.paneSeed("battery", quickBatteryRoot)
    if (paneLive) { limitProc.running = true; histProc.running = true; sleepProc.running = true; holdsProc.running = true }
  }
  Component.onDestruction: root.paneKeep("battery", quickBatteryRoot, ["batIcon", "batStatus", "batClass", "batLines",
    "batTimeRemaining", "batHolding", "smcPower", "chargerV", "chargerA", "smcLoaded", "history", "rateHistory", "limitEnd", "limitStart",
    "limitDesired", "holds"])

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
            text: quickBatteryRoot.limitSlow && !quickBatteryRoot.limitErr && quickBatteryRoot.limitMsg !== ""
              ? quickBatteryRoot.limitMsg : quickBatteryRoot.limitHint
            color: Style.m3onSurfaceVariant; font.family: root.uiSans; font.pixelSize: root.fontPx(10)
          }
          // Charge limit: 60-100 in 5% steps, plus the 80 / 100 presets.
          Flow {
            Layout.fillWidth: true
            Layout.topMargin: 8
            spacing: 8
            Row {
              spacing: 4
              Pill {
                label: "−"
                enabled: !quickBatteryRoot.limitBusy && quickBatteryRoot.limitEnd > 60
                opacity: quickBatteryRoot.limitEnd > 60 && !quickBatteryRoot.limitSlow ? 1 : 0.4
                onClicked: quickBatteryRoot.setLimit(quickBatteryRoot.limitEnd - 5)
              }
              Text {
                width: Math.round(root.fontPx(13) * 3.4)
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignHCenter
                text: quickBatteryRoot.limitEnd < 0 ? "—" : quickBatteryRoot.limitEnd + "%"
                color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(13); font.weight: Font.DemiBold
              }
              Pill {
                label: "+"
                enabled: !quickBatteryRoot.limitBusy && quickBatteryRoot.limitEnd >= 0 && quickBatteryRoot.limitEnd < 100
                opacity: quickBatteryRoot.limitEnd >= 0 && quickBatteryRoot.limitEnd < 100 && !quickBatteryRoot.limitSlow ? 1 : 0.4
                onClicked: quickBatteryRoot.setLimit(quickBatteryRoot.limitEnd + 5)
              }
            }
            Pill {
              icon: "󰁾"; label: "Hold 80%"; selected: quickBatteryRoot.limitEnd === 80
              enabled: !quickBatteryRoot.limitBusy && quickBatteryRoot.limitEnd >= 0
              onClicked: quickBatteryRoot.setLimit(80)
            }
            Pill {
              icon: "󰁹"; label: "Full 100%"; selected: quickBatteryRoot.limitEnd >= 100
              enabled: !quickBatteryRoot.limitBusy && quickBatteryRoot.limitEnd >= 0
              onClicked: quickBatteryRoot.setLimit(100)
            }
          }
          // Saved value (boot applies it) differs from the firmware, e.g. after an SMC reset.
          RowLayout {
            visible: quickBatteryRoot.limitDrift && !quickBatteryRoot.limitBusy
            spacing: 8
            Text {
              text: "Saved " + quickBatteryRoot.limitDesired + "%, battery has " + quickBatteryRoot.limitEnd + "%"
              color: Style.orange; font.family: root.uiSans; font.pixelSize: root.fontPx(10)
            }
            Pill {
              label: "Reapply"
              onClicked: quickBatteryRoot.runLimit(["apply"], "Applying " + quickBatteryRoot.limitDesired + "%…")
            }
          }
          Text {
            Layout.fillWidth: true
            visible: quickBatteryRoot.limitErr && quickBatteryRoot.limitMsg !== ""   // errors only: a row that comes and goes moves the hero
            text: quickBatteryRoot.limitMsg
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: quickBatteryRoot.limitErr ? Style.red : Style.m3onSurfaceVariant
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
                color: Style.blue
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
      Chip {
        visible: quickBatteryRoot.lastSleep !== ""
        icon: "󰤄"; label: quickBatteryRoot.lastSleep
        bg: Style.m3secondaryContainer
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

    Rectangle {
      Layout.fillWidth: true
      visible: !quickBatteryRoot.smcLoaded || (quickBatteryRoot.smcPower || []).length > 0
      implicitHeight: smcCol.implicitHeight + 2 * Style.menuCardPad
      radius: Style.menuRadiusLg
      color: Style.m3container
      ColumnLayout {
        id: smcCol
        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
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
            Layout.fillWidth: true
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
          Layout.fillWidth: true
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
