pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../"
import "../modules/bar/BarModel.js" as BarModel
import "../modules/wallpaper"

// One answer for every bar: light ink, dark ink, or a mist. Sampled from the painting
// actually under the bar (a live preview or an apply, else the wallpaper), not on a timer.
Singleton {
  id: root

  property color ink: Style.text
  property bool mist: false
  property bool animate: false   // the first answer snaps; later ones fade with the cut
  property int screenW: 0
  property int screenH: 0
  property string screenName: ""
  property int strip: 0
  property string spansText: ""
  property bool pending: false

  readonly property string bin: Quickshell.env("HOME") + "/.dotfiles/asahi/bin/asahi-bar-ink"
  // Theme text against the theme paper (crust on a dark theme, base on a light one).
  readonly property color fg: Style.text
  readonly property color bg: Style.isDark ? Style.crust : Style.base
  readonly property string samplePath: WallpaperService.fadeShown && WallpaperService.fadePath
    ? WallpaperService.fadePath : slices[screenName] || WallpaperService.currentWallpaper
  // Wallpaper span on: hyprpaper shows this output's slice, not the whole picture (asahi-wallpaper-span).
  property var slices: ({})
  FileView {
    path: WallpaperService.stateHome + "/asahi/wallpaper-span.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { try { root.slices = JSON.parse(text()).outputs || {} } catch (_) {} }
  }

  function hex(c) {
    function ch(v) { const s = Math.round(v * 255).toString(16); return s.length < 2 ? "0" + s : s }
    return "#" + ch(c.r) + ch(c.g) + ch(c.b)
  }

  function note(screen, barPx, spans) {
    const nw = Math.round(screen.width), nh = Math.round(screen.height), nb = Math.round(barPx), ns = spans || ""
    if (nw === screenW && nh === screenH && nb === strip && screen.name === screenName && !BarModel.inkSpansMoved(spansText, ns)) return
    screenName = screen.name
    screenW = nw
    screenH = nh
    strip = nb
    spansText = ns
    schedule()
  }

  function schedule() { inkTimer.restart() }

  function refresh() {
    if (screenW <= 0 || screenH <= 0 || strip <= 0 || !samplePath) return
    if (inkProc.running) { pending = true; return }
    pending = false
    inkProc.command = [
      bin, "top", String(strip), hex(fg), hex(bg),
      "--background", samplePath, "--screen", screenW + "x" + screenH, "--spans", spansText
    ]
    inkProc.running = true
  }

  function apply(raw) {
    const v = String(raw || "").trim()
    const mistOn = v === "mist"
    if (!mistOn && !/^#[0-9A-Fa-f]{6}$/.test(v)) return
    mist = mistOn
    ink = mistOn ? fg : v
    if (!animate) animate = true
  }

  onSamplePathChanged: schedule()
  onFgChanged: { if (mist) ink = fg; schedule() }
  onBgChanged: schedule()

  Timer { id: inkTimer; interval: 50; onTriggered: root.refresh() }

  Process {
    id: inkProc
    stdout: StdioCollector { id: inkOut }
    onExited: {
      // Asked again meanwhile: this answer is for the old picture.
      if (root.pending) { root.pending = false; root.schedule() }
      else root.apply(inkOut.text)
    }
  }
}
