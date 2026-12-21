pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "wallpaper_thumbs.js" as WallThumbs
import "wallpaper_colors.js" as WallColors

Singleton {
  id: root

  property list<string> wallpapers: []
  signal wallpaperSet(string path)   // WallpaperIntro plays its clip
  property string introHold: ""      // the output whose desktop the picker still covers with the cut: the clip starts when it is gone
  // Background intro of a wallpaper (omarchy): <dir>/intros/<stem>.mp4 (may not exist).
  function introClip(path) {
    const slash = path.lastIndexOf("/")
    const name = path.slice(slash + 1)
    const dot = name.lastIndexOf(".")
    return path.slice(0, slash) + "/intros/" + (dot > 0 ? name.slice(0, dot) : name) + ".mp4"
  }
  property string currentWallpaper: ""
  readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")
  property string wallpaperConf: stateHome + "/quickshell/wallpaper.conf"
  readonly property string lockWallpaper: stateHome + "/asahi/lock-wallpaper"
  // The lock screen's background (remix/lock.qml): the intro's first frame when the wallpaper has one (unlock plays forward into the
  // still, like waking up), else the still. Frames cached per clip; hyprpaper keeps lock-wallpaper (the still).
  readonly property string lockScreen: stateHome + "/asahi/lock-screen"
  readonly property string frameCache: (Quickshell.env("XDG_CACHE_HOME") || (Quickshell.env("HOME") + "/.cache")) + "/asahi/wallpaper-intro"
  // First frame of a wallpaper's intro (cached png; exists once extracted).
  function introFrame(path) {
    const name = path.slice(path.lastIndexOf("/") + 1)
    return root.frameCache + "/" + (name.lastIndexOf(".") > 0 ? name.slice(0, name.lastIndexOf(".")) : name) + ".png"
  }
  // Extract every missing first frame (after a scan): picks and locks then never wait for ffmpeg.
  function extractFrames(paths) {
    const args = []
    for (const p of paths) args.push(root.introClip(p), root.introFrame(p))
    Quickshell.execDetached(["sh", "-c",
      "mkdir -p \"$0\"; while [ $# -gt 1 ]; do [ -f \"$1\" ] && [ ! \"$2\" -nt \"$1\" ] && " +
      "ffmpeg -nostdin -loglevel error -y -i \"$1\" -frames:v 1 \"$2\"; shift 2; done", root.frameCache].concat(args))
  }
  function linkLockScreen(path) {
    const frame = root.introFrame(path)
    Quickshell.execDetached(["sh", "-c",
      "mkdir -p \"$(dirname \"$2\")\" \"$(dirname \"$4\")\"; " +
      "if [ -f \"$3\" ] && { [ \"$4\" -nt \"$3\" ] || ffmpeg -nostdin -loglevel error -y -i \"$3\" -frames:v 1 \"$4\"; }; " +
      "then ln -sfn \"$4\" \"$2\"; else ln -sfn \"$1\" \"$2\"; fi",
      "sh", path, root.lockScreen, root.introClip(path), frame])
  }
  property int thumbsEpoch: 0
  readonly property string thumbCacheDir: WallThumbs.cacheDir(Quickshell.env("HOME"))
  property int hqEpoch: 0
  readonly property string hqCacheDir: WallThumbs.hqCacheDir(Quickshell.env("HOME"))

  // Live preview (caelestia Wallpapers.preview): the carousel's centre item is
  // shown on the desktop, its palette is applied to the shell without touching
  // colors.json, and Ghostty is rethemed (`asahi-autotheme --preview`).
  // stopPreview() restores all three; setWallpaper() applies for real.
  // Hyprpaper only ever loads applied wallpapers. The slanted cut shows the new still
  // (full-screen in the picker, then on the Bottom layer) until the apply has landed.
  //
  // Opt-in: Shift in the picker arms it, and from then on every preselected
  // wallpaper repaints in real time. Disarmed, browsing is thumbnails only —
  // no full-size decode and no autotheme per keystroke.
  property bool liveMode: false
  property string browsePath: ""    // centre tile, previewed only while armed
  property string previewPath: ""
  property bool previewApplied: false
  property string fadePath: ""      // the fade's image: the live preview, or the wallpaper being applied
  readonly property bool applying: applyProc.running || root.applyQueued !== ""   // hyprpaper does not have it yet
  readonly property bool fadeShown: root.previewApplied || root.applying
  // A full autotheme pass is ~110ms, so this only has to swallow key-repeat:
  // the timer restarts per browse step and fires once the user pauses.
  readonly property int previewWaitMs: 70
  readonly property int previewThemeDelayMs: 100
  readonly property string autotheme: Quickshell.env("HOME") + "/.dotfiles/asahi/bin/asahi-autotheme"

  // Flavour (matugen scheme analogue). autotheme records it in colors.json, so
  // this binding restores the last choice at startup and pins once setFlavor runs.
  property string flavor: DefaultTheme.variant || "source"

  function preview(path) {
    if (!path) return
    root.browsePath = path
    if (!root.liveMode || path === root.previewPath) return
    root.previewPath = path
    previewDebounce.restart()
  }
  function setLive(on) {
    if (root.liveMode === on) return
    root.liveMode = on
    if (on) root.preview(root.browsePath)
    else root.stopPreview()
  }
  // Re-theme without touching the wallpaper: refresh the preview while one is
  // running, otherwise apply for real — a flavour chip is a deliberate choice.
  property bool flavorDirty: false   // picked mid-preview, not yet written to disk

  function applyFlavor() {
    root.flavorDirty = false
    if (!root.currentWallpaper) return
    themeProc.command = [root.autotheme, "--variant", root.flavor, root.currentWallpaper]
    if (themeProc.running) themeProc.running = false
    themeProc.running = true
  }
  function setFlavor(name) {
    if (!name || name === root.flavor) return
    root.flavor = name
    root.rememberFlavor(root.currentWallpaper)
    if (root.previewPath !== "") { root.flavorDirty = true; previewThemeDelay.restart(); return }
    root.applyFlavor()
  }
  function stopPreview() {
    previewDebounce.stop()
    previewThemeDelay.stop()
    root.previewPath = ""
    const wasApplied = root.previewApplied
    root.previewApplied = false
    if (wasApplied) DefaultTheme.reloadFromDisk()
    if (!root.currentWallpaper) { root.flavorDirty = false; return }
    // A flavour picked mid-preview is a lasting choice, so commit it here — the
    // preview only ever painted the shell, colors.json still holds the old one.
    if (root.flavorDirty) { root.applyFlavor(); return }
    if (!wasApplied) return
    if (previewThemeProc.running) previewThemeProc.running = false
    previewThemeProc.command = [root.autotheme, "--preview", "--variant", root.flavor, root.currentWallpaper]
    previewThemeProc.running = true
  }
  // asahi-wallpaper-span sets every output by name (hyprpaper keeps per-monitor entries over the
  // `,path` wildcard) and cuts the wallpaper across displays while spanning. hyprpaper takes up to
  // a second per image and a busy Process ignores `running = true`, so the newest request waits in
  // one slot and runs when the current one exits (a dropped one left hyprpaper on A while the theme
  // and lock screen said B).
  readonly property string spanBin: Quickshell.env("HOME") + "/.dotfiles/asahi/bin/asahi-wallpaper-span"
  property string applyQueued: ""
  function apply(path) {
    if (applyProc.running) { root.applyQueued = path; return }
    applyProc.command = [root.spanBin, "apply", path]
    applyProc.running = true
  }
  // Any output added / removed / moved / rescaled: `sync` puts the current wallpaper back on every
  // output (re-cut while spanning; a no-op when unchanged). Debounced: asahi-hdmi and the Monitors
  // pane move outputs in several steps.
  readonly property string screenLayout: Quickshell.screens.map(s => s.name + "@" + s.x + "," + s.y + ":" + s.width + "x" + s.height).join(" ")
  onScreenLayoutChanged: spanSync.restart()
  Timer { id: spanSync; interval: 1500; onTriggered: Quickshell.execDetached([root.spanBin, "sync"]) }
  function randomWallpaper(list) {
    const l = list || root.wallpapers
    return l.length ? l[Math.floor(Math.random() * l.length)] : ""
  }
  // Next in scanner order, wrapping (omarchy bg-next): predictable, filter-independent.
  function nextWallpaper() {
    const l = root.wallpapers || []
    if (!l.length) return ""
    return l[(l.indexOf(root.currentWallpaper) + 1) % l.length]
  }
  // Each wallpaper remembers its last flavour (omarchy per-theme bg memory): re-picking one
  // restores it instead of the current flavour.
  property var flavorMemory: ({})
  FileView {
    id: flavorMapFile
    path: stateHome + "/quickshell/wallpaper-flavors.json"
    blockLoading: true
    printErrors: false
    onLoaded: {
      try { root.flavorMemory = JSON.parse(flavorMapFile.text() || "{}") } catch (_) {}
    }
  }
  function rememberFlavor(path) {
    if (!path || root.flavorMemory[path] === root.flavor) return
    root.flavorMemory[path] = root.flavor
    flavorMapFile.setText(JSON.stringify(root.flavorMemory))
  }

  Timer {
    id: previewDebounce
    interval: root.previewWaitMs
    onTriggered: {
      if (root.previewPath === "" || (root.previewPath === root.currentWallpaper && !root.previewApplied)) return
      root.fadePath = root.previewPath
      root.previewApplied = true
      previewThemeDelay.restart()
    }
  }
  Timer {
    id: previewThemeDelay
    interval: root.previewThemeDelayMs
    onTriggered: {
      if (root.previewPath === "") return
      if (previewThemeProc.running) previewThemeProc.running = false
      previewThemeProc.command = [root.autotheme, "--preview", "--variant", root.flavor, root.previewPath]
      previewThemeProc.running = true
    }
  }
  Process {
    id: previewThemeProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (root.previewPath !== "") DefaultTheme.applyJson(text)
    }
  }

  function previewSource(original) {
    const _ = root.thumbsEpoch
    if (!original) return ""
    return WallThumbs.previewSource(original, root.thumbCacheDir, root.thumbsEpoch > 0)
  }

  // Picker centre window: 1920×1080 cache, built after the small thumbs. "" until ready.
  function hqSource(original) {
    const _ = root.hqEpoch
    return WallThumbs.previewSource(original, root.hqCacheDir, root.hqEpoch > 0)
  }

  function rebuildThumbs() {
    const paths = []
    for (let i = 0; i < root.wallpapers.length; i++) paths.push(root.wallpapers[i])
    const script = WallThumbs.thumbBatchScript(paths, root.thumbCacheDir)
    thumbProc.command = ["sh", "-c", script]
    if (thumbProc.running) thumbProc.running = false
    thumbProc.running = true
  }

  // Dominant-color index: six colors per wallpaper, sampled from the thumbs, for
  // the picker's color/tone filters and the palette strip (wallpaper_colors.js).
  // ~1.3s over 230 cold, a single `find` once warm — so it chases the thumbs.
  property var colorIndex: ({})
  readonly property string colorIndexPath: WallThumbs.colorIndexPath(root.thumbCacheDir)

  function colorEntry(path) { return (path && root.colorIndex[path]) || null }

  // Picker filters live here so the compact card and the launcher pane agree.
  property string filterTone: ""     // "" | dark | light
  property string filterBucket: ""   // "" | a wallpaper_colors BUCKETS key
  property string sortKey: "name"    // name | color | tone

  function arranged(query) {
    return WallColors.arrange(root.wallpapers, root.colorIndex,
      { query: query || "", tone: root.filterTone, bucket: root.filterBucket, sort: root.sortKey })
  }
  function filterCounts(query) {
    return WallColors.counts(root.wallpapers, root.colorIndex,
      { query: query || "", tone: root.filterTone, bucket: root.filterBucket })
  }
  function clearFilters() { root.filterTone = ""; root.filterBucket = ""; root.sortKey = "name" }

  function rebuildColorIndex() {
    const paths = []
    for (let i = 0; i < root.wallpapers.length; i++) paths.push(root.wallpapers[i])
    if (paths.length === 0) return
    colorProc.command = ["sh", "-c", WallThumbs.colorIndexScript(paths, root.thumbCacheDir)]
    if (colorProc.running) colorProc.running = false
    colorProc.running = true
  }

  function loadColorIndex() {
    colorsFile.reload()
    root.colorIndex = WallColors.parseIndex(colorsFile.text())
  }

  Process {
    id: colorProc
    running: false
    stdout: StdioCollector {
      onStreamFinished: if ((text || "").indexOf("COLORS_DONE") >= 0) root.loadColorIndex()
    }
  }

  FileView {
    id: colorsFile
    path: root.colorIndexPath
    onLoaded: root.colorIndex = WallColors.parseIndex(colorsFile.text())
  }

  // Scan wallpaper directories (our setup uses ~/Pictures/wallpaper).
  // Collected in one shot and assigned ONCE: the old per-line append rebuilt
  // the wallpapers list (and thus reset every wallpaper GridView) once per
  // file, which made opening/rescanning the pickers crawl.
  Process {
    id: scanner
    command: ["sh", "-c",
      "find \"$HOME/Pictures/wallpaper\" \"$HOME/Pictures/Wallpapers\" -maxdepth 2 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \\) 2>/dev/null | sort -u | head -500"
    ]
    running: false
    stdout: StdioCollector {
      onStreamFinished: {
        const found = []
        const lines = (text || "").split("\n")
        for (let i = 0; i < lines.length; i++) {
          const path = lines[i].trim()
          if (path !== "") found.push(path)
        }
        root.wallpapers = found
        root.extractFrames(found)
        // From here, not onExited: the exit signal can race the collector,
        // and rebuildThumbs must see the fresh list.
        root.rebuildThumbs()
      }
    }
  }

  Process {
    id: thumbProc
    running: false
    stdout: StdioCollector {
      onStreamFinished: {
        if ((text || "").indexOf("THUMBS_DONE") >= 0) root.thumbsEpoch += 1
      }
    }
    onExited: {
      if (root.thumbsEpoch === 0) root.thumbsEpoch = 1
      root.rebuildColorIndex()   // the index samples the thumbs, so it waits for them
      hqProc.command = ["sh", "-c", WallThumbs.thumbBatchScript(root.wallpapers, root.hqCacheDir, WallThumbs.HQ_W, WallThumbs.HQ_H)]
      hqProc.running = true
    }
  }

  Process {
    id: hqProc
    running: false
    onExited: root.hqEpoch += 1
  }

  // Ensure local wallpaper state exists (silences first-run FileView warn)
  Process {
    running: false
    Component.onCompleted: {
      command = ["sh", "-c", "mkdir -p \"$(dirname \"$1\")\" && touch \"$1\"", "sh", root.wallpaperConf]
      running = true
    }
  }

  // Load saved wallpaper path (now safe, empty file on first run)
  FileView {
    id: configFile
    path: root.wallpaperConf
    onTextChanged: {
      const saved = configFile.text().trim()
      if (saved === "") return
      root.currentWallpaper = saved
      // Set the saved one at once (cut while spanning; spanSync heals a race with hyprpaper's start).
      Quickshell.execDetached([root.spanBin, "apply", saved])
      Quickshell.execDetached([
        "sh", "-c",
        "mkdir -p \"$(dirname \"$2\")\" && [ -f \"$1\" ] && ln -sfn \"$1\" \"$2\"",
        "sh", saved, root.lockWallpaper
      ])
      root.linkLockScreen(saved)
    }
  }

  Component.onCompleted: {
    scanner.running = true
    spanSync.restart()   // hyprpaper starts beside us at login: heal a set that raced it
  }

  function rescan() {
    wallpapers = []
    scanner.running = true
  }

  function setWallpaper(path) {
    previewDebounce.stop()
    previewThemeDelay.stop()
    root.previewPath = ""
    root.previewApplied = false
    root.flavorDirty = false   // the autotheme call below writes the flavour anyway
    const remembered = root.flavorMemory[path]
    if (remembered && remembered !== root.flavor) root.flavor = remembered
    currentWallpaper = path
    root.rememberFlavor(path)

    // Always save the choice
    saveProcess.command = ["sh", "-c", "mkdir -p \"$(dirname \"$1\")\" \"$(dirname \"$3\")\" && printf \"%s\" \"$2\" > \"$1\" && ln -sfn \"$2\" \"$3\"", "sh", root.wallpaperConf, path, root.lockWallpaper]
    saveProcess.running = true
    root.linkLockScreen(path)

    // The slanted cut shows it until hyprpaper has it (the old wallpaper used to stay ~1 s, then pop).
    root.fadePath = path
    root.apply(path)
    root.wallpaperSet(path)

    // Wallpaper-driven adaptive theme (Quickshell / Ghostty / Firefox / Hyprland)
    themeProc.command = [root.autotheme, "--variant", root.flavor, path]
    if (themeProc.running) themeProc.running = false
    themeProc.running = true
  }

  Process {
    id: applyProc
    stderr: StdioCollector {}
    onExited: (code) => {
      if (code !== 0) {
        const err = stderr.text.trim()
        console.warn("asahi-wallpaper-span apply failed (code " + code + "):", err)
        // Last line only: the whole Python traceback made an unreadable notification.
        Quickshell.execDetached(["notify-send", "-a", "Wallpaper", "Wallpaper apply failed", err.split("\n").pop() || "exit code " + code])
      }
    }
    // The queued one runs once this one is done. Not onExited: a binary that fails to start never exits.
    onRunningChanged: {
      if (running || !root.applyQueued) return
      const next = root.applyQueued
      root.applyQueued = ""
      root.apply(next)
    }
  }

  Process {
    id: saveProcess
    command: []
    running: false
  }

  Process {
    id: themeProc
    command: []
    running: false
    stdout: StdioCollector {}
    stderr: StdioCollector {}
    onExited: (code) => {
      if (code !== 0) {
        const err = ((stderr.text || "") + (stdout.text || "")).trim()
        console.warn("asahi-autotheme failed (code " + code + "):", err)
        return
      }
      // Pull fresh colors into DefaultTheme/Style immediately (FileView can race).
      try { DefaultTheme.reloadFromDisk() } catch (e) {
        console.warn("DefaultTheme reload after autotheme:", e)
      }
    }
  }
}
