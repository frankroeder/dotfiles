import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import QtQuick
import QtQuick.Layouts
import "../../"
import "../menu" as Menu
import "../launcher/quick_models.js" as QuickModels
import "../../services" as Services

Scope {
  id: root

  property bool visible: false
  property var osdScreen: null
  property string icon: ""
  property string label: ""
  property string value: ""
  property real percent: 0
  // The fill follows on a velocity-keeping spring: held volume keys retarget it every repeat without a restart.
  property real fillPct: percent
  Behavior on fillPct { enabled: !Style.reduceMotion && root.visible; Menu.MenuSpring {} }   // a fresh card starts at its value
  property color accent: Style.blueAlt
  property string pending: ""
  property bool showBar: true

  readonly property string binDir: Quickshell.env("HOME") + "/.dotfiles/asahi/bin"

  // Any change of the default output's volume or mute shows the card (headset buttons, an app, the bar wheel; ideas:
  // end-4, caelestia), not only our keys (they still ask over IPC: feedback at 0 / 100 %). A new default sink only
  // sets the baseline (no output-switch card: declined). Quiet while the launcher is open (Media pane sliders).
  property bool quietVolume: false
  readonly property var sink: Pipewire.defaultAudioSink
  PwObjectTracker { objects: root.sink ? [root.sink] : [] }
  property var seenSink: null
  property int seenVolume: -1
  property bool seenMuted: false
  // Only from a bound node (`ready`): a sink that just resolved (shell start, an output switch) reports volume 0
  // until PipeWire binds it, and the real value arriving read as a change (a "Volume N%" card each time). A device
  // route's volume (headphones, HDMI / DP, Bluetooth) can come after `ready`: the first 1.5 s of a sink only move
  // the baseline.
  property double settleUntil: 0
  function sinkMoved() {
    const a = root.sink && root.sink.ready ? root.sink.audio : null
    if (!a) return
    const vol = Math.round(a.volume * 100)
    const moved = root.seenSink === root.sink && (vol !== root.seenVolume || a.muted !== root.seenMuted)
      && Date.now() >= root.settleUntil
    const flipped = moved && a.muted !== root.seenMuted
    root.seenSink = root.sink
    root.seenVolume = vol
    root.seenMuted = a.muted
    if (moved) root.lastKey.volume = -1   // it moved: the next key reading is no "stuck" one
    if (moved && !root.quietVolume) {
      root.show("volume", root.sinkIcon(root.sink, a.muted), root.sinkName(root.sink), vol, a.muted ? "Muted" : vol + "%")
      if (flipped && !Style.reduceMotion) shake.restart()
    }
  }
  // Volume cards name the output the keys act on, with its kind's glyph (headphones, Bluetooth, display; the speakers
  // keep the level glyph) — the Media pane's labels (idea: omarchy's output-switch OSD + audio panel).
  function sinkName(node) { return node ? QuickModels.nodeLabel(node) : "Volume" }
  function sinkIcon(node, muted) {
    const g = QuickModels.sinkGlyph(node)
    return muted ? "󰖁" : g === "󰓃" ? "󰕾" : g
  }
  onSinkChanged: { root.settleUntil = Date.now() + 1500; root.sinkMoved() }
  Connections {
    target: root.sink
    function onReadyChanged() { root.sinkMoved() }   // the baseline, once bound
  }
  Connections {
    target: root.sink ? root.sink.audio : null
    function onVolumesChanged() { root.sinkMoved() }
    function onMutedChanged() { root.sinkMoved() }
  }

  function focusedScreen() {
    const mon = Hyprland.focusedMonitor
    return mon ? (Quickshell.screens.find(s => s.name === mon.name) ?? Quickshell.screens[0]) : (Quickshell.screens[0] ?? null)
  }

  function show(kind, nextIcon, nextLabel, nextPercent, nextValue) {
    osdScreen = focusedScreen()
    icon = nextIcon
    label = nextLabel
    percent = Math.max(0, Math.min(100, Number(nextPercent) || 0))
    value = nextValue
    accent = kind === "volume" ? Style.green : (kind === "brightness" ? Style.orange : Style.blueAlt)
    showBar = true
    visible = true
    hideTimer.interval = 1100
    hideTimer.restart()
  }

  // At a limit (idea: elifouts' OsdShared, macOS): the keys and the bar wheel ask over IPC after every press, so a key
  // reading equal to the last one with nothing moved between = a press that did nothing. The fill then stretches a few px
  // past its end (up at the top) or its start (down at the bottom) and springs back; a mute flip shakes the glyph once.
  // Per press, never looping, off under reduceMotion. Only at an end (display: 4 % = its lowest level): a held key's
  // readings arrive ~100 ms late, the last few all equal, and twitched the bar at mid-level.
  property var lastKey: ({})
  property int nudgeDir: 1
  property real nudge: 0
  function keyed(kind, pct) {
    const atEnd = pct >= 100 || pct <= (kind === "brightness" ? 4 : 0)
    if (atEnd && root.lastKey[kind] === pct && !Style.reduceMotion) { root.nudgeDir = pct >= 50 ? 1 : -1; nudgeAnim.restart() }
    root.lastKey[kind] = pct
  }
  SequentialAnimation {
    id: nudgeAnim
    NumberAnimation { target: root; property: "nudge"; to: 1; duration: 70; easing.type: Easing.OutCubic }
    Menu.MenuAnim { target: root; property: "nudge"; to: 0; fast: true }
  }
  SequentialAnimation {
    id: shake   // −3 / 3 / −2 / 0 px, 45 ms each (the lock's wrong-password shake, small)
    NumberAnimation { target: shakeX; property: "x"; to: -3; duration: 45; easing.type: Easing.OutQuad }
    NumberAnimation { target: shakeX; property: "x"; to: 3; duration: 45; easing.type: Easing.OutQuad }
    NumberAnimation { target: shakeX; property: "x"; to: -2; duration: 45; easing.type: Easing.OutQuad }
    NumberAnimation { target: shakeX; property: "x"; to: 0; duration: 45; easing.type: Easing.OutQuad }
  }

  // Bar-less text toast (launch feedback). duration 0 = sticky until dismissToast().
  function toast(nextIcon, nextLabel, nextValue, duration) {
    osdScreen = focusedScreen()
    icon = nextIcon
    label = nextLabel
    value = nextValue || ""
    percent = 0
    accent = Style.blueAlt
    showBar = false
    visible = true
    const ms = Number(duration) || 0
    if (ms > 0) {
      hideTimer.interval = ms
      hideTimer.restart()
    } else {
      hideTimer.stop()
    }
  }

  function dismissToast() {
    if (root.showBar) return
    hideTimer.stop()
    root.visible = false
  }

  // A busy Process ignores `running = true` and restarts after the old run, whose output then parsed
  // as the new kind ("Volume 0%" for keyboard 45). The newest request waits in one slot instead.
  property var queued: null
  function query(kind, command) {
    if (osdProc.running) { root.queued = { kind: kind, command: command }; return }
    pending = kind
    osdProc.command = command
    osdProc.running = true
  }

  // Mode toggles (surface-dots ThemeOSD): night light, stay awake, DND and airplane mode confirm with a short card — handy for the
  // keybinds and on the external display. The same state files the bar chips watch (no polling); nothing in the first
  // 3 s (loads set the baseline), and only on / off: the night-light slider and wheel change the temperature quietly.
  property var modes: ({})
  property bool modesSettled: false
  Timer { interval: 3000; running: true; onTriggered: root.modesSettled = true }
  function mode(key, on, icon, label, value) {
    const was = root.modes[key]
    const m = Object.assign({}, root.modes)
    m[key] = on
    root.modes = m
    if (root.modesSettled && was !== undefined && was !== on) root.toast(icon, label, value, 1400)
  }
  FileView {
    path: Quickshell.env("ASAHI_NIGHTLIGHT_STATE") || Quickshell.env("HOME") + "/.local/state/asahi/nightlight.json"   // env: asahi-nightlight's, tests
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      let s = {}
      try { s = JSON.parse(text().trim()) } catch (e) { return }   // empty / cut short = mid-rewrite: no "Off" card
      root.mode("night", !!s.on, "󰽥", "Night light", s.on ? s.temperature + " K" : "Off")
    }
  }
  FileView {
    id: awakeFlag
    path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/asahi-stay-awake"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      const end = parseInt(awakeFlag.text()) || 0   // a timed one (":awake 2h") holds the second it ends at
      root.mode("awake", true, "󰅶", "Stay awake", end > 0 ? "Until " + Qt.formatTime(new Date(end * 1000), "HH:mm") : "On")
    }
    onLoadFailed: root.mode("awake", false, "󰅶", "Stay awake", "Off")
  }
  // Airplane mode: BarData follows rfkill's events; the value at start is the baseline.
  readonly property bool airplane: Services.BarData.airplane
  onAirplaneChanged: root.mode("airplane", root.airplane, "󰀝", "Airplane mode", root.airplane ? "On" : "Off")
  Component.onCompleted: root.mode("airplane", root.airplane, "", "", "")

  Timer {
    id: hideTimer
    interval: 1100
    onTriggered: { root.visible = false; root.lastKey = ({}) }   // a nudge = a repeat within one burst (a level moved meanwhile)
  }
  // The window stays mapped while the card fades out (it used to unmap at once: no fade-out).
  // Enter / exit like every popup card (MenuPopIn / MenuPopOut, from the bottom edge).
  onVisibleChanged: if (root.visible) { popOut.stop(); popIn.restart() } else { popIn.stop(); popOut.restart() }
  Menu.MenuPopIn { id: popIn; target: osdCard }
  Menu.MenuPopOut { id: popOut; target: osdCard }

  Process {
    id: osdProc
    stdout: StdioCollector {
      onStreamFinished: {
        const t = text.trim()
        if (root.pending === "volume" || root.pending === "mic") {
          let data = {}
          try {
            data = JSON.parse(t)
          } catch (_) {
            return
          }
          const muted = (data.class || []).includes("muted")
          const pct = data.percentage || 0
          if (root.pending === "volume") {
            root.show("volume", root.sinkIcon(root.sink, muted), root.sinkName(root.sink), pct, muted ? "Muted" : pct + "%")
            root.keyed("volume", pct)
          } else {
            root.show("volume", muted ? "󰍭" : "󰍬", "Microphone", pct, muted ? "Muted" : pct + "%")
          }
        } else if (root.pending === "keyboard") {
          root.show("brightness", "󰌌", "Keyboard", Number(t) || 0, t + "%")
          root.keyed("keyboard", Number(t) || 0)
        } else if (root.pending === "caps") {
          const on = t === "true"
          root.show("caps", on ? "󰪛" : "󰪚", "Caps Lock", on ? 100 : 0, on ? "On" : "Off")
        }
      }
    }
    onRunningChanged: {
      if (running || !root.queued) return
      const next = root.queued
      root.queued = null
      root.query(next.kind, next.command)
    }
  }

  IpcHandler {
    target: "osd"
    function volume(): void { root.query("volume", ["bash", root.binDir + "/asahi-audio", "output"]) }
    function mic(): void { root.query("mic", ["bash", root.binDir + "/asahi-audio", "input"]) }
    function brightnessSet(value: string): void {
      const n = Number(value)
      root.show("brightness", "󰃠", "Brightness", n || 0, (Number.isFinite(n) ? String(n) : value) + "%")
      root.keyed("brightness", n || 0)
    }
    function keyboard(): void {
      root.query("keyboard", [
        "bash",
        "-c",
        "brightnessctl --device=kbd_backlight -m | awk -F, '{gsub(/%/, \"\", $4); print $4}'"
      ])
    }
    function caps(): void {
      root.query("caps", [
        "bash",
        "-c",
        "hyprctl devices -j | jq -r '[.keyboards[] | select(.main == true) | .capsLock][0] // [.keyboards[] | .capsLock][0] // false'"
      ])
    }
    function message(icon: string, label: string, value: string): void {
      root.toast(icon, label, value, 1400)
    }
  }

  PanelWindow {
    visible: root.visible || osdCard.opacity > 0   // mapped until the exit faded it (no unmap / remap ghost)
    focusable: false
    mask: Region {}   // no input: a click under the card reaches the window beneath (it has nothing to click)
    color: "transparent"
    screen: root.osdScreen
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-osd"
    anchors { bottom: true }
    margins { bottom: 90 }
    implicitWidth: 320
    implicitHeight: 76

    Menu.MenuPopupCard {
      id: osdCard
      anchors.fill: parent
      transformOrigin: Item.Bottom

      RowLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 12

        // The icon follows the value (end-4 OsdValueIndicator, caelestia brightness steps): the speaker gains waves
        // (low / medium / high), the display sun turns (0 → 180°) and grows with the level. Eases, never loops.
        Text {
          readonly property bool sun: root.icon === "󰃠" && root.showBar
          readonly property bool speaker: root.icon === "󰕾" && root.showBar
          text: speaker ? (root.percent < 34 ? "󰕿" : root.percent < 67 ? "󰖀" : "󰕾") : root.icon
          font.family: Style.fontMono
          font.pixelSize: 28
          color: root.accent
          Layout.preferredWidth: 34
          horizontalAlignment: Text.AlignHCenter
          transform: Translate { id: shakeX }
          rotation: sun ? root.percent * 1.8 : 0
          scale: sun ? 0.74 + 0.26 * root.percent / 100 : 1
          // Only while shown (show() sets the kind + percent before `visible`): a fresh card turned from the last one's angle.
          Behavior on rotation { enabled: !Style.reduceMotion && root.visible; NumberAnimation { duration: 400; easing.type: Easing.BezierSpline; easing.bezierCurve: Style.menuEnter } }
          Behavior on scale { enabled: !Style.reduceMotion && root.visible; NumberAnimation { duration: 400; easing.type: Easing.BezierSpline; easing.bezierCurve: Style.menuEnter } }
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: 7

          RowLayout {
            Layout.fillWidth: true
            Text {
              textFormat: Text.PlainText  // device names
              text: root.label
              elide: Text.ElideRight
              font.family: Style.menuSans
              font.pixelSize: Style.typeTitle
              font.weight: Font.DemiBold
              color: Style.menuInk
              Layout.fillWidth: true
            }
            Text {
              textFormat: Text.PlainText  // Bluetooth device names
              text: root.value
              font.family: Style.menuSans; font.features: Style.fontTabular
              font.pixelSize: Style.typeLead
              font.weight: Font.Medium
              color: Style.menuInkDeep
            }
          }

          Menu.MenuMeter {
            id: meter
            visible: root.showBar
            Layout.fillWidth: true
            value: root.fillPct / 100
            animate: false
            fill: root.accent
            transform: Scale { origin.x: root.nudgeDir > 0 ? 0 : meter.width; xScale: 1 + root.nudge * 5 / Math.max(1, meter.width) }
          }
        }
      }
    }
  }
}
