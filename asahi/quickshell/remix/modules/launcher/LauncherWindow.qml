import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Bluetooth
import Quickshell.Services.UPower
import Quickshell.Widgets
import "../menu" as Menu
import "../../services" as Services
import "../../"
import "Data.js" as Data
import "websearch.js" as WebSearch
import "arg_commands.js" as ArgCommands
import "emoji.js" as Emoji
import "projects.js" as Projects
import "dictcc-core.mjs" as DictCC
import "launcher_layout.js" as LauncherGeom
import "gallery.js" as Gallery
import "calc_history.js" as CalcHist
import "papers.js" as Papers
import "panes" as Panes
import "../writing" as Writing

Scope {
  id: root

  // Panes take the launcher as `root`; inside their scope `root` is that
  // property, so hand it over under a different name.
  readonly property var launcherSelf: root
  // Action pills on the command line (Files, Zotero): small, the line keeps its height.
  component RowPill: Menu.MenuPill { implicitHeight: 26; fontScale: root.uiFontScale }
  property bool shouldShow: false
  // Open cascade: result rows and rail entries rise in one after another when the launcher opens, 12 / 10 ms apart (never
  // while typing: only rows made within 250 ms of the open). Off under reduced motion.
  property int openGen: 0
  property double openedAt: 0
  function cascadeNow() { return !Style.reduceMotion && Date.now() - root.openedAt < 250 }
  // Keep the layer mapped during close so blur/dim/card can animate out.
  property bool panelVisible: false
  property real chromeReveal: 0
  Timer {
    id: chromeRevealKick
    interval: 1
    onTriggered: root.chromeReveal = 1
  }
  Timer {
    id: chromeHideKick
    interval: Style.menuAnimOutMs
    onTriggered: {
      if (!root.shouldShow)
        root.panelVisible = false
    }
  }
  property string query: ""
  // Armed prefix (dict, @dcc, >, !, =). Search input then holds only the argument.
  property string argCommand: ""
  property string argPlaceholder: ""
  readonly property bool argArmed: root.argCommand !== ""
  property int selectedIndex: 0
  property var calcHistory: []
  property int calcHistIndex: -1
  property string calcDraft: ""
  property bool calcHistLock: false
  property string calcAns: ""
  property var calcResults: ({})
  readonly property string calcStatePath: Quickshell.env("HOME") + "/.local/state/asahi/calc-history.json"
  property var launcherScreen: null
  property int launcherWorkspaceId: 1
  property int resultCount: 0
  function syncResultCount() { if (!root.quickMode && resultsList) root.resultCount = resultsList.count }
  // scroll: a new query / category / project list (not a row set changing under a wheel-scrolled list).
  function listToTop(scroll) {
    if (root.quickMode || !resultsList) return
    const v = filteredApps.values || []
    const i = v.length > 1 && v[0] && v[0].id === "power-warn" ? 1 : 0
    resultsList.currentIndex = i
    root.selectedIndex = i
    if (scroll) resultsList.positionViewAtBeginning()
  }
  // Rows glide to their new slot while typing (keys ≥ 150 ms apart, same category, plain search, no reduced motion), on the
  // card's size curve; a shorter list keeps the card's old geometry until the glide ends, then shrinks. FLIP: the list lays
  // out at once and each row that was on screen is drawn from where it was. Rows that were not on screen (or would cross
  // another) wait for the glide, then fade in place.
  property double typedAt: 0
  property string typedKind: ""
  property var glideGeom: null
  Timer { id: glideTimer; interval: Style.menuAnimMs; onTriggered: root.glideGeom = null }
  function rowKey(d) { return d.modelData.id || d.dName }   // System rows and category nav rows carry no id
  function shownRows() {   // row key → drawn y of the rows on screen (view px: listToTop may scroll before the glide)
    const m = {}, top = resultsList.contentY, bottom = top + resultsList.height
    for (let i = 0; i < resultsList.count; i++) {
      const d = resultsList.itemAtIndex(i)
      if (d && d.glideIn > 0 && d.y + d.glideY + d.height > top && d.y + d.glideY < bottom) m[root.rowKey(d)] = d.y + d.glideY - top
    }
    return m
  }
  function glideRows(from, geom) {   // from: shownRows() before the change, null = snap; geom: launcherGeom before it
    resultsList.forceLayout()
    const rows = []
    for (let i = 0; i < resultsList.count; i++) { const d = resultsList.itemAtIndex(i); if (d) rows.push(d) }
    // Of the rows that were on screen, the longest run that keeps its order glides (no two rows cross); the rest wait.
    const kept = from ? rows.filter(d => root.rowKey(d) in from) : []
    const y0 = kept.map(d => from[root.rowKey(d)]), run = kept.map(() => 1), back = kept.map(() => -1)
    for (let i = 0; i < kept.length; i++)
      for (let j = 0; j < i; j++) if (y0[j] < y0[i] && run[j] >= run[i]) { run[i] = run[j] + 1; back[i] = j }
    const glides = new Map()
    for (let i = run.indexOf(Math.max(...run)); i >= 0; i = back[i]) glides.set(kept[i], y0[i] + resultsList.contentY - kept[i].y)
    for (const d of rows) {
      const cur = d.index === resultsList.currentIndex   // the selected row never waits: its pill would blink out
      d.glide(glides.get(d) || 0, !!from && !glides.has(d) && !cur, !from || cur)
    }
    if (from) root.syncResultCount()   // the card's height starts on the glide's frame
    root.glideGeom = from && root.freeGeom.cardHeight < geom.cardHeight ? geom : null
    if (from) glideTimer.restart(); else glideTimer.stop()
  }
  property int dictVersion: 0
  property string dictStatus: ""
  property string dictPendingTerm: ""
  property string dictCopyLang: ""
  property string dictError: ""
  property var dictItems: []
  property var dictXhr: null
  readonly property var dictDefaults: ({ sourceLanguage: "de", targetLanguage: "en" })
  property int fileVersion: 0
  property string fileStatus: ""
  property string filePendingTerm: ""
  property string fileRunningTerm: ""
  property var fileItems: []
  // `#` Zotero search: rows of the last finished asahi-zotero run and the term they are for.
  property int zotVersion: 0
  property var zotRows: []
  property string zotRowsTerm: ""
  property bool zotRowsText: false   // … and whether that run searched the PDF text
  property string zotError: ""
  // PDF text in `#` (asahi-zotero search --text): Ctrl+T or the "PDF text" switch at the search bar's right end; off by
  // default (his ask: not always on). Kept in ~/.local/state/asahi/launcher-zotero-text ("on" / "off"; missing = off).
  property bool zotTextOn: false
  function toggleZotText() {
    root.zotTextOn = !root.zotTextOn
    zotTextFile.setText(root.zotTextOn ? "on\n" : "off\n")
    root.zotVersion++   // the shown rows turn `stale` until the re-run lands
    if (root.zotTerm(root.query)) root.startZotLookup()
  }
  // The rows come from the run this term and the switch ask for (else they are `stale`).
  function zotCurrent(term) { return root.zotRowsTerm === term && root.zotRowsText === (root.zotTextOn && term !== "") }
  // Launches per app, kept across shell restarts: {key: {s, t}}, a score that halves every 7 days (+1 per launch), so the
  // Apps list and ties follow what he opens now, not what he opened once a month ago.
  property var appUsage: ({})
  property int appUsageVersion: 0
  readonly property string usagePath: Quickshell.env("HOME") + "/.local/state/asahi/launcher-usage.json"

  // Fallback icon lookup for names Qt's themed cache misses (apps installed
  // after QS started, device icons like "printer"). name -> absolute path.
  property var iconIndex: ({})
  property var pendingIconIndex: ({})

  // Desktop ids hidden from the Apps drill (launcher.hides, one id per line).
  property var hiddenAppIds: ({})
  property int hiddenVersion: 0

  // Nightlight state mirrored from ~/.local/state/asahi/nightlight.json for
  // the checkmark on the Actions row.
  property bool nightLightOn: false
  property int nightVersion: 0
  // Desktop-entry action rows ("New Private Window · Firefox") in typed searches: Actions › "App actions in search"
  // switches them on / off, kept in ~/.local/state/asahi/launcher-app-actions ("on" / "off"; missing = on).
  property bool appActionsOn: true
  // Now-playing card (System.NowPlayingCard reads the same file; missing = on).
  property bool nowPlayingOn: true
  readonly property string nowPlayingPath: Quickshell.env("HOME") + "/.local/state/asahi/now-playing-card"

  // Keyboard shortcuts drill: rows parsed from `hyprctl binds` (descriptions
  // come from the Lua binds' desc options). Rescanned on every drill entry.
  property var keyBinds: []
  property int keysVersion: 0

  // Launch feedback: injected system OSD (shell.qml) + toplevel snapshot taken
  // at launch so a slow starter can show a "Launching X…" toast.
  property var osd: null
  // Injected by shell.qml: `:def <word>` runs its Look Up; the result shows here (lookupPanel).
  property var writingTools: null
  property var notificationCenter: null   // timed DND rows (shell.qml sets it)
  property string launchFeedbackName: ""
  property int launchToplevelCount: 0
  property var launchActiveToplevel: null
  property bool launchOsdOpen: false

  // Launcher palette state (category overview + drills + query shapes)
  property string categoryFilter: ""
  readonly property bool fileMode: root.categoryFilter === Data.fileCategory || root.fileTerm(root.query) !== null
  // Its side preview: Ctrl+P or the Preview switch at the search bar's right end. Off = the plain list, and no preview
  // command runs per row. Kept in ~/.local/state/asahi/launcher-file-preview ("on" / "off"; missing = on).
  property bool filePreviewOn: true
  readonly property bool fileSide: root.fileMode && root.filePreviewOn
  function toggleFilePreview() {
    root.filePreviewOn = !root.filePreviewOn
    filePreviewFile.setText(root.filePreviewOn ? "on\n" : "off\n")
    root.updateFilePreview()
  }
  readonly property bool quickMode: root.categoryFilter === "Quick"
  // The pane is the selected deck tile (Dashboard's mode is "hub"); openQuick picks it via quickStartIndex.
  property int quickStartIndex: 0
  readonly property string quickPaneKey: {
    if (!root.quickMode) return ""
    const list = root.quickDeck || []
    const t = list[Math.max(0, Math.min(list.length - 1, root.selectedIndex))]
    return t ? String(t.mode || t.key) : ""
  }
  onQuickPaneKeyChanged: {
    if (!root.quickMode) return
    if (root.quickPaneKey === "screenshots") root.scanShots()
    if (root.quickPaneKey === "storage") root.scanStorage()
    if (root.quickPaneKey === "clipboard") root.scanClips()
  }
  // Windows mode (`,`) opens the side card too: Panes.WindowInspector for the highlighted row.
  readonly property bool windowMode: !root.quickMode && root.categoryFilter === "Windows"
  // Zotero mode (`#`) too: the highlighted paper's authors, venue, abstract and tags.
  readonly property bool zotMode: !root.quickMode && root.zotTerm(root.query) !== null
  readonly property bool sideActive: root.fileSide || root.quickMode || root.windowMode || root.zotMode
  readonly property int quickGridCols: 1

  // Scoring (ported from launcher ref, tuned for small set)
  readonly property int scExact: 1000   // whole query = the name
  readonly property int scPrefix: 100
  readonly property int scWord: 80     // a later word starts with the token ("code" → "Visual Studio Code")
  readonly property int scTitle: 60
  readonly property int scKw: 20
  readonly property int scCat: 10
  readonly property int scAcro: 15
  readonly property int maxResults: 200

  readonly property string homeDir: Quickshell.env("HOME")

  readonly property string binDir: Quickshell.env("HOME") + "/.dotfiles/asahi/bin"
  readonly property string uiFont: Style.menuMono
  readonly property string uiSans: Style.menuSans
  readonly property string uiDisplay: Style.menuDisplay
  readonly property string dictIcon: "file://" + Quickshell.env("HOME") + "/.dotfiles/asahi/quickshell/remix/assets/dict-cc.png"
  readonly property string webIconBase: "file://" + Quickshell.env("HOME") + "/.dotfiles/asahi/quickshell/remix/assets/"
  readonly property string websearchJsonPath: Quickshell.env("HOME") + "/.dotfiles/asahi/quickshell/remix/modules/launcher/websearch.json"
  readonly property string hidesPath: Quickshell.env("HOME") + "/.dotfiles/asahi/quickshell/remix/modules/launcher/launcher.hides"
  readonly property string nightStatePath: Quickshell.env("ASAHI_NIGHTLIGHT_STATE") || Quickshell.env("HOME") + "/.local/state/asahi/nightlight.json"   // env: asahi-nightlight's, tests
  readonly property string appActionsPath: Quickshell.env("HOME") + "/.local/state/asahi/launcher-app-actions"
  // Pinned apps (idea: surface-dots drawer, caelestia AppInfo): right-click an app row here or a cell in the app grid.
  // Pinned ones lead the Apps list and the grid (in pin order) and win ties in search. One desktop id per line.
  readonly property string pinsPath: Quickshell.env("HOME") + "/.local/state/asahi/launcher-pins"
  property var pinnedApps: []
  function isPinned(a) { return root.pinnedApps.indexOf(root.appKey(a)) >= 0 }
  function pinRank(a) { const i = root.pinnedApps.indexOf(root.appKey(a)); return i < 0 ? 1e6 : i }
  function togglePin(a) {
    const key = root.appKey(a)
    if (!key) return
    const on = root.pinnedApps.indexOf(key) < 0
    root.pinnedApps = on ? root.pinnedApps.concat([key]) : root.pinnedApps.filter(k => k !== key)
    pinsFile.setText(root.pinnedApps.join("\n") + "\n")
    if (root.osd && root.osd.toast) root.osd.toast("󰐃", on ? "Pinned" : "Unpinned", a.name || key, 1200)
  }
  property int webVersion: 0

  // Launcher-style data (nav + local items for categories + prefix specials for files/web/docs/calc/actions)
  readonly property var launcherItems: Data.annotate(Data.localItems)

  readonly property var quickActions: [
    { key: "dashboard", aliases: ["dash", "hub"], icon: "󰕮", name: "Dashboard", comment: "Open feature dashboard", mode: "hub" },
    { key: "wallpaper", aliases: ["wall", "paper"], icon: "󰸉", name: "Wallpapers", comment: "Open wallpaper picker (same card as Super+Shift+W)", ipc: "wallpaper" },
    { key: "screenshots", aliases: ["shots", "ss"], icon: "󰹑", name: "Screenshots", comment: "Open screenshot gallery", mode: "screenshots" },
    { key: "media", aliases: ["music", "audio"], icon: "󰝚", name: "Media", comment: "Open media and mixer", mode: "media" },
    { key: "network", aliases: ["wifi", "net", "vpn"], icon: "󰈀", name: "Network", comment: "Open network and VPN controls", mode: "network" },
    { key: "monitors", aliases: ["display", "monitor", "screen"], icon: "󰍹", name: "Displays", comment: "Arrange displays, scale, refresh", mode: "monitors" },
    { key: "temp", aliases: ["temps", "temperature"], icon: "󰔄", name: "Temperatures", comment: "Open sensor view", mode: "temp" },
    { key: "battery", aliases: ["bat", "power", "charge"], icon: "󰁹", name: "Battery", comment: "Battery status, health, and power", mode: "battery" },
    { key: "bluetooth", aliases: ["bt"], icon: "󰂯", name: "Bluetooth", comment: "Open Bluetooth devices", mode: "bluetooth" },
    { key: "storage", aliases: ["disk", "space"], icon: "󰋊", name: "Storage", comment: "Disk usage and home folders", mode: "storage" },
    { key: "hardware", aliases: ["hw", "about", "mac", "system info"], icon: "󰍛", name: "Hardware", comment: "This Mac: ports, sensors, Touch ID, kernel and boot chain, health", mode: "hardware" },
    { key: "backup", aliases: ["time machine", "restic", "restore", "snapshot"], icon: "󰁯", name: "Backup", comment: "Time Machine: back up, browse, restore", mode: "backup" },
    { key: "clipboard", aliases: ["clip", "cliphist", "paste"], icon: "󰅌", name: "Clipboard", comment: "cliphist history — copy, delete, wipe", mode: "clipboard" },
    { key: "servers", aliases: ["ports", "listening", "services", "systemd"], icon: "󰒍", name: "Servers", comment: "Listening ports and services: start, stop, restart", mode: "servers" },
    { key: "packages", aliases: ["pkg", "dnf", "pkgman"], icon: "󰏖", name: "Packages", comment: "Search and manage dnf packages", ipc: "pkgman" },
    // "Screensaver" starts it; the pane (Quick tile "Screensaver") is "Screensaver scenes" in the actions list.
    { key: "saver-start", aliases: ["saver", "saver now", "start screensaver"], icon: "󱄄", name: "Screensaver",
      comment: "Start now · any input ends it", command: [root.binDir + "/asahi-screensaver", "toggle"] },
    { key: "screensaver", aliases: ["saver settings"], icon: "󱄄", name: "Screensaver scenes", tile: "Screensaver", mode: "screensaver",
      comment: "Scenes, rotation and preview" },
    { key: "recorder", aliases: ["rec-panel", "screen recorder", "recordings"], icon: "󰑋", name: "Recorder", comment: "Screen recorder panel: start, stop, recent recordings", ipc: "recording" },
    { key: "record", aliases: ["rec", "wf-recorder"], icon: "󰑋", name: "Record display", comment: "Toggle focused-display recording (wf-recorder)", command: [root.binDir + "/asahi-cmd-record", "fullscreen"] },
    { key: "record-webcam", aliases: ["recam", "webcam", "facecam"], icon: "󰄀", name: "Record with webcam", comment: "Display recording plus a pinned face-cam overlay", command: [root.binDir + "/asahi-cmd-record", "webcam"] },
    { key: "record-camera", aliases: ["camera", "selfie video", "record camera"], icon: "󰄀", name: "Record camera only", comment: "Toggle a FaceTime camera recording with the mic, no screen", command: [root.binDir + "/asahi-cmd-record", "camera"] },
    { key: "ocr", aliases: ["text", "tesseract"], icon: "󰴑", name: "OCR region", comment: "Copy text from a screen region", command: [root.binDir + "/asahi-cmd-ocr"] },
    { key: "qr", aliases: ["qrcode", "zbar"], icon: "󰐲", name: "Scan QR", comment: "Copy a QR code from a screen region", command: [root.binDir + "/asahi-cmd-qr"] },
    { key: "nightlight", aliases: ["night", "warm", "hyprsunset", "schedule"], icon: "󰖔", name: "Night light toggle", comment: "hyprsunset.conf (identity / temperature) · :night 21:00 7:00 schedules it", command: [root.binDir + "/asahi-nightlight", "toggle"] },
    { key: "airplane", aliases: ["flight", "plane", "radios off", "rfkill"], icon: "󰀝", name: "Airplane mode",
      comment: "Wi-Fi and Bluetooth off in one step · again brings back what was on", command: [root.binDir + "/asahi-airplane", "toggle"] },
    { key: "app-actions", aliases: ["desktop actions", "private window", "new window"], icon: "󰀻", name: "App actions in search", comment: "Rows like New Private Window · Firefox when you type (on / off, kept)", toggle: "appActions" },
    { key: "now-playing", aliases: ["track card", "song card", "media card"], icon: "󰝚", name: "Now-playing card", comment: "A short card on a track change and on the media keys (on / off, kept)", toggle: "nowPlaying" },
    { key: "pop", aliases: ["float", "pin"], icon: "󰖲", name: "Pop window", comment: "Super+O · float, center and pin the focused window (again to retile)", command: [root.binDir + "/asahi-window-pop"] },
    { key: "scale", aliases: ["zoom", "hidpi"], icon: "󰍹", name: "Display scale", comment: "Super+Ctrl+plus/minus · cycle the focused display through legal scales", command: [root.binDir + "/asahi-monitor-scale", "cycle"] },
    { key: "reload", aliases: ["qs"], icon: "󰑐", name: "Reload Quickshell", comment: "Restart QS", command: [root.binDir + "/asahi-restart-quickshell"] },
    { key: "hypr", aliases: ["hyprland"], icon: "󰑓", name: "Reload Hyprland", comment: "Reload Hyprland config", command: [root.binDir + "/asahi-reload-hyprland"] },
    { key: "lock", aliases: ["lockscreen"], icon: "󰌾", name: "Lock", comment: "Lock session", command: ["asahi-lock"] },
    { key: "timer", aliases: ["reminder", "alarm", "countdown"], icon: "󰔛", name: "Timer", comment: ":timer 10m tea · 1:30 · 1h15m · at 14:30", query: ":timer " },
    { key: "dnd", aliases: ["do not disturb", "quiet", "focus", "mute notifications"], icon: "󰂛", name: "Do not disturb",
      comment: ":dnd 30m · 2h · 8:00 (until) · off", query: ":dnd " }
  ]

  // Rail status dots: a Quick entry with something to say now gets a dot on its disc, the colour is the state. Bound to
  // what the bar already watches (BarData, UPower, BlueZ, BtMonitor, Players, Recorder); the backup state file is read
  // on open (asahi-timemachine replaces it by rename; the rail only shows while the launcher is open).
  FileView { id: tmState; path: Quickshell.env("HOME") + "/.local/state/asahi/timemachine.json"; printErrors: false }
  readonly property var tmStatus: { try { return JSON.parse(tmState.text() || "{}") } catch (e) { return {} } }
  // A day past due: the hourly timer runs a due backup once the destination is reachable, so this one could not.
  readonly property bool backupOverdue: {
    const _ = root.shouldShow   // re-checked on open: time passes without a file change
    const last = Date.parse(root.tmStatus.last_success || "")
    return !isNaN(last) && Date.now() - last > ((root.tmStatus.min_age_h || 72) + 24) * 3600 * 1000
  }
  readonly property bool btConnected: (Bluetooth.devices && Bluetooth.devices.values || []).some(d => d && d.connected)
  readonly property var railBadges: ({
    network: Services.BarData.netConnectivity === "portal" || Services.BarData.netConnectivity === "limited" ? Style.orange
      : Services.BarData.vpnUp ? Style.green : "",
    temp: Services.BarData.tempAvg >= 75 ? Style.red : "",   // the bar's red
    battery: !UPower.displayDevice.ready ? ""
      : UPower.displayDevice.state === UPowerDeviceState.Charging ? Style.green
      : UPower.onBattery && UPower.displayDevice.percentage < 0.2 ? Style.red : "",
    bluetooth: Services.BtMonitor.alert.state === "critical" ? Style.red : Services.BtMonitor.alert.state === "low" ? Style.orange
      : root.btConnected ? Style.blue : "",
    media: Services.Players.playing ? Style.m3primary : "",
    screenshots: Services.Recorder.running ? Style.red : "",
    backup: root.tmStatus.running ? Style.m3primary : root.backupOverdue ? Style.orange : ""
  })

  readonly property var quickDeckHidden: ({
    // Standalone picker (Super+Shift+W), like packages/recorder: still searchable
    // as an action, just not a Quick tile.
    wallpaper: true,
    packages: true,
    recorder: true,
    "saver-start": true,
    record: true,
    "record-webcam": true,
    "record-camera": true,
    ocr: true,
    qr: true,
    nightlight: true,
    airplane: true,
    "app-actions": true,
    "now-playing": true,
    dnd: true,
    reload: true,
    hypr: true,
    lock: true,
    timer: true,
    pop: true,
    scale: true
  })
  readonly property var quickDeck: (root.quickActions || []).filter(function(a) {
    return !root.quickDeckHidden[a.key]
  }).map(function(a) {
    return {
      key: a.key,
      glyph: a.icon,
      label: a.tile || a.name,
      sub: a.comment,
      mode: a.mode || "",
      command: a.command || [],
      ipc: a.ipc || "",
      kind: a.mode ? "pane" : (a.ipc ? "ipc" : "run"),
      tint: Data.deckTint(a.key)
    }
  })

  // --- live data + exact hub/lower + side windows (ported from old featuremenu; now the only place, module removed)
  readonly property real uiFontScale: root.launcherGeom.fontScale
  readonly property int launcherScreenH: {
    const scr = launcherPanel.screen || root.launcherScreen
    if (scr && scr.height > 1) return scr.height
    if (launcherPanel.height > 1) return launcherPanel.height
    return 1080
  }
  readonly property int launcherScreenW: {
    const scr = launcherPanel.screen || root.launcherScreen
    if (scr && scr.width > 1) return scr.width
    if (launcherPanel.width > 1) return launcherPanel.width
    return 1920
  }
  readonly property bool compactLauncher: !root.quickMode && !root.sideActive
  readonly property var launcherGeom: root.glideGeom || root.freeGeom
  readonly property var freeGeom: LauncherGeom.launcherLayout({
    screenH: root.launcherScreenH,
    screenW: root.launcherScreenW,
    look: Style.uiScale,
    tileCount: (root.quickDeck || []).length,
    sideActive: root.sideActive,
    quickMode: root.quickMode,
    hubMode: root.quickPaneKey === "hub",
    compact: root.compactLauncher,
    tall: !root.quickMode && (root.fileSide || root.zotMode),
    headerVisible: !root.quickMode && root.sectionName !== "",
    cmdVisible: !root.quickMode,
    // "=" budgets 3 extra rows for the legend card (~120 px); a shown `:def` result 5 (a ":" query is
    // always categoryFilter "Actions")
    rowCount: root.categoryFilter === ""
      ? Math.max(root.resultCount + (root.calcMode ? 3 : 0), (root.navRows || []).length)
      : root.resultCount + (root.lookupShown ? 5 : 0),
    tallRows: (filteredApps.values || []).filter(function(it) { return !it.isCategory && !!it.comment }).length
  })
  function fontPx(size) {
    return Math.round(size * root.uiFontScale)
  }
  // List rows: one leading slot (glyph centred, labels share one x) and one row height, both in launcher type units
  // (fixed px rows stayed laptop-sized on the 4K screen).
  readonly property int listSlot: fontPx(18)
  readonly property int listRowH: fontPx(30)
  // Pane fields: Style.fieldHeight / Sm on the laptop (type scale ≈ 4/3), growing with the type on the 4K screen.
  readonly property int fieldH: fontPx(Style.fieldHeight * 3 / 4)
  readonly property int fieldHSm: fontPx(Style.fieldHeightSm * 3 / 4)
  function tintColor(token) {
    switch (token) {
      case "pink": return Style.pink
      case "mauve": return Style.mauve
      case "red": return Style.red
      case "maroon": return Style.maroon
      case "peach": return Style.orange
      case "yellow": return Style.yellow
      case "green": return Style.green
      case "teal": return Style.teal
      case "sky": return Style.sky
      case "sapphire": return Style.sapphire
      case "blue": return Style.blue
      case "lavender": return Style.lavender
      default: return Style.menuInkDeep
    }
  }
  function itemTintColor(item) {
    return root.tintColor(Data.itemTint(item))
  }
  function execAndClose(cmd) {
    Quickshell.execDetached(cmd)
    root.closeLauncher()
  }
  function prettyBytes(bytes) {
    let value = Number(bytes) || 0
    if (value <= 0) return "0 B"
    const units = ["B", "KiB", "MiB", "GiB", "TiB"]
    let idx = 0
    while (value >= 1024 && idx < units.length - 1) { value /= 1024; idx++ }
    return value.toFixed(idx >= 2 && value < 100 ? 1 : 0) + " " + units[idx]
  }
  function storagePct(used, total) {
    total = Number(total) || 0
    used = Number(used) || 0
    return total > 0 ? Math.round(used * 100 / total) : 0
  }
  property string hubFastfetch: ""
  // Each Quick pane's last data (key → {property: value}), kept when the pane goes and put back when it is built again:
  // panes start their reads once built, so they swapped in empty and jumped when the data landed. The fresh read then
  // only updates the values.
  property var paneCache: ({})
  function paneKeep(key, pane, props) { const o = {}; for (const p of props) o[p] = pane[p]; root.paneCache[key] = o }
  function paneSeed(key, pane) { const o = root.paneCache[key] || {}; for (const p in o) pane[p] = o[p] }
  property int sidebarCpu: 0
  property int sidebarMem: 0
  property int sidebarBat: 100
  property string sidebarBatStatus: "Discharging"
  property real sidebarCpuPrevIdle: -1
  property real sidebarCpuPrevTotal: -1
  property var shots: []
  property var videos: []
  property string shotsText: ""
  property string videosText: ""
  property string galleryKind: "shots"
  property string copiedShot: ""
  property string shotPreviewPath: ""
  property var clips: []
  property string clipsText: ""
  property string clipsError: ""
  property string copiedClip: ""
  Timer { id: copyClear; interval: 1200; onTriggered: copiedShot = "" }
  Timer { id: clipCopyClear; interval: 1200; onTriggered: copiedClip = "" }

  Process {
    id: sidebarProc
    command: [
      "sh", "-c",
      "awk '/^cpu / { idle=$5+$6; total=0; for (i=2; i<=NF; i++) total+=$i; print idle; print total }' /proc/stat; " +
      "awk '/MemTotal:/ { total=$2 } /MemAvailable:/ { available=$2 } END { if (total > 0) print (total - available) * 100 / total; else print 0 }' /proc/meminfo; " +
      "for p in /sys/class/power_supply/macsmc-battery /sys/class/power_supply/BAT0 /sys/class/power_supply/BAT1 /sys/class/power_supply/*; do " +
      "[ -r \"$p/type\" ] || continue; [ \"$(cat \"$p/type\")\" = Battery ] || continue; " +
      "case \"$p\" in *hid-*) continue;; esac; [ -r \"$p/capacity\" ] || continue; " +
      "cat \"$p/capacity\"; cat \"$p/status\" 2>/dev/null || echo Unknown; exit; done; echo 100; echo Unknown"
    ]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const lines = text.trim().split("\n")
          if (lines.length >= 5) {
            const idle = parseFloat(lines[0])
            const total = parseFloat(lines[1])
            if (root.sidebarCpuPrevTotal >= 0 && total > root.sidebarCpuPrevTotal) {
              const totalDelta = total - root.sidebarCpuPrevTotal
              const idleDelta = idle - root.sidebarCpuPrevIdle
              root.sidebarCpu = Math.max(0, Math.min(100, Math.round(100 * (totalDelta - idleDelta) / totalDelta)))
            }
            root.sidebarCpuPrevIdle = idle
            root.sidebarCpuPrevTotal = total
            root.sidebarMem = Math.round(parseFloat(lines[2]) || 0)
            const bat = parseFloat(lines[3])
            root.sidebarBat = Number.isFinite(bat) ? Math.max(0, Math.min(100, Math.round(bat))) : 100
            root.sidebarBatStatus = lines[4].trim()
          }
        } catch (_) {}
      }
    }
  }
  // Only the Hub gauges read these.
  Timer {
    interval: 800
    running: root.shouldShow && root.quickMode && root.quickPaneKey === "hub"
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!sidebarProc.running) sidebarProc.running = true
  }

  function scanClips() {
    Quickshell.execDetached(["bash", root.binDir + "/asahi-cliphist", "watch"])
    if (!clipScan.running) clipScan.running = true
  }
  Process {
    id: clipScan
    command: ["bash", root.binDir + "/asahi-cliphist", "list"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (text === root.clipsText) return   // unchanged: no new array (it reset the list: scroll, hover, rows)
        root.clipsText = text
        try {
          const data = JSON.parse(text || "{}")
          root.clips = data.entries || []
          root.clipsError = data.error || ""
        } catch (e) {
          root.clips = []
          root.clipsError = "parse"
        }
      }
    }
  }
  function copyClip(id) {
    if (!id) return
    root.copiedClip = id
    clipCopyClear.restart()
    Quickshell.execDetached(["bash", root.binDir + "/asahi-cliphist", "copy", String(id)])
  }
  function deleteClip(id) {
    if (!id) return
    root.clips = (root.clips || []).filter(c => String(c.id) !== String(id))
    Quickshell.execDetached(["bash", root.binDir + "/asahi-cliphist", "delete", String(id)])
  }
  function wipeClips() {
    root.clips = []
    Quickshell.execDetached(["bash", root.binDir + "/asahi-cliphist", "wipe"])
  }

  function scanShots() {
    shotScan.command = ["sh", "-c", Gallery.scanCommand("shots", Quickshell.env("HOME"))]
    shotScan.running = true
    root.scanVideos()
  }
  function scanVideos() {
    videoScan.command = ["sh", "-c", Gallery.scanCommand("videos", Quickshell.env("HOME"))]
    videoScan.running = true
  }
  Process {
    id: shotScan
    running: false
    stdout: StdioCollector {
      // Unchanged scan = no new array (a new one reset the grid: tiles reloaded on every visit).
      onStreamFinished: if (text !== root.shotsText) { root.shotsText = text; root.shots = Gallery.mapPaths(text) }
    }
  }
  Process {
    id: videoScan
    running: false
    stdout: StdioCollector {
      onStreamFinished: if (text !== root.videosText) { root.videosText = text; root.videos = Gallery.mapPaths(text) }
    }
  }

  function copyShot(p) {
    if (!p) return
    copiedShot = p
    copyClear.restart()
    Quickshell.execDetached([
      "sh", "-c",
      "exec wl-copy --foreground -t \"$(file -b --mime-type \"$1\")\" < \"$1\"",  // PNG or JPEG
      "sh", p
    ])
  }
  function openShot(p) { if (p) Quickshell.execDetached([binDir + "/asahi-launch", "xdg-open", p]) }
  // "Show in folder": Thunar with the file selected (asahi-reveal); the launcher closes so Thunar comes up in front.
  function revealPath(p) {
    if (!p) return
    root.shouldShow = false
    Quickshell.execDetached([binDir + "/asahi-reveal", p])
  }
  function previewShot(p) { if (p) root.shotPreviewPath = p }
  // swappy over the shot itself (asahi-screenshot-annotate). The launcher closes first: it holds the keyboard.
  function annotateShot(p) {
    if (!p) return
    root.shotPreviewPath = ""
    root.closeLauncher()
    Quickshell.execDetached([binDir + "/asahi-launch", binDir + "/asahi-screenshot-annotate", p])
  }
  function deleteShot(p) {
    if (!p) return
    if (root.shotPreviewPath === p) root.shotPreviewPath = ""
    if (root.copiedShot === p) root.copiedShot = ""
    root.shots = (root.shots || []).filter(s => s.path !== p)
    root.videos = (root.videos || []).filter(s => s.path !== p)
    // To the XDG trash (undoable; emptytrash clears it), the cached thumbnail goes for good. No rescan:
    // the list is already filtered, and a scan racing the detached delete brought the tile back.
    Quickshell.execDetached([
      "sh", "-c",
      "gio trash -- \"$1\"; rm -f -- \"$2\"",
      "sh", p, Gallery.thumbPath(p, Quickshell.env("HOME"))
    ])
  }

  property var storageMounts: []
  property var storageHomeDirs: []
  property real storageHomeTotal: 0
  property string storageStatus: "idle"
  property string storageUpdated: ""
  property string storageError: ""
  // Last full scan (df + du) persists here; reused until older than 2 days or Refresh.
  readonly property string storageCachePath: Quickshell.env("HOME") + "/.local/state/asahi/storage.json"
  readonly property real storageMaxAgeMs: 2 * 24 * 3600 * 1000
  property real storageAt: 0
  property string storageDfText: ""

  // asahi-storage-mounts JSON: one entry per filesystem, `mounts` lists every mount point of it (/ + /home).
  // Empty output (failed scan) and a pre-JSON cache throw: no du / cache write, the cache load is dropped and rescans.
  function parseStorageMounts(text) {
    root.storageMounts = JSON.parse(text)
  }

  function parseStorageHomeDirs(text) {
    const dirs = []
    let total = 0
    const lines = (text || "").trim().split("\n")
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i]
      if (line.indexOf("TOTAL ") === 0) {
        total = Number(line.substring(6)) || 0
        continue
      }
      const tab = line.indexOf("\t")
      if (tab < 0) continue
      const bytes = Number(line.substring(0, tab)) || 0
      const path = line.substring(tab + 1)
      if (!path) continue
      dirs.push({
        path: path,
        name: Data.tildify(path, root.homeDir),
        bytes: bytes,
        pct: total > 0 ? Math.round(bytes * 100 / total) : 0
      })
    }
    root.storageHomeTotal = total > 0 ? total : dirs.reduce((s, d) => s + d.bytes, 0)
    const maxBytes = dirs.length > 0 ? dirs[0].bytes : 1
    for (let j = 0; j < dirs.length; j++) {
      dirs[j].bar = maxBytes > 0 ? dirs[j].bytes / maxBytes : 0
    }
    root.storageHomeDirs = dirs
  }

  function scanStorageHomeDirs() {
    const home = root.homeDir
    // One walk of $HOME: depth-1 entries plus the home line itself, which becomes TOTAL.
    storageDuProc.command = [
      "sh", "-c",
      "du -ab -d1 \"$1\" 2>/dev/null | sort -rn | awk -F'\\t' -v h=\"$1\" '$2 == h { print \"TOTAL \" $1; next } { print }' | head -21",
      "sh", home
    ]
    storageDuProc.running = true
  }

  function scanStorage(force) {
    if (storageDfProc.running || storageDuProc.running) return
    if (!force && Date.now() - root.storageAt < root.storageMaxAgeMs) return
    root.storageStatus = "scanning"
    root.storageError = ""
    storageDfProc.running = true
  }

  function storageFinished(at) {
    root.storageAt = at
    root.storageStatus = "ready"
    root.storageUpdated = Qt.formatDateTime(new Date(at), "ddd HH:mm")
  }

  // Calculator history, results and ans survive qs restarts (it reloads on every config save).
  FileView {
    id: calcStateFile
    path: root.calcStatePath
    blockLoading: true
    printErrors: false
    onLoaded: {
      const st = CalcHist.loadState(calcStateFile.text())
      root.calcHistory = st.history
      root.calcResults = st.results
      root.calcAns = st.ans
    }
  }

  FileView {
    id: storageCacheFile
    path: root.storageCachePath
    blockLoading: true
    printErrors: false
    onLoaded: {
      try {
        const data = JSON.parse(storageCacheFile.text())
        root.parseStorageMounts(data.df)
        root.parseStorageHomeDirs(data.du)
        root.storageFinished(Number(data.at) || 0)
      } catch (e) {}
    }
  }

  Process {
    id: storageDfProc
    running: false
    command: [root.binDir + "/asahi-storage-mounts"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.parseStorageMounts(text)
          root.storageDfText = text
          root.scanStorageHomeDirs()
        } catch (e) {
          root.storageError = "Mount scan failed"
          root.storageStatus = "error"
        }
      }
    }
  }

  // External disks: the Storage pane's Mount / Unmount / Unlock / Lock / Eject. Here, not in the pane: a pane goes with a tile
  // switch and its Process is killed with it. usbBusy = "<verb> <device>"; a failure while the pane is gone is a card.
  property string usbBusy: ""
  property string usbError: ""
  // `secret`: an unlock passphrase, written to the script's stdin (argv is ps-visible).
  function usbAction(args, secret) {
    if (usbActionProc.running) return
    root.usbError = ""
    root.usbBusy = args.join(" ")
    usbActionProc.pending = secret || ""
    usbActionProc.stdinEnabled = true
    usbActionProc.command = [root.binDir + "/asahi-usb-storage"].concat(args)
    usbActionProc.running = true
  }
  Process {
    id: usbActionProc
    property string pending: ""
    stdinEnabled: true
    // Closing stdin ends udisksctl's --key-file read.
    onStarted: { write(pending); pending = ""; stdinEnabled = false }
    stderr: StdioCollector { id: usbActionErr; waitForEnd: true }
    onExited: code => {
      const verb = root.usbBusy.split(" ")[0]
      const err = String(usbActionErr.text || "").trim()
      const seen = root.shouldShow && root.quickMode && root.quickPaneKey === "storage"
      root.usbError = seen ? err : ""   // else the next visit began with a line about an old try
      root.usbBusy = ""
      if (code !== 0 && !seen) Quickshell.execDetached(["notify-send", "-a", "Storage", "Could not " + verb + " the drive", err])
    }
  }

  Process {
    id: storageDuProc
    running: false
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.parseStorageHomeDirs(text)
          root.storageFinished(Date.now())
          storageCacheFile.setText(JSON.stringify({ at: root.storageAt, df: root.storageDfText, du: text }))
        } catch (e) {
          root.storageError = "Failed to parse home folders"
          root.storageStatus = "error"
        }
      }
    }
    onExited: (code) => {
      if (code !== 0 && root.storageHomeDirs.length === 0 && root.storageStatus === "scanning") {
        root.storageError = "du failed"
        root.storageStatus = "error"
      }
    }
  }

  // end duplicated procs/data

  // Components for side detail "feature popups" (show exactly the feature windows content in launcher side, per task)
  Component { id: quickHubComp; Item {
    id: quickHubRoot
    anchors.fill: parent
    property string ffTitle: "System"
    property string ffSubtitle: "fastfetch"
    property string ffUptime: ""
    // Wall clock beside the uptime pill; ticks only while shown.
    SystemClock { id: hubClock; precision: SystemClock.Seconds; enabled: root.shouldShow }
    property int ffDiskPct: 0
    property real ffMemTotalBytes: 0
    property var ffLeftRows: []
    property var ffRightRows: []
    // Facts that have a pane of their own: a click on the row opens it (the gauges carry theirs as `pane`).
    readonly property var ffPanes: ({ Host: "hardware", Kernel: "hardware", CPU: "hardware", GPU: "hardware",
      Display: "monitors", Disk: "storage", IP: "network", Bat: "battery" })
    readonly property int ffIconWidth: Math.max(32, root.fontPx(18) + 12)
    readonly property int ffLabelWidth: Math.max(68, Math.round(root.fontPx(10) * 4.8))
    readonly property var ffGridRows: {
      const left = quickHubRoot.ffLeftRows || []
      const right = quickHubRoot.ffRightRows || []
      const n = Math.max(left.length, right.length)
      const out = []
      for (let i = 0; i < n; i++) {
        out.push(i < left.length ? left[i] : { key: "", icon: "", value: "" })
        out.push(i < right.length ? right[i] : { key: "", icon: "", value: "" })
      }
      return out
    }

    Component {
      id: ffInfoRowDelegate
      RowLayout {
        required property var modelData
        visible: !!(modelData && (modelData.key || modelData.value))
        Layout.fillWidth: true
        Layout.fillHeight: false
        Layout.preferredWidth: 1
        Layout.alignment: Qt.AlignTop
        spacing: 8
        // A fact with a pane of its own opens it (ffPanes).
        readonly property string pane: (modelData && quickHubRoot.ffPanes[modelData.key]) || ""
        HoverHandler { id: factHover; enabled: pane !== ""; cursorShape: Qt.PointingHandCursor }
        TapHandler { enabled: pane !== ""; onTapped: root.expandQuick(pane) }
        readonly property string rowValue: {
          if (modelData && modelData.key === "Mem") {
            return root.prettyBytes(quickHubRoot.ffMemTotalBytes * root.sidebarMem / 100)
              + " / " + root.prettyBytes(quickHubRoot.ffMemTotalBytes)
              + " (" + root.sidebarMem + "%)"
          }
          return (modelData && modelData.value) || "—"
        }

        // Tinted glyph tile, same as the Battery / Bluetooth / recorder rows.
        Rectangle {
          Layout.preferredWidth: quickHubRoot.ffIconWidth
          Layout.preferredHeight: quickHubRoot.ffIconWidth
          Layout.alignment: Qt.AlignVCenter
          radius: Style.menuRadiusMd
          color: Qt.alpha(modelData.accent || Style.m3onSurfaceVariant, factHover.hovered ? 0.30 : 0.14)
          Text {
            anchors.centerIn: parent
            text: modelData.icon || ""
            color: modelData.accent || Style.m3onSurfaceVariant
            font.pixelSize: root.fontPx(18)   // ~0.6 of the tile, like the rail discs
            font.family: root.uiFont
          }
        }
        Text {
          Layout.preferredWidth: quickHubRoot.ffLabelWidth
          Layout.minimumWidth: quickHubRoot.ffLabelWidth
          Layout.maximumWidth: quickHubRoot.ffLabelWidth
          Layout.alignment: Qt.AlignVCenter
          text: (modelData.key || "")
          color: Style.m3onSurfaceVariant
          font.pixelSize: root.fontPx(10)
          font.family: root.uiSans
          font.weight: Font.Medium
          font.variableAxes: Style.wghtTitle
          horizontalAlignment: Text.AlignLeft
          elide: Text.ElideNone
        }
        Text {
          Layout.fillWidth: true
          Layout.alignment: Qt.AlignVCenter
          text: rowValue
          color: Style.m3onSurface
          font.pixelSize: root.fontPx(10)
          font.variableAxes: Style.wghtBody
          // Machine strings (kernel release, address) in the data mono.
          font.family: modelData.key === "Kernel" || modelData.key === "IP" ? Style.fontData : root.uiSans
          // Guard on width so the first 0-wide pass does not wrap
          // one grapheme per line. Shared GridLayout rows keep wrap aligned.
          wrapMode: width > 80 ? Text.WordWrap : Text.NoWrap
          elide: Text.ElideRight
          maximumLineCount: width > 80 ? 2 : 1
        }
      }
    }

    function formatUptime(ms) {
      const sec = Math.max(0, Math.floor(Number(ms) / 1000))
      const days = Math.floor(sec / 86400)
      const hrs = Math.floor((sec % 86400) / 3600)
      const mins = Math.floor((sec % 3600) / 60)
      if (days > 0) return days + "d " + hrs + "h " + mins + "m"
      if (hrs > 0) return hrs + "h " + mins + "m"
      return mins + "m"
    }
    function ffRow(key, icon, accent, value) {
      return { key: key, icon: icon, accent: accent, value: value }
    }
    function parseFastfetch(text) {
      try {
        const data = JSON.parse((text || "").trim() || "[]")
        function one(type) {
          for (let i = 0; i < data.length; i++) {
            if (data[i] && data[i].type === type && data[i].result) return data[i].result
          }
          return null
        }
        const title = one("Title") || {}
        const os = one("OS") || {}
        const host = one("Host") || {}
        const kernel = one("Kernel") || {}
        const pkgs = one("Packages") || {}
        const cpu = one("CPU") || {}
        const gpus = one("GPU") || []
        const gpu = gpus.length > 0 ? gpus[0] : {}
        const mem = one("Memory") || {}
        const disks = one("Disk") || []
        const disk = disks.find(d => d.mountpoint === "/") || disks[0] || {}
        const displays = one("Display") || []
        const display = displays.length > 0 ? displays[0] : {}
        const wm = one("WM") || {}
        const ips = one("LocalIp") || []
        const ip = ips.find(x => x.defaultRoute && x.defaultRoute.ipv4) || ips[0] || {}
        const bats = one("Battery") || []
        const bat = bats.length > 0 ? bats[0] : {}
        const uptime = one("Uptime") || {}
        const diskBytes = disk.bytes || {}
        const memTotal = Number(mem.total) || 0
        const diskTotal = Number(diskBytes.total) || 0
        // fastfetch sends no `used` for the LUKS btrfs root (only total + free): the gauge read 0 %.
        const diskUsed = Number(diskBytes.used) || Math.max(0, diskTotal - (Number(diskBytes.free) || diskTotal))
        const out = display.output || {}
        const scaled = display.scaled || out
        const refresh = out.refreshRate ? (" · " + Math.round(out.refreshRate) + " Hz") : ""
        const scale = (out.width && scaled.width && out.width !== scaled.width)
          ? (" · " + Number((out.width / scaled.width).toFixed(2)) + "×") : ""
        const batteryStatus = Array.isArray(bat.status) ? bat.status.join(", ") : (bat.status || "")
        quickHubRoot.ffTitle = (title.userName && title.hostName)
          ? (title.userName + "@" + title.hostName) : (host.name || "System")
        quickHubRoot.ffSubtitle = os.prettyName || os.name || "fastfetch"
        quickHubRoot.ffUptime = quickHubRoot.formatUptime(uptime.uptime)
        quickHubRoot.ffDiskPct = root.storagePct(diskUsed, diskTotal)
        quickHubRoot.ffMemTotalBytes = memTotal
        // Header already shows user@host, OS, and uptime — keep the well
        // to short one-line facts that fit the leftover pane width.
        quickHubRoot.ffLeftRows = [
          // "Apple MacBook Pro (14-inch, M2 Pro, 2023)" → "MacBook Pro 14″ · 2023" (CPU row names the chip).
          quickHubRoot.ffRow("Host", "󰌢", Style.sky, (host.name || host.family || "—")
            .replace(/^Apple (.+) \((\d+)-inch, [^,]+, (\d{4})\)$/, "$1 $2″ · $3")),
          quickHubRoot.ffRow("Kernel", "󰌽", Style.teal, kernel.release || "—"),
          quickHubRoot.ffRow("Pkgs", "󰏖", Style.mauve,
            (pkgs.flatpakUser || 0) + " flatpak · " + (pkgs.rpm || 0) + " rpm"),
          quickHubRoot.ffRow("CPU", "󰍛", Style.orange,
            (cpu.cpu || "—") + (cpu.cores && cpu.cores.logical ? (" (" + cpu.cores.logical + ")") : "")),
          quickHubRoot.ffRow("GPU", "󰢮", Style.menuIndigo,
            (gpu.name || "—") + (gpu.coreCount ? (" (" + gpu.coreCount + ")") : "")),
          quickHubRoot.ffRow("Mem", "󰘚", Style.lavender, "")  // value: rowValue (live sidebarMem)
        ]
        quickHubRoot.ffRightRows = [
          quickHubRoot.ffRow("Display", "󰍹", Style.sapphire,
            (out.width || scaled.width || "?") + "×" + (out.height || scaled.height || "?")
              + scale + refresh
              + (display.name ? (" · " + display.name) : "")),
          quickHubRoot.ffRow("WM", "󰖯", Style.green, (wm.prettyName || wm.processName || "—")
            + (wm.version ? " " + wm.version : "")
            + (wm.protocolName ? " (" + wm.protocolName + ")" : "")),
          // fastfetch's parent is qs, not the user's shell.
          quickHubRoot.ffRow("Shell", "󰆍", Style.yellow, (Quickshell.env("SHELL") || "").split("/").pop() || "—"),
          quickHubRoot.ffRow("Disk", "󰋊", Style.menuIndigo,
            root.prettyBytes(diskUsed) + " / " + root.prettyBytes(diskTotal)
              + (disk.filesystem ? (" · " + disk.filesystem) : "")),
          quickHubRoot.ffRow("IP", "󰩠", Style.cyan, ip.ipv4 || "—"),
          quickHubRoot.ffRow("Bat", "󰁹", Style.green,
            (bat.capacity !== undefined ? (Math.round(bat.capacity) + "%") : "—")
              + (batteryStatus ? (" · " + batteryStatus) : ""))
        ]
      } catch (_) {
        quickHubRoot.ffLeftRows = [quickHubRoot.ffRow("fastfetch", "󰀦", Style.red, "unavailable")]
        quickHubRoot.ffRightRows = []
      }
    }
    function refreshFastfetch() {
      if (!ffProc.running) ffProc.running = true
    }

    Process {
      id: ffProc
      // Explicit structure: exactly the modules parseFastfetch reads (the user config's default
      // module list lacks most of them, leaving dashes on the card).
      command: ["fastfetch", "--format", "json", "--structure",
        "Title:OS:Host:Kernel:Uptime:Packages:Display:WM:CPU:GPU:Memory:Disk:LocalIp:Battery"]
      stdout: StdioCollector { onStreamFinished: { root.hubFastfetch = text; quickHubRoot.parseFastfetch(text) } }
    }
    Timer {
      interval: 60000
      running: root.shouldShow && root.quickMode && root.quickPaneKey === "hub"
      repeat: true
      triggeredOnStart: true
      onTriggered: quickHubRoot.refreshFastfetch()
    }
    // The last answer first (the card stayed blank until fastfetch returned); the Timer refreshes it.
    Component.onCompleted: if (root.hubFastfetch) quickHubRoot.parseFastfetch(root.hubFastfetch)

    ColumnLayout {
      anchors.fill: parent
      spacing: 12

      // User card: logo tile, user@host, uptime + clock chips.
      Rectangle {
        Layout.fillWidth: true
        implicitHeight: userRow.implicitHeight + 2 * Style.menuHeroPad
        radius: Style.menuPaneRadius
        color: Style.m3container
        RowLayout {
          id: userRow
          anchors.fill: parent
          anchors.margins: Style.menuHeroPad
          spacing: Style.menuHeroGap
          Rectangle {
            // Hero tile: one size in every pane (Layout.preferred*: a RowLayout never re-reads `width` after a screen change).
            Layout.preferredWidth: Math.round(36 * root.uiFontScale); Layout.preferredHeight: Layout.preferredWidth; radius: Style.menuRadiusMd
            color: Style.m3primaryContainer
            Text { anchors.centerIn: parent; text: "󰣛"; color: Style.m3primary; font.family: root.uiFont; font.pixelSize: Math.round(22 * root.uiFontScale) }
          }
          ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            Text { Layout.fillWidth: true; text: quickHubRoot.ffTitle; color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(17); font.variableAxes: Style.opsz(root.fontPx(17)); font.weight: Font.DemiBold; elide: Text.ElideRight }
            Text { Layout.fillWidth: true; text: quickHubRoot.ffSubtitle; color: Style.m3onSurfaceVariant; font.family: root.uiSans; font.pixelSize: root.fontPx(11); elide: Text.ElideRight }
          }
          Rectangle {
            implicitWidth: upRow.implicitWidth + 22; implicitHeight: upRow.implicitHeight + 12
            radius: Style.menuRadiusFull; color: Style.m3tertiaryContainer
            Row {
              id: upRow; anchors.centerIn: parent; spacing: 6
              Text { text: "󰅐"; color: Style.m3onSurface; font.family: root.uiFont; font.pixelSize: root.fontPx(15); anchors.verticalCenter: parent.verticalCenter }
              Text { text: "up " + (quickHubRoot.ffUptime || "…"); color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(11); font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
            }
          }
          Rectangle {
            implicitWidth: clockRow.implicitWidth + 22; implicitHeight: clockRow.implicitHeight + 12
            radius: Style.menuRadiusFull; color: Style.m3secondaryContainer
            Row {
              id: clockRow; anchors.centerIn: parent; spacing: 6
              Text { text: "󰥔"; color: Style.m3onSurface; font.family: root.uiFont; font.pixelSize: root.fontPx(15); anchors.verticalCenter: parent.verticalCenter }
              Text {
                text: Qt.formatTime(hubClock.date, "HH:mm:ss"); color: Style.m3onSurface; font.family: root.uiSans
                font.pixelSize: root.fontPx(11); font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter
                font.features: Style.fontTabular   // a ticking clock: proportional digits resized the pill every second
              }
            }
          }
        }
      }

      // Gauges: CPU / memory / storage / battery rings.
      // Spare pane height grows the rings up to a cap; the rest goes to the facts card.
      RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: Math.round(root.launcherGeom.rowHTall * 2.7)
        Layout.preferredHeight: Layout.maximumHeight
        Layout.maximumHeight: Math.round(root.launcherGeom.rowHTall * 3.6)
        spacing: 12
        Repeater {
          model: [
            { label: "CPU", icon: "󰍛", key: "cpu", r: Style.menuRadiusLg },
            { label: "Memory", icon: "󰘚", key: "ram", r: Style.menuRadiusLg },
            { label: "Storage", icon: "󰋊", key: "disk", r: Style.menuRadiusLg, pane: "storage" },
            { label: "Battery", icon: "󰁹", key: "bat", r: Style.menuRadiusLg, pane: "battery" }
          ]
          delegate: Rectangle {
            required property var modelData
            required property int index
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: modelData.r
            color: Style.m3container
            // A gauge with a pane of its own opens it.
            Rectangle { anchors.fill: parent; radius: parent.radius; color: Style.m3stateHover; visible: gaugeMa.containsMouse }
            MouseArea {
              id: gaugeMa
              anchors.fill: parent
              enabled: !!modelData.pane
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.expandQuick(modelData.pane)
            }
            Menu.MenuHudDial {
              anchors.fill: parent
              anchors.margins: 12
              value: ({ cpu: root.sidebarCpu, ram: root.sidebarMem, disk: quickHubRoot.ffDiskPct, bat: root.sidebarBat })[modelData.key]
              accent: ({ cpu: Style.orange, ram: Style.sky, disk: Style.m3secondary,
                bat: root.sidebarBat < 20 && root.sidebarBatStatus !== "Charging" ? Style.red : Style.green })[modelData.key]
              label: modelData.label
              icon: modelData.icon
              fontFamily: root.uiFont
              labelFamily: root.uiSans
              sweepDelay: root.cascadeNow() ? 0 : -1   // sweep on open only, not on a pane switch
            }
          }
        }
      }

      // Facts card: fills the rest. Row gaps flex between baseGap and 2× baseGap and the
      // rows stay centred, so spare height neither piles up below nor stretches the list.
      Rectangle {
        id: ffInfoCard
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: Math.max(72, ffInfoBody.rowsH + ffInfoBody.baseGap * Math.max(0, ffInfoBody.rowCount - 1)
          + 2 * Style.menuCardPad + ffKicker.h)
        radius: Style.menuPaneRadius
        color: Style.m3container
        GridLayout {
          id: ffInfoBody
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.verticalCenterOffset: ffKicker.h / 2
          anchors.margins: Style.menuCardPad
          columns: 2
          columnSpacing: 24
          readonly property var cells: children.filter(c => c.modelData !== undefined)
          readonly property int rowCount: Math.ceil(cells.length / 2)
          readonly property real rowsH: {
            let h = 0
            for (let i = 0; i < cells.length; i += 2)
              h += Math.max(cells[i].implicitHeight, i + 1 < cells.length ? cells[i + 1].implicitHeight : 0)
            return h
          }
          readonly property int baseGap: Math.max(10, Math.round(root.fontPx(7)))
          rowSpacing: rowCount > 1
            ? Math.round(Math.min(2 * baseGap, Math.max(baseGap, (ffInfoCard.height - 2 * Style.menuCardPad - ffKicker.h - rowsH) / (rowCount - 1))))
            : baseGap
          Repeater {
            model: quickHubRoot.ffGridRows
            delegate: ffInfoRowDelegate
          }
        }
        // Kicker: the shell prompt the facts below are the output of (static).
        Text {
          id: ffKicker
          readonly property real h: visible ? height + 4 : 0
          visible: /.@/.test(quickHubRoot.ffTitle)   // user@host
          anchors { left: parent.left; right: parent.right; top: parent.top; margins: Style.menuCardPad }
          text: quickHubRoot.ffTitle + ":~$ fastfetch"
          textFormat: Text.PlainText
          color: Style.menuAccent
          font.family: Style.fontData; font.pixelSize: root.fontPx(10)
          elide: Text.ElideRight
        }
      }
    }

  } }
  Component { id: quickScreenshotsComp; Panes.ScreenshotsPane { root: launcherSelf } }
  Component { id: quickMediaComp; Panes.MediaPane { root: launcherSelf } }
  Component { id: quickNetworkComp; Panes.NetworkPane { root: launcherSelf } }
  Component { id: quickMonitorsComp; Panes.MonitorsPane { root: launcherSelf } }
  Component { id: quickTempComp; Panes.TempPane { root: launcherSelf } }
  Component { id: quickBatteryComp; Panes.BatteryPane { root: launcherSelf } }
  Component { id: quickBtComp; Panes.BluetoothPane { root: launcherSelf } }
  Component { id: quickStorageComp; Panes.StoragePane { root: launcherSelf } }
  Component { id: quickHardwareComp; Panes.HardwarePane { root: launcherSelf } }
  Component { id: quickBackupComp; Panes.BackupPane { root: launcherSelf } }
  Component { id: quickClipboardComp; Panes.ClipboardPane { root: launcherSelf } }
  Component { id: quickServersComp; Panes.ServersPane { root: launcherSelf } }
  Component { id: quickSaverComp; Panes.ScreensaverPane { root: launcherSelf } }

  Component { id: quickDefaultComp; Item {
    anchors.fill: parent
    Text { anchors.centerIn: parent; text: "select a quick tile"; color: Style.menuInkDeep; font.pixelSize: 10; font.family: root.uiFont }
  } }

  function quickDetailFor(key) {
    switch (key) {
      case "hub": return quickHubComp
      case "screenshots": return quickScreenshotsComp
      case "media": return quickMediaComp
      case "network": return quickNetworkComp
      case "monitors": return quickMonitorsComp
      case "temp": return quickTempComp
      case "battery": return quickBatteryComp
      case "bluetooth": return quickBtComp
      case "storage": return quickStorageComp
      case "hardware": return quickHardwareComp
      case "backup": return quickBackupComp
      case "clipboard": return quickClipboardComp
      case "servers": return quickServersComp
      case "screensaver": return quickSaverComp
      default: return quickDefaultComp
    }
  }

  // Binding must read quickPaneKey in-body so the Loader actually swaps.
  // No key yet = no pane: entering Quick, `quickMode` updates before `quickPaneKey`, and the placeholder built first
  // (then the real pane swapped in: two fades).
  readonly property var quickPaneComp: {
    const k = root.quickPaneKey
    return k ? root.quickDetailFor(k) : null
  }

  function navFor(target) {
    return Data.categoryNav.find(n => n.target === target) || null
  }

  // Prefix modes borrow their category's glyph so the header reads the same
  // whether the view was opened from the nav row or by typing the prefix.
  readonly property string sectionIcon: {
    const q = root.query.trim()
    const target = root.categoryFilter !== "" ? root.categoryFilter
      : q.startsWith(":") ? "Actions"
      : q.startsWith(",") ? "Windows"
      : q.startsWith("?") ? "Keys"
      : q.startsWith(";") ? "Emoji"
      : (q.startsWith("@") || q.startsWith("!")) ? "Websearch"
      : q.startsWith("#") ? "Zotero"
      : root.fileTerm(q) !== null ? Data.fileCategory : ""
    if (root.calcMode) return "󰃬"   // `=` after leaving a prefix mode by Backspace keeps its category
    if (root.projectMode) return "󰳏"
    return root.navFor(target)?.icon || ""
  }

  readonly property bool calcMode: !root.quickMode && root.query.trim().startsWith("=")
  // `~` git projects: a prefix mode without a category, like `=`.
  readonly property bool projectMode: !root.quickMode && Projects.term(root.query) !== null
  // `:def <word>` after Enter: WritingTools' result for this very word (an edited word hides it).
  readonly property bool lookupShown: {
    const q = root.query.trim()
    const word = q.startsWith(":") ? ArgCommands.parseLookup(q.substring(1)) : null
    return !root.quickMode && !!word && !!root.writingTools && root.writingTools.inLauncher && root.writingTools.original === word
  }
  readonly property string sectionName: {
    const q = root.query.trim()
    if (root.calcMode) return "Calculator"
    if (root.projectMode) return "Projects"
    if (root.openWithPath) return "Open with"
    if (root.categoryFilter !== "") return root.navFor(root.categoryFilter)?.title || root.categoryFilter
    if (q.startsWith("!")) return "Web Search"
    if (q.startsWith("@")) return "Documentation"
    if (q.startsWith(":")) return "Actions"
    if (q.startsWith(",")) return "Windows"
    if (q.startsWith("?")) return "Keys"
    if (q.startsWith(";")) return "Emoji"
    if (q.startsWith("#")) return "Zotero"
    if (root.fileTerm(q) !== null) return "Files"
    if (root.dictTerm(q) !== null) return "Dictionary"
    return ""
  }

  readonly property string headerHintText: {
    if (root.quickMode)
      return "↑↓ panel · esc leave"
    if (root.argArmed) return "type argument · ↩ go · tab results"
    if (root.openWithPath) return "↑↓ / tab · ↩ open in it · esc back"
    // Preview off = the narrow list card: the short form (the long one ran into the title).
    if (root.fileMode) return root.filePreviewOn ? "↑↓ / tab · ↩ open · ⌥↩ open with · ⇧↩ show in folder · ⌃↩ copy path · esc back"
      : "↩ open · ⇧↩ show in folder · ⌃↩ copy path"
    if (root.categoryFilter === "Zotero") return "↑↓ / tab · ↩ open · ⇧↩ copy \\cite · ⌃↩ in Zotero · esc back"
    if (root.calcMode) return "↑↓ history · ↩ copy · esc close"
    if (root.projectMode) return "↑↓ / tab · ↩ Neovim · ⌃↩ shell · ⇧↩ Thunar · esc close"
    if (root.categoryFilter === "Keys") return "↓ / tab · ↩ run · esc back"
    return "↓ / tab · ↩ open · esc close"
  }

  readonly property string resultText: {
    const c = root.resultCount
    const s = c !== 1 ? "s" : ""
    const matches = c === 1 ? "match" : "matches"
    const qq = root.query.trim()
    const zt = root.zotTerm(qq)
    if (zt !== null) {
      if (!zt) return root.zotTextOn ? "Title, author, year, citekey or a phrase in the PDFs" : "Title, author, year or citekey"
      if (!root.zotCurrent(zt)) return "Searching Zotero…"
      if (root.zotError) return "Zotero search failed"
      return Papers.zoteroCount(root.zotRows)
    }
    if ((filteredApps.values || [])[0]?.id === "fb-web") return "Nothing matches · ↩ searches the web"
    if (root.openWithPath) {
      const n = root.openWithRows.filter(r => r.special === "open-with").length
      return root.openWithType + " · " + n + " app" + (n !== 1 ? "s" : "")
    }
    if (root.fileTerm(qq) !== null) {
      if (root.fileStatus === "loading") return "Searching files…"
      if (root.fileStatus === "error") return "fd search failed"
      if (root.fileStatus === "prompt") return root.recentFiles.length > 0 ? "Recent files · type to search ~" : "Type after > to search ~"
      if (root.fileStatus === "no-results") return "No files found"
      const count = root.fileItems.length
      return count + (count === 200 ? "+" : "") + " match" + (count !== 1 ? "es" : "") + " · Enter opens"
    }
    if (root.dictTerm(qq) !== null) {
      if (root.dictStatus === "loading") return "Loading dict.cc"
      if (root.dictStatus === "error") return "dict.cc lookup failed"
      if (root.dictStatus === "prompt") return root.argArmed ? "Type a word to translate" : "Tab to type a word"
      if (root.dictStatus === "no-results") return "No translations"
      const lang = root.dictCopyLang === "en" ? "English" : (root.dictCopyLang === "de" ? "German" : "translation")
      return c + " result" + s + " · Return copies " + lang
    }
    if (qq.startsWith(":")) return c + " action" + s
    if (qq.startsWith("?")) return c + " shortcut" + s + " · Enter runs it"
    if (qq.startsWith(",")) return c + " window" + s + " · Enter focuses"
    if (qq.startsWith(";")) return c + " emoji" + s
    if (root.projectMode)
      return projectsProc.running && !root.projects.length ? "Scanning ~ for git repos…" : c + " repo" + s + " · newest commit first"
    if (qq.startsWith("=") || qq.startsWith("!") || qq.startsWith("@")) return c + " result" + s
    if (root.categoryFilter !== "") {
      if (root.quickMode) {
        const n = (root.quickDeck || []).length
        return n + " commands · cluster live"
      }
      if (root.categoryFilter === "App") {
        const n = root.deApps.filter(d => !d.noDisplay && !root.isHiddenApp(d)).length
        return c + " " + matches + " · " + n + " total"
      }
      if (root.categoryFilter === "Actions") {
        const n = (root.quickActions || []).length
        return c + " action" + s + " · " + n + " total"
      }
      if (root.categoryFilter === "Keys") {
        const n = (root.keyBinds || []).length
        return c + " shortcut" + s + " · " + n + " total"
      }
      if (root.categoryFilter === "Websearch") {
        const n = (root.webEngines || []).length
        return c + " engine" + s + " · " + n + " total"
      }
      if (root.categoryFilter === "Emoji") {
        return c + " emoji" + s + " · " + Emoji.EMOJI.length + " total"
      }
      const n = (root.launcherItems || []).filter(x => x.category === root.categoryFilter).length
      return c + " " + matches + " · " + n + " total"
    }
    if (qq.length === 0) {
      const total = (root.launcherItems || []).length + root.deApps.length
      return c + " entries · " + total + " total"
    }
    return c + " " + matches
  }

  onResultCountChanged: {
    const max = Math.max(0, root.resultCount - 1)
    if (!root.quickMode && resultsList && (resultsList.currentIndex > max || resultsList.currentIndex < 0)) {
      resultsList.currentIndex = 0
    }
  }
  onDictVersionChanged: root.resetDictSelection()
  onZotVersionChanged: if (resultsList && root.zotTerm(root.query)) { resultsList.currentIndex = 0; resultsList.positionViewAtBeginning() }
  onFileVersionChanged: { root.resetFileSelection(); if (root.fileMode) Qt.callLater(root.updateFilePreview) }
  onShouldShowChanged: {
    if (root.shouldShow) {
      tmState.reload()   // rail dot: the backup state as of this open
      root.openedAt = Date.now()
      root.openGen++
      chromeHideKick.stop()
      root.panelVisible = true
      root.chromeReveal = 0
      chromeRevealKick.restart()
      root.focusLauncherInput()
    } else {
      root.chromeReveal = 0
      chromeHideKick.restart()
      if (root.writingTools && root.writingTools.inLauncher) root.writingTools.close()
    }
  }

  onCategoryFilterChanged: {
    // The next text change snaps (goUp, Escape home, leaving Quick change the rows without a typed key): no kind is "\n".
    root.typedKind = "\n"
    if (glideTimer.running) root.glideRows(null, null)   // snap: a glide's held card size must not carry into another mode
    // openQuick picks its pane first: entering Quick on index 0 would build the Hub just to drop it.
    const start = root.categoryFilter === "Quick" ? root.quickStartIndex : 0
    root.quickStartIndex = 0
    if (resultsList) resultsList.currentIndex = start
    root.selectedIndex = start
    // Again once the list holds its new rows: the ScriptModel diff carries the current row along (leaving Windows mode
    // landed on the last row, "System", and Enter ran it).
    if (root.categoryFilter !== "Quick") Qt.callLater(() => root.listToTop(true))
    if (root.categoryFilter === "Keys") root.scanKeyBinds()
    if (root.categoryFilter === "System") root.checkPower()
    if (root.categoryFilter === "Windows") { Hyprland.refreshToplevels(); winRefresh.restart() }
    if (root.fileMode) root.scheduleFileLookup()
    else { root.fileItems=[]; root.fileStatus=""; root.filePreviewText=""; root.filePreviewMeta=""; root.pdfPreviewPath="" }
    if (root.categoryFilter === "Quick") root.setSearchQuery("")
    const prefix = Data.categoryPrefix[root.categoryFilter]
    if (prefix && (root.query || "").trim() === "") root.setSearchQuery(prefix)
    if (root.shouldShow) root.focusLauncherInput()
  }

  function currentResultEntry() {
    if (resultsList && resultsList.currentItem && resultsList.currentItem.modelData)
      return resultsList.currentItem.modelData
    if (filteredApps && filteredApps.values && resultsList && resultsList.currentIndex < filteredApps.values.length)
      return filteredApps.values[resultsList.currentIndex]
    return null
  }

  function setSearchQuery(q) {
    root.argCommand = ""
    root.argPlaceholder = ""
    root.query = q || ""
    if (searchInput) searchInput.text = root.query
  }

  function pushCalcHistory(expr, res) {
    const r = Object.assign({}, root.calcResults)
    r[String(expr || "").trim()] = res
    root.calcResults = r
    root.calcHistory = CalcHist.push(root.calcHistory, expr)
    if (isFinite(Number(res))) root.calcAns = res   // not a copied date: "2027-03-03" read back as 2027 (=ans+1 gave 2028)
    root.calcHistIndex = -1
    root.calcDraft = ""
    calcStateFile.setText(CalcHist.saveState(root.calcHistory, root.calcResults, root.calcAns))
  }

  function walkCalcHistory(delta) {
    const q = String(root.query || "")
    if (q.charAt(0) !== "=") return false
    const h = root.calcHistory || []
    if (h.length < 1) return false
    if (root.calcHistIndex < 0) root.calcDraft = q.substring(1)
    const next = CalcHist.step(h, root.calcDraft, root.calcHistIndex, delta)
    root.calcHistLock = true
    root.calcHistIndex = next.index
    root.setSearchQuery("=" + next.text)
    if (searchInput) searchInput.cursorPosition = (searchInput.text || "").length
    root.calcHistLock = false
    // Select the loaded history row (Enter copies its result) and keep it in view; the list scrolls past ~8.
    Qt.callLater(function () {
      const rows = filteredApps.values || []
      const at = rows.findIndex(function (r) { return r.id === "calc-hist-" + root.calcHistIndex })
      resultsList.currentIndex = Math.max(0, at)
      if (at >= 0) resultsList.positionViewAtIndex(at, ListView.Contain)
      else resultsList.positionViewAtBeginning()
    })
    return true
  }

  function armArgument(command, hint) {
    const cmd = command || ""
    if (!cmd) return
    const arg = ArgCommands.argFromQuery(root.query, cmd)
    root.argCommand = cmd
    root.argPlaceholder = hint || ArgCommands.placeholder(cmd)
    root.query = ArgCommands.join(cmd, arg)
    if (searchInput) {
      if (searchInput.text !== arg) searchInput.text = arg
      searchInput.forceActiveFocus()
    }
  }

  function clearArgument() {
    if (!root.argCommand) return
    const cmd = root.argCommand
    root.argCommand = ""
    root.argPlaceholder = ""
    root.query = cmd
    if (searchInput) searchInput.text = cmd
  }

  function tryArmArgument() {
    if (root.argArmed) {
      const arg = searchInput ? String(searchInput.text || "").trim() : ""
      return !arg
    }
    const armed = ArgCommands.tabArm(root.query, root.currentResultEntry(), root.webEngines)
    if (!armed) return false
    root.armArgument(armed.command, armed.placeholder)
    return true
  }

  function activateDeckItem(t) {
    if (!t) return
    if (t.mode) {
      root.expandQuick(t.key || t.mode)
      return
    }
    if (t.ipc) {
      Quickshell.execDetached(["qs", "-c", "remix", "ipc", "call", t.ipc, "toggle"])
      root.shouldShow = false
      return
    }
    if (t.command && t.command.length) {
      Quickshell.execDetached(root.resolveCmd(t.command))
      root.shouldShow = false
    }
  }

  function launchCurrent() {
    if (root.quickMode) {
      root.activateDeckItem((root.quickDeck || [])[root.selectedIndex])
      return
    }
    const entry = root.currentResultEntry()
    if (entry) root.launchApp(entry)
  }

  function focusLauncherInput() {
    Qt.callLater(function() {
      if (!root.quickMode && searchInput) searchInput.forceActiveFocus()
      else if (launcherBox) launcherBox.forceActiveFocus()
    })
  }

  property bool openedByShortcut: false  // opened straight into a pane/category (IPC): Esc closes
  // Hover waits for a real pointer move after open / each layer change: Qt also
  // sends position events when rows reflow under a resting cursor (the cursor
  // shield over launcherBox swallows them until then). After that a row takes the selection only on a real move, and
  // typing / arrows own it until the pointer moves 8 px (the app grid's rule): rows gliding or scrolling under a
  // resting cursor sent position events that took it, and Enter opened the row under the mouse.
  property point lastPointer: Qt.point(NaN, NaN)
  property bool pointerLive: false
  property bool keysOwn: false
  property point keysPointer: Qt.point(NaN, NaN)
  function armKeys() {
    root.keysOwn = true
    root.keysPointer = root.lastPointer
  }
  function pointerMoved(g) {   // true = a real move
    if (root.keysOwn) {
      const ax = isNaN(root.keysPointer.x) ? g.x : root.keysPointer.x
      const ay = isNaN(root.keysPointer.y) ? g.y : root.keysPointer.y
      if (isNaN(root.keysPointer.x)) root.keysPointer = g
      if (Math.abs(g.x - ax) < 8 && Math.abs(g.y - ay) < 8) {
        root.lastPointer = g
        return false
      }
      root.keysOwn = false
    }
    // NaN = unseen; global coords go negative on outputs left of / above eDP-1.
    const seen = !isNaN(root.lastPointer.x)
    const moved = seen && (Math.abs(g.x - root.lastPointer.x) > 1 || Math.abs(g.y - root.lastPointer.y) > 1)
    if (!seen || moved) root.lastPointer = g
    if (moved) root.pointerLive = true
    return moved
  }

  function openLauncher() {
    root.lastPointer = Qt.point(NaN, NaN)
    root.pointerLive = false
    root.keysOwn = false
    root.openedByShortcut = false
    const mon = Hyprland.focusedMonitor
    launcherScreen = mon
      ? (Quickshell.screens.find(s => s.name === mon.name) ?? (Quickshell.screens.length > 0 ? Quickshell.screens[0] : null))
      : (Quickshell.screens.length > 0 ? Quickshell.screens[0] : null)
    launcherWorkspaceId = Hyprland.focusedWorkspace?.id ?? 1
    shouldShow = true
    root.categoryFilter = ""
    root.shotPreviewPath = ""
    root.setSearchQuery("")
    root.checkPower()   // typed "restart" shows the power rows too
    if (resultsList) resultsList.currentIndex = 0
    root.focusLauncherInput()
  }

  function openFileSearch(term) {
    if (!root.shouldShow) root.openLauncher()
    root.setSearchQuery(">" + (term || ""))
    root.focusLauncherInput()
  }

  function openCategory(cat) {
    if (root.shouldShow && cat && root.categoryFilter === cat) { root.closeLauncher(); return }
    if (!root.shouldShow) { root.openLauncher(); root.openedByShortcut = !!cat }
    root.pointerLive = false
    root.categoryFilter = cat || ""
    root.setSearchQuery(Data.categoryPrefix[root.categoryFilter] || "")
    root.selectedIndex = 0
    root.focusLauncherInput()
  }

  // Shortcuts toggle: the pane already showing closes the launcher.
  function openQuick(key) {
    const k = key === "dashboard" ? "hub" : (key === "vpn" ? "network" : (key || "hub"))
    if (root.shouldShow && root.quickMode && root.quickPaneKey === k) { root.closeLauncher(); return }
    if (!root.shouldShow) { root.openLauncher(); root.openedByShortcut = true }
    root.pointerLive = false
    const idx = Math.max(0, (root.quickDeck || []).findIndex(function(t) { return t.mode === k || t.key === k }))
    root.setSearchQuery("")
    root.quickStartIndex = idx
    root.categoryFilter = "Quick"
    root.selectDeckIndex(idx)
  }

  // Backup pane at a folder (IPC `launcher backupAt <path>`): the pane takes the path once.
  property string backupStartPath: ""
  function openBackupAt(path) {
    root.backupStartPath = path
    if (!(root.shouldShow && root.quickMode && root.quickPaneKey === "backup")) root.openQuick("backup")
  }
  // Network pane with the OpenConnect login of a profile (IPC `launcher vpnSignIn <uuid>`: the "VPN dropped" card's
  // Reconnect); the pane takes the uuid once its VPN list is read.
  property string vpnSignInUuid: ""
  function openVpnSignIn(uuid) {
    root.vpnSignInUuid = uuid
    if (!(root.shouldShow && root.quickMode && root.quickPaneKey === "network")) root.openQuick("network")
  }

  function closeLauncher() {
    shouldShow = false
  }

  // A `:def` result link. Close first: the panel (and its signal handler) goes with the launcher.
  function openLookupLink(k) {
    const wt = root.writingTools
    root.closeLauncher()
    wt.openLink(k)
  }

  // Register for direct Hyprland global shortcut (more reliable than spawning `qs ipc` each time).
  // Bound in hypr/conf.d/bindings.lua as hl.dsp.global("quickshell:launcher-toggle")
  GlobalShortcut {
    appid: "quickshell"
    name: "launcher-toggle"
    description: "Toggle launcher"
    onPressed: root.shouldShow ? root.closeLauncher() : root.openLauncher()
  }

  function shQuote(s) {
    return "'" + String(s).replace(/'/g, "'\\''") + "'"
  }

  function luaQuote(s) {
    return JSON.stringify(String(s))
  }

  function appKey(entry) {
    return String(entry?.id || entry?.name || entry?.execString || "")
  }

  function usageNow(u, now) { return u ? u.s * Math.pow(2, -(now - u.t) / 604800000) : 0 }
  function appScore(entry) {
    root.appUsageVersion
    return root.usageNow(root.appUsage[root.appKey(entry)], Date.now())
  }

  function bumpAppUsage(entry) {
    const key = root.appKey(entry)
    if (!key) return
    const now = Date.now()
    const next = {}
    // Apps not opened for ~5 weeks (one launch) drop out.
    for (const k in root.appUsage) if (root.usageNow(root.appUsage[k], now) >= 0.05) next[k] = root.appUsage[k]
    next[key] = { s: root.usageNow(root.appUsage[key], now) + 1, t: now }
    root.appUsage = next
    root.appUsageVersion++
    usageFile.setText(JSON.stringify(next) + "\n")
  }

  // Rail highlight and the right-hand pane stay in lockstep (↑↓ already switches).
  // Pane switch direction: down the rail the new pane comes up from below, up the rail from above (shared axis).
  property int paneDir: 1
  function selectDeckIndex(i) {
    const list = root.quickDeck || []
    const n = list.length
    if (n < 1) return
    const raw = Number(i)
    const idx = Math.max(0, Math.min(n - 1, raw !== raw ? 0 : Math.round(raw)))
    if (idx === root.selectedIndex) return
    root.paneDir = idx > root.selectedIndex ? 1 : -1
    root.selectedIndex = idx
    if (resultsList) resultsList.currentIndex = idx
  }

  function expandQuick(key) {
    const idx = (root.quickDeck || []).findIndex(function(t) { return t.key === key || t.mode === key })
    if (idx >= 0) root.selectDeckIndex(idx)
  }

  function resolveCmd(c) {
    if (!c || c.length === 0) return c
    const first = c[0]
    if (typeof first === "string" && first.indexOf("asahi-") === 0 && first.indexOf("/") < 0) {
      return [root.binDir + "/" + first].concat(c.slice(1))
    }
    return c
  }

  function resolveIconUrl(raw) {
    if (!raw) return ""
    const icon = String(raw)
    if (icon.startsWith("file://")) return icon
    if (icon.charAt(0) === "/") return "file://" + icon
    if (icon.indexOf(".") >= 0 && icon.indexOf("/") >= 0) return icon
    // Prefer the scanned app/device index: Qt's themed cache never re-scans
    // after startup, so apps installed mid-session resolve blank without it.
    const found = root.iconIndex[icon]
    if (found) return "file://" + found
    return Quickshell.iconPath(icon, "")
  }

  function actionMatches(action, term) {
    if (!term) return true
    const values = [action.key, action.name].concat(action.aliases || [])
    return values.some(v => String(v || "").toLowerCase().includes(term))
  }

  // Live state decoration for toggle actions (night light, app actions).
  function actionLabel(a) {
    root.nightVersion
    if (a.key === "nightlight" && root.nightLightOn) return a.name + " ✓"
    if (a.key === "airplane" && Services.BarData.airplane) return a.name + " ✓"
    if (a.key === "app-actions" && root.appActionsOn) return a.name + " ✓"
    if (a.key === "now-playing" && root.nowPlayingOn) return a.name + " ✓"
    return a.name
  }

  function actionGlyph(a) {
    root.nightVersion
    if (a.key === "nightlight" && root.nightLightOn) return "󰽥"
    return a.icon
  }

  function getActionResults(q) {
    const value = (q || "").trim()
    if (!value.startsWith(":")) return null
    const term = value.substring(1).trim().toLowerCase()
    const word = ArgCommands.parseLookup(value.substring(1))
    if (word !== null) {
      if (!word) return [{ id: "lookup-hint", name: "Look up: :def <word>", comment: "definition + translation · Wikipedia, Wiktionary, dict.cc, Kagi", glyph: "󰗚", special: "noop" }]
      return [{ id: "lookup", name: "Look up · " + word, comment: "↩ definition + translation", glyph: "󰗚", special: "lookup", word: word }]
    }
    if (/^timer\s+\S/.test(term)) {
      const t = ArgCommands.parseTimer(value.substring(1), new Date())
      if (!t) return [{ id: "timer-bad", name: "Timer: 10m · 1:30 · 1h15m · at 14:30 [label]", comment: "duration not understood", glyph: "󰔛", special: "noop" }]
      return [{
        id: "timer-add", name: (t.at ? "Ring at " + t.at + " · in " + ArgCommands.formatShort(t.seconds)
          : "Start timer · " + ArgCommands.formatSeconds(t.seconds)) + " · " + t.label,
        comment: "notifies when done · bar chip cancels", glyph: "󰔛", special: "action",
        command: [root.binDir + "/asahi-timer", "add", t.duration, t.label]
      }]
    }
    if (/^night(\s|$)/.test(term)) return root.nightRows(value.substring(1))
    if (/^dnd(\s|$)/.test(term)) return root.dndRows(value.substring(1))
    if (/^awake(\s|$)/.test(term)) return root.awakeRows(value.substring(1))
    const actions = root.quickActions.filter(a => root.actionMatches(a, term))
    if (actions.length === 0) {
      return [{ id: "action-empty", name: "No action found", comment: term, glyph: "󰅙", special: "noop" }]
    }
    return root.groupActions(actions.map(a => root.mapActionEntry(a)))
  }

  // `:` / Actions in sections (idea: omarchy's menu, Trigger › Capture / Toggle, System): the first row of each carries
  // its caption (`head`); within a section the quickActions order stays. Panes and pickers come last (Quick has them).
  function groupActions(rows) {
    const order = Data.actionGroupOrder
    const g = r => Data.actionGroups[r.key] || order[order.length - 1]
    const rank = r => order.indexOf(g(r)) * 1000 + rows.indexOf(r)   // the engine's sort is not stable
    const out = rows.slice().sort((a, b) => rank(a) - rank(b))
    return out.map((r, i) => i === 0 || g(out[i - 1]) !== g(r) ? Object.assign({}, r, { head: g(r) }) : r)
  }

  // ":dnd" alone lists presets; ":dnd 45m" / ":dnd 8:00" / ":dnd off" one row (ArgCommands.parseDnd).
  // ":night" lists the toggle and the schedule (set or how to set one, also while the light is off: the bar's popup
  // only exists while it is on); ":night 22:00 6:30" / ":night off" one row (ArgCommands.parseNight).
  function nightRows(text) {
    root.nightVersion
    const nl = root.binDir + "/asahi-nightlight"
    const sched = root.nightSchedule.split(" ")
    const row = (id, name, comment, args) => ({ id: id, name: name, comment: comment, glyph: "󰖔", special: "action", command: [nl].concat(args) })
    const p = ArgCommands.parseNight(text)
    if (!p) return [{ id: "night-bad", name: "Night light: :night 21:00 7:00 · off", comment: "not understood (two different times)", glyph: "󰖔", special: "noop" }]
    if (p.from) return [row("night-set", "Night light schedule · " + p.from + " → " + p.to, "warm every evening from " + p.from + ", off at " + p.to, ["schedule", p.from, p.to])]
    if (p.off) return [row("night-off", "Night light schedule · off", "the light stays as it is now", ["schedule", "off"])]
    const toggle = row("night-toggle", root.nightLightOn ? "Night light · turn off" : "Night light · turn on",
      sched.length >= 2 ? "now, until the next scheduled change" : "now", ["toggle"])
    return [toggle, sched.length >= 2   // "from to", or "from to sun" (today's sunset → sunrise)
      ? row("night-sched-off", "Schedule · " + (sched[2] === "sun" ? "sunset " : "") + sched[0] + " → " + (sched[2] === "sun" ? "sunrise " : "") + sched[1],
        "↩ turns the schedule off · :night 22:00 6:30 changes it", ["schedule", "off"])
      : { id: "night-sched-hint", name: "No schedule · :night 21:00 7:00", comment: "warm every evening, off in the morning", glyph: "󰖔", special: "noop" }]
  }

  // ":awake" alone lists presets; ":awake 2h" / ":awake 18:00" / ":awake off" one row (ArgCommands.parseAwake). The bar's
  // cup counts down; at the end it restarts hypridle, the idle chain is back (asahi-stay-awake until <epoch>, expire).
  function awakeRows(text) {
    const now = new Date()
    const row = (id, name, until, off) => ({ id: id, name: name, glyph: "󰅶", special: "action",
      comment: off ? "dim, lock and sleep as usual" : "no dim, lock or sleep" + (until ? " · back by itself" : ""),
      command: [root.binDir + "/asahi-stay-awake"].concat(off ? ["off"] : until ? ["until", String(Math.round(until / 1000))] : ["on"]) })
    const p = ArgCommands.parseAwake(text, now)
    if (p) return [p.off ? row("awake-off", "Stay awake · off", 0, true) : row("awake-set", "Stay awake · " + p.label, p.until)]
    if (/^awake\s+\S/i.test(text.trim()))
      return [{ id: "awake-bad", name: "Stay awake: 30m · 2h · 18:00 · off", comment: "not understood", glyph: "󰅶", special: "noop" }]
    const t = now.getTime()
    return [row("awake-30", "Stay awake · for 30 minutes", t + 1800000), row("awake-60", "Stay awake · for 1 hour", t + 3600000),
      row("awake-120", "Stay awake · for 2 hours", t + 7200000), row("awake-240", "Stay awake · for 4 hours", t + 14400000),
      row("awake-on", "Stay awake · until turned off", 0), row("awake-off", "Stay awake · off", 0, true)]
  }

  function dndRows(text) {
    const nc = root.notificationCenter
    const on = !!nc && nc.dndEnabled
    const now = new Date()
    const row = (id, name, until, off) => ({ id: id, name: name, glyph: off ? "󰂚" : "󰂛", special: "dnd", until: until || 0, off: !!off,
      comment: off ? "notifications show again" : "toasts and sounds pause · critical ones still show" })
    const p = ArgCommands.parseDnd(text, now)
    if (p) return [p.off ? row("dnd-off", "Do not disturb · off", 0, true) : row("dnd-set", "Do not disturb · " + p.label, p.until)]
    if (/^dnd\s+\S/i.test(text.trim()))
      return [{ id: "dnd-bad", name: "Do not disturb: 30m · 2h · 8:00 · off", comment: "not understood", glyph: "󰂛", special: "noop" }]
    const morning = ArgCommands.parseDnd("dnd 8:00", now)
    const rows = [row("dnd-30", "Do not disturb · for 30 minutes", now.getTime() + 1800000), row("dnd-60", "Do not disturb · for 1 hour", now.getTime() + 3600000),
      row("dnd-120", "Do not disturb · for 2 hours", now.getTime() + 7200000), row("dnd-8", "Do not disturb · " + morning.label
        + (new Date(morning.until).getDate() !== now.getDate() ? " (tomorrow)" : ""), morning.until),
      row("dnd-on", "Do not disturb · until turned off", 0)]
    return on ? [row("dnd-off", "Do not disturb · off" + (nc.dndUntilText ? " (on until " + nc.dndUntilText + ")" : ""), 0, true)].concat(rows) : rows
  }

  // `app`: the parent entry when `entry` is one of its actions (usage and the launch feedback count the app).
  function launchDesktopEntry(entry, app) {
    root.bumpAppUsage(app || entry)
    root.beginLaunchFeedback((app || entry).name)
    const command = Array.from(entry.command || [])
    const exec = command.length > 0 ? command.map(root.shQuote).join(" ") : String(entry.execString || "")
    if (exec === "") {
      entry.execute()
      return
    }

    const ws = root.launcherWorkspaceId || Hyprland.focusedWorkspace?.id || 1
    Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.focus({ workspace = " + ws + " })"])
    // Terminal=true entries (btop, htop, nvim, cliamp) run inside Ghostty: on their own they start without a window.
    // A desktop action has no runInTerminal of its own: the app's (Terminal=true) holds for its actions too.
    const launchPrefix = (app || entry).runInTerminal ? (binDir + "/asahi-launch-tui ")
      : (command.length > 0 ? (binDir + "/asahi-launch ") : "uwsm-app -- ")
    Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.exec_cmd(" + root.luaQuote("[workspace " + ws + "] " + launchPrefix + exec) + ")"])
  }

  function launchApp(entry) {
    if (!entry) { shouldShow = false; return }
    if (entry.isCategory || entry.target) {
      // Drill into category overview (launcher style) or quick action target
      const tgt = entry.target || entry.category || ""
      if (tgt) {
        root.categoryFilter = tgt
        root.setSearchQuery(Data.categoryPrefix[tgt] || "")
        root.selectedIndex = 0
        if (tgt === Data.fileCategory) root.scheduleFileLookup()
        return
      }
    }
    if (entry.id === "dict-prompt") {
      root.armArgument("dict")
      return
    }
    if (entry.special === "noop" || entry.stale) {
      return
    } else if (entry.special === "dnd") {
      if (root.notificationCenter) root.notificationCenter.setDnd(!entry.off, entry.until)
    } else if (entry.special === "window") {
      root.focusWindowAfterClose(entry.address)
      return
    } else if (entry.special === "bind") {
      root.bindToRun = entry.desc
      root.shouldShow = false
      runBindAfterClose.restart()
      return
    } else if (entry.special === "calc-hist" && (!entry.result || (root.query || "").substring(1).trim() !== entry.expr)) {
      // First activation loads the entry for editing; on the loaded one (↑↓, a second click) it copies.
      root.setSearchQuery("=" + entry.expr)
      root.focusLauncherInput()
      if (searchInput) searchInput.cursorPosition = (searchInput.text || "").length
      return
    } else if (entry.special === "calc" || entry.special === "calc-hist") {
      const res = entry.result || ""
      root.pushCalcHistory((root.query || "").substring(1), res)
      if (res) Quickshell.execDetached(["bash", "-c", "echo -n '" + res.replace(/'/g, "'\\''") + "' | wl-copy"])
    } else if (entry.special === "dict") {
      const copy = entry.copy || ""
      if (copy) Quickshell.execDetached(["sh", "-c", "printf %s \"$1\" | wl-copy", "sh", copy])
    } else if (entry.special === "lookup") {
      // Stays open: the result shows under the row (lookupPanel).
      if (entry.id === "fb-def") root.setSearchQuery(":def " + entry.word)
      if (root.writingTools) root.writingTools.lookUpInLauncher(entry.word)
      return
    } else if (entry.special === "file" && entry.path) {
      Quickshell.execDetached([binDir + "/asahi-launch", "xdg-open", entry.path])
    } else if (entry.special === "open-with") {
      Quickshell.execDetached([binDir + "/asahi-launch", "gtk-launch", entry.app, entry.path])
    } else if (entry.special === "reveal") {
      root.revealPath(entry.path)
    } else if (entry.special === "copy-path") {
      root.copyText(entry.path)
    } else if (entry.special === "zotero") {
      Quickshell.execDetached([binDir + "/asahi-launch", "xdg-open", entry.pdf || entry.select])
    } else if (entry.special === "url") {
      Quickshell.execDetached([binDir + "/asahi-launch"].concat(entry.app ? ["gtk-launch", entry.app, entry.url] : ["xdg-open", entry.url]))
    } else if (entry.special === "emoji") {
      const copy = entry.copy || entry.glyph || ""
      if (copy) Quickshell.execDetached(["sh", "-c", "printf %s \"$1\" | wl-copy", "sh", copy])
    } else if (entry.special === "project") {
      // Neovim in Ghostty, in the repo (asahi-launch-tui: the shell's environment; Ghostty's working-directory = inherit).
      Quickshell.execDetached({ command: [binDir + "/asahi-launch-tui", "nvim", "."], workingDirectory: entry.path })
    } else if (entry.special === "action") {
      if (entry.toggle === "appActions") {   // stays open: the ✓ shows the new state
        root.appActionsOn = !root.appActionsOn
        appActionsFile.setText(root.appActionsOn ? "on\n" : "off\n")
        return
      }
      if (entry.toggle === "nowPlaying") {
        root.nowPlayingOn = !root.nowPlayingOn
        nowPlayingFile.setText(root.nowPlayingOn ? "on\n" : "off\n")
        return
      }
      if (entry.query) {
        root.setSearchQuery(entry.query)
        root.focusLauncherInput()
        return
      }
      if (entry.arm) {   // a prefix command with the typed word as its argument (dict.cc fallback)
        root.setSearchQuery(entry.arm + " " + entry.word)
        root.armArgument(entry.arm)
        return
      }
      if (entry.mode) {
        root.openQuick(entry.mode)
        return
      } else if (entry.ipc) {
        Quickshell.execDetached(["qs", "-c", "remix", "ipc", "call", entry.ipc, "toggle"])
        root.shouldShow = false
        return
      } else if (entry.command && entry.command.length > 0) {
        Quickshell.execDetached(root.resolveCmd(entry.command))
        root.shouldShow = false
      }
    } else if ((entry.special === "web" || entry.special === "doc") && entry.url) {
      if (entry.prefix) {
        root.armArgument("@" + entry.prefix, ArgCommands.placeholder("@" + entry.prefix, entry))
        root.selectedIndex = 0
        return
      }
      const web = ArgCommands.parse(root.query, root.webEngines)
      if (web && web.command.charAt(0) === "@" && web.command.length > 1 && !web.arg) {
        root.armArgument(web.command, ArgCommands.placeholder(web.command, entry))
        return
      }
      let u = entry.url
      if (u.includes("%TERM%")) u = u.replace("%TERM%", "")
      u = u.replace(/\?q=$/, "").replace(/\?s=$/, "").replace(/&text=$/, "").replace(/search\?q=$/, "")
      Quickshell.execDetached([binDir + "/asahi-launch", "xdg-open", u])
    } else if (entry.special === "app" && entry.raw) {
      shouldShow = false
      Qt.callLater(() => root.launchDesktopEntry(entry.raw))
      return
    } else if (entry.special === "app-action" && entry.action) {
      shouldShow = false
      Qt.callLater(() => root.launchDesktopEntry(entry.action, entry.raw))
      return
    } else if (entry.command && entry.command.length > 0) {
      Quickshell.execDetached(root.resolveCmd(entry.command))
    } else if (entry.exec) {
      // Logout / Restart / Shutdown (`confirm`): the first Enter / click only arms it for 3 s.
      if (entry.confirm && root.armedExec !== entry.exec) {
        root.armedExec = entry.exec
        disarmExec.restart()
        if (root.osd && root.osd.toast) root.osd.toast(entry.icon || "󰐥", entry.title, "Again to confirm", 3000)
        return
      }
      root.armedExec = ""
      if (entry.exec.indexOf("asahi-") === 0 && entry.exec.indexOf(" ") < 0) {
        Quickshell.execDetached([root.binDir + "/" + entry.exec])
      } else {
        Quickshell.execDetached(["sh", "-c", entry.exec])
      }
    }
    shouldShow = false
  }

  property string armedExec: ""
  Timer { id: disarmExec; interval: 3000; onTriggered: root.armedExec = "" }

  // Logout / Restart / Restart into macOS / Shutdown: hold Enter or the pointer 1.2 s (mel-edo PowerMenu); the row
  // fills while held and runs when full, an early release drains it and the row says "Hold to confirm".
  property var holdEntry: null
  property real holdProgress: 0
  property string holdHint: ""
  function startHold(entry) {
    if (!entry || !entry.confirm) return false
    if (!holdAnim.running) { root.holdEntry = entry; root.holdHint = ""; holdBack.stop(); holdAnim.restart(); root.checkPower() }
    return true
  }
  function endHold() {
    if (!holdAnim.running) return
    holdAnim.stop()
    root.holdHint = root.holdEntry ? root.holdEntry.exec : ""
    holdHintTimer.restart()
    holdBack.restart()
  }
  NumberAnimation {
    id: holdAnim; target: root; property: "holdProgress"; from: 0; to: 1; duration: 1200; easing.type: Easing.InOutSine
    onFinished: if (root.holdProgress >= 1 && root.holdEntry) {
      const e = root.holdEntry
      root.holdEntry = null; root.holdProgress = 0
      root.armedExec = e.exec   // the hold is the confirmation
      root.launchApp(e)
    }
  }
  NumberAnimation { id: holdBack; target: root; property: "holdProgress"; to: 0; duration: 220; easing.type: Easing.OutCubic; onFinished: root.holdEntry = null }
  Timer { id: holdHintTimer; interval: 1600; onTriggered: root.holdHint = "" }

  function dictTerm(q) {
    const value = (q || "").trim()
    const m = value.match(/^dict(?:\s+(.*))?$/i)
    return m ? (m[1] || "").trim() : null
  }

  function fileTerm(q) {
    const value = (q || "").trim()
    return value.startsWith(">") ? value.substring(1).trim() : null
  }

  function isPrefixSpecial(q) {
    const t = (q || "").trim()
    if (!t) return false
    if (t.startsWith(">") || t.startsWith("@") || t.startsWith(":") || t.startsWith("?")
        || t.startsWith("=") || t.startsWith("!") || t.startsWith(";") || t.startsWith(",") || t.startsWith("#")) return true
    if (Projects.term(t) !== null) return true
    return root.dictTerm(t) !== null
  }

  function resetFileSelection() {
    if (!resultsList || fileTerm(root.query) === null) return
    resultsList.currentIndex = 0
    resultsList.positionViewAtBeginning()
  }

  function scheduleFileLookup() {
    const term = fileTerm(root.query)
    fileDebounce.stop()
    if (term === null) {
      // Already idle: no version bump (each bump re-runs computeFiltered on every keystroke).
      if (root.filePendingTerm === "" && root.fileStatus === "" && root.fileItems.length === 0) return
      root.filePendingTerm = ""
      root.fileStatus = ""
      root.fileItems = []
      root.fileVersion++
      return
    }
    root.filePendingTerm = term
    if (!term) {
      root.fileStatus = "prompt"
      root.fileItems = []
      if (!recentProc.running) recentProc.running = true   // ">" alone: recent files until a term is typed
      root.fileVersion++
      return
    }
    root.fileStatus = "loading"
    root.fileVersion++
    fileDebounce.restart()
  }

  function buildFdArgs(tokens) {
    const args = ["--type", "f", "--max-results", "200"]
    const excludes = Data.fdExcludes
    for (let i = 0; i < excludes.length; i++) {
      args.push("--exclude")
      args.push(excludes[i])
    }
    const raw = tokens.join(" ")
    const hasSlash = raw.indexOf("/") >= 0
    const hasGlob = raw.indexOf("*") >= 0 || raw.indexOf("?") >= 0
    let pattern = tokens.join(".*")
    if (hasSlash) {
      args.push("--glob")
      args.push("--full-path")
      pattern = ((raw[0] === "*" || raw[0] === "/") ? "" : "**/") + raw
    } else if (hasGlob) {
      args.push("--glob")
      pattern = raw
    }
    // "--": a term starting with "-" would otherwise parse as an fd option.
    args.push("--", pattern, Quickshell.env("HOME"))
    return args
  }

  function startFileLookup() {
    const term = root.filePendingTerm
    if (!term || fileProc.running) return
    root.fileRunningTerm = term
    root.fileStatus = "loading"
    root.fileVersion++
    const tokens = term.toLowerCase().split(/\s+/).filter(t => t.length > 0)
    fileProc.command = ["fd"].concat(root.buildFdArgs(tokens))
    fileProc.running = true
  }

  function finishFileLookup(exitCode, stdoutText, stderrText) {
    const term = root.fileRunningTerm
    if (term === root.filePendingTerm && term === fileTerm(root.query)) {
      if (exitCode !== 0) {
        root.fileStatus = "error"
        root.fileItems = [{
          id: "file-error",
          name: "File search failed",
          comment: stderrText.trim() || ("fd exited " + exitCode),
          icon: "",
          glyph: "󰅙",
          special: "noop"
        }]
      } else {
        const paths = stdoutText.split("\n").filter(line => line.length > 0)
        root.fileItems = root.sortFileResults(paths.map(root.formatFileResult), term)
        root.fileStatus = root.fileItems.length > 0 ? "ready" : "no-results"
      }
      root.fileVersion++
    }
    if (root.filePendingTerm && root.filePendingTerm !== term) fileDebounce.restart()
  }

  // Recently used files (asahi-recent-files: recently-used.xbel, newest first; idea: Ryoku), read each time ">" opens.
  property var recentFiles: []
  Process {
    id: recentProc
    command: [root.binDir + "/asahi-recent-files", "40"]
    stdout: StdioCollector {
      onStreamFinished: {
        root.recentFiles = text.split("\n").filter(l => l.length > 0).map(root.formatFileResult)
        root.fileVersion++
      }
    }
  }

  // "Open with…" on a file row (Alt+Enter or the pill; idea: DMS OpenWithModal): the rows become the apps `gio mime` lists
  // for its type, the default first, then "Show in folder" and "Copy path" (his ask); Enter opens the file in the picked
  // one, Esc goes back to the files. No "always use": mimeapps.list is a repo file, edited by hand.
  property string openWithPath: ""   // "" = the file rows
  property string openWithType: ""
  property var openWithRows: []
  property int openWithFrom: 0   // the file row Esc goes back to
  function openWith(path) {
    if (!path || openWithProc.running) return
    openWithProc.forPath = path
    openWithProc.command = ["sh", "-c", "t=$(gio info -a standard::content-type \"$1\" | sed -n 's/^ *standard::content-type: //p'); "
      + "echo \"$t\"; [ -z \"$t\" ] || gio mime \"$t\"", "sh", path]
    openWithProc.running = true
  }
  function closeOpenWith() {
    const i = root.openWithFrom
    root.openWithPath = ""
    root.fileVersion++
    Qt.callLater(() => { resultsList.currentIndex = i; resultsList.positionViewAtIndex(i, ListView.Contain) })
  }
  Process {
    id: openWithProc
    property string forPath: ""
    stdout: StdioCollector {
      onStreamFinished: {
        if (!root.shouldShow || root.currentFilePath() !== openWithProc.forPath) return   // moved on while gio ran
        const p = Data.parseOpenWith(text)
        const rows = [], names = {}
        for (const id of p.ids) {
          const e = DesktopEntries.byId(id)
          // Terminal apps left out: gtk-launch finds no terminal here (GIO does not know Ghostty; asahi-nvim is Neovim in
          // Ghostty). One row per name: Okular registers one id per format.
          if (!e || e.runInTerminal || root.isHiddenApp(e) || names[e.name]) continue
          names[e.name] = true
          rows.push({ id: "ow-" + id, name: e.name, accessory: id === p.def ? "DEFAULT" : "", icon: "󰀻", rawIcon: e.icon || "",
            special: "open-with", app: id, path: openWithProc.forPath, footer: "$ gtk-launch " + id + " " + openWithProc.forPath })
        }
        root.openWithFrom = resultsList.currentIndex
        root.openWithType = p.type
        // Then the file's own actions, as on the bottom line (his ask). Every row has a footer: that line holds the pills.
        const f = openWithProc.forPath
        if (!rows.length)
          rows.push({ id: "ow-none", name: "No app for " + (p.type || "this file"), glyph: "󰀻", special: "noop", path: f, footer: "$ gio mime " + p.type })
        rows.push({ id: "ow-reveal", name: "Show in folder", glyph: "󰉋", special: "reveal", path: f, head: "This file", footer: "$ asahi-reveal " + f },
          { id: "ow-copy", name: "Copy path", glyph: "󰆏", special: "copy-path", path: f, footer: "$ wl-copy " + f })
        root.openWithRows = rows
        root.openWithPath = openWithProc.forPath
        root.fileVersion++
      }
    }
  }

  function getFileResults(q) {
    const term = fileTerm(q)
    if (term === null) return null
    if (root.openWithPath) return root.openWithRows
    if (!term) {
      if (root.recentFiles.length > 0) return root.recentFiles
      return [{ id: "file-prompt", name: "Search files in ~", comment: "Globs: docs/*.txt  Regex: word1 word2", icon: "", glyph: "󰍉", special: "noop" }]
    }
    if (root.fileStatus === "loading") {
      return [{ id: "file-loading", name: "Searching " + term, comment: "Searching ~ with fd", icon: "", glyph: "󰍉", special: "noop" }]
    }
    if (root.fileStatus === "error") return root.fileItems
    if (root.fileItems.length === 0) {
      return [{ id: "file-empty", name: "No files found", comment: term, icon: "", glyph: "󰍉", special: "noop" }]
    }
    return root.fileItems
  }

  function formatFileResult(rawPath) {
    const isDirectory = rawPath.length > 1 && rawPath.endsWith("/")
    const path = isDirectory ? rawPath.substring(0, rawPath.length - 1) : rawPath
    const parts = path.split("/")
    const name = parts.pop() || path
    const parent = parts.join("/") || "/"
    return {
      id: "file-" + path,
      name: name,
      comment: Data.tildify(parent, root.homeDir),
      accessory: isDirectory ? "DIR" : "",
      icon: "",
      glyph: root.fileGlyph(name, isDirectory),
      special: "file",
      path: path,
      isDirectory: isDirectory
    }
  }

  function sortFileResults(items, term) {
    const query = term.toLowerCase()
    return items.sort((a, b) => {
      const ar = root.fileRank(a.name.toLowerCase(), query)
      const br = root.fileRank(b.name.toLowerCase(), query)
      if (ar !== br) return ar - br
      if (a.isDirectory !== b.isDirectory) return a.isDirectory ? -1 : 1
      if (a.name.toLowerCase() !== b.name.toLowerCase()) return a.name.toLowerCase().localeCompare(b.name.toLowerCase())
      return a.path.length - b.path.length
    })
  }

  function fileRank(name, query) {
    if (name === query) return 0
    if (name.startsWith(query)) return 1
    if (name.includes(query)) return 2
    return 3
  }

  function fileGlyph(name, isDirectory) {
    if (isDirectory) return Data.fileIcons.dir || "󰉋"
    const ext = name.includes(".") ? name.split(".").pop().toLowerCase() : ""
    return Data.fileIcons[ext] || Data.fileIcons.file || "󰈔"
  }

  Timer {
    id: fileDebounce
    interval: 250
    onTriggered: root.startFileLookup()
  }

  Process {
    id: fileProc
    stdout: StdioCollector { id: fileStdout }
    stderr: StdioCollector { id: fileStderr }
    onExited: code => root.finishFileLookup(code, fileStdout.text, fileStderr.text)
  }

  // `#` Zotero search (asahi-zotero: zotero.sqlite read-only), 250 ms debounce like the file search. The last rows stay up
  // while a newer term runs (`stale`: Enter is ignored until this term's land); Enter opens the PDF (else the item in Zotero),
  // Shift+Enter copies \cite{citekey}.
  function zotTerm(q) {
    const value = (q || "").trim()
    return value.startsWith("#") ? value.substring(1).trim() : null
  }

  // A bare `#` lists the newest additions (asahi-zotero recent): the paper just saved with the browser connector.
  function scheduleZotLookup() {
    if (root.zotTerm(root.query) !== null) zotDebounce.restart()
    else zotDebounce.stop()
  }

  function startZotLookup() {
    const term = root.zotTerm(root.query)
    if (term === null || zotProc.running) return   // a run in flight starts the next one when it exits
    zotProc.term = term
    zotProc.withText = root.zotTextOn && term !== ""
    // "--": a term starting with "-" (#-x) is no option (argparse failed the run)
    zotProc.command = term ? [root.binDir + "/asahi-zotero", "search"].concat(zotProc.withText ? ["--text"] : [], ["--", term])
      : [root.binDir + "/asahi-zotero", "recent"]
    zotProc.running = true
  }

  Timer { id: zotDebounce; interval: 250; onTriggered: root.startZotLookup() }

  Process {
    id: zotProc
    property string term: ""
    property bool withText: false
    stdout: StdioCollector { id: zotOut }
    stderr: StdioCollector { id: zotErr }
    onExited: code => {
      root.zotError = code === 0 ? "" : (zotErr.text.trim() || "asahi-zotero exited " + code)
      root.zotRows = code === 0 ? Papers.zoteroRows(zotOut.text) : []
      root.zotRowsTerm = zotProc.term
      root.zotRowsText = zotProc.withText
      root.zotVersion++
      const now = root.zotTerm(root.query)
      if (now !== null && !root.zotCurrent(now)) zotDebounce.restart()
    }
  }

  function getZoteroResults(q) {
    const term = root.zotTerm(q)
    if (term === null) return null
    const row = (id, name, comment, glyph) => [{ id: id, name: name, comment: comment, glyph: glyph, tint: "red", special: "noop" }]
    if (!term) {
      // The search hint stays first; the newest additions follow it under their caption.
      const prompt = row("zot-prompt", "Search your Zotero library", "title, author, year or citekey · ↩ opens the PDF · ⇧↩ copies \\cite{…}", "󱉟")
      const recent = root.zotRowsTerm === "" && !root.zotError ? root.zotRows : []
      return prompt.concat(recent.map((r, i) => i === 0 ? Object.assign({}, r, { head: "Recently added" }) : r))
    }
    if (!root.zotCurrent(term) && root.zotRows.length === 0) return row("zot-loading", "Searching " + term, "Zotero library", "󱉟")
    if (root.zotError) return row("zot-error", "Zotero search failed", root.zotError, "󰅙")
    if (root.zotRows.length === 0) return row("zot-empty", "Nothing in your library", term, "󱉟")
    // An older term's rows (also the last open's) act on nothing: a quick ↩ opened the wrong paper.
    return root.zotCurrent(term) ? root.zotRows : root.zotRows.map(r => Object.assign({}, r, { stale: true }))
  }

  function copyText(t) {
    Quickshell.execDetached(["sh", "-c", "printf %s \"$1\" | wl-copy", "sh", t])
  }

  function resetDictSelection() {
    if (!resultsList || dictTerm(root.query) === null) return
    resultsList.currentIndex = 0
    resultsList.positionViewAtBeginning()
  }

  function scheduleDictLookup() {
    const term = dictTerm(root.query)
    dictDebounce.stop()
    if (term === null) {
      if (root.dictPendingTerm === "" && root.dictStatus === "" && root.dictItems.length === 0) return
      root.abortDictXhr()
      root.dictPendingTerm = ""
      root.dictStatus = ""
      root.dictCopyLang = ""
      root.dictError = ""
      root.dictItems = []
      root.dictVersion++
      return
    }
    root.dictPendingTerm = term
    if (!term) {
      root.abortDictXhr()
      root.dictStatus = "prompt"
      root.dictCopyLang = ""
      root.dictError = ""
      root.dictItems = []
      root.dictVersion++
      return
    }
    const q = DictCC.parseQuery(term, root.dictDefaults)
    const cached = q.term ? DictCC.cacheGet(q.sourceLanguage, q.targetLanguage, q.term) : undefined
    if (cached) {
      root.abortDictXhr()
      root.dictStatus = cached.items.length > 0 ? "ok" : "no-results"
      root.dictCopyLang = cached.copyLang
      root.dictError = ""
      root.dictItems = cached.items
      root.dictVersion++
      return
    }
    root.dictStatus = "loading"
    root.dictCopyLang = ""
    root.dictError = ""
    root.dictItems = []
    root.dictVersion++
    dictDebounce.restart()
  }

  function abortDictXhr() {
    const xhr = root.dictXhr
    root.dictXhr = null
    if (xhr) xhr.abort()
  }

  function startDictLookup() {
    const term = root.dictPendingTerm
    if (!term) return
    root.abortDictXhr()
    root.dictStatus = "loading"
    root.dictVersion++
    const q = DictCC.parseQuery(term, root.dictDefaults)
    const xhr = new XMLHttpRequest()
    root.dictXhr = xhr
    xhr.onreadystatechange = () => {
      if (xhr.readyState !== XMLHttpRequest.DONE) return
      if (root.dictXhr !== xhr) return
      root.dictXhr = null
      if (xhr.status !== 200) {
        root.finishDictLookup(term, {
          status: "error",
          copyLang: "",
          error: xhr.status ? "dict.cc " + xhr.status : "Network error",
          items: []
        })
        return
      }
      let result
      try {
        const copyLang = DictCC.copyLangFromUrl(xhr.responseURL || "", q.targetLanguage)
        const items = DictCC.parseHits(xhr.responseText, q.term, copyLang)
        DictCC.cachePut(q.sourceLanguage, q.targetLanguage, q.term, { items: items, copyLang: copyLang, url: "" })
        result = { status: items.length > 0 ? "ok" : "no-results", copyLang: copyLang, error: "", items: items }
      } catch (e) {
        result = { status: "error", copyLang: "", error: "" + e, items: [] }
      }
      root.finishDictLookup(term, result)
    }
    xhr.open("GET", DictCC.buildUrl(q.sourceLanguage, q.targetLanguage, q.term))
    xhr.timeout = 8000
    xhr.send()
  }

  function finishDictLookup(term, result) {
    if (term === root.dictPendingTerm && term === dictTerm(root.query)) {
      root.dictStatus = result.status || "error"
      root.dictCopyLang = result.copyLang || ""
      root.dictError = result.error || ""
      root.dictItems = result.items || []
      root.dictVersion++
    }
    if (root.dictPendingTerm && root.dictPendingTerm !== term) dictDebounce.restart()
  }

  function getDictResults(q) {
    const term = dictTerm(q)
    if (term === null) return null
    if (!term) {
      return [{
        id: "dict-prompt",
        name: "Translate with dict.cc",
        comment: "Tab to type a word · en de Term for language override",
        icon: root.dictIcon,
        special: "noop"
      }]
    }
    if (root.dictStatus === "loading") {
      return [{ id: "dict-loading", name: "Looking up " + term, comment: "dict.cc", icon: root.dictIcon, special: "noop" }]
    }
    if (root.dictStatus === "error") {
      return [{
        id: "dict-error",
        name: "dict.cc lookup failed",
        comment: root.dictError || "Network or parser error",
        icon: root.dictIcon,
        special: "noop"
      }]
    }
    if (root.dictStatus === "no-results" || root.dictItems.length === 0) {
      return [{ id: "dict-empty", name: "No dict.cc results", comment: term, icon: root.dictIcon, special: "noop" }]
    }
    return root.dictItems.map((it, i) => {
      const metaLine = DictCC.metaText(it.meta)
      return {
        id: "dict-" + i,
        name: it.target || it.copy || "",
        comment: (it.source || "") + (metaLine ? " · " + metaLine : ""),
        accessory: (it.copyLang || root.dictCopyLang || "").toUpperCase(),
        icon: root.dictIcon,
        special: "dict",
        copy: it.copy || it.target || ""
      }
    })
  }

  Timer {
    id: dictDebounce
    interval: 150
    onTriggered: root.startDictLookup()
  }

  // websearch: @ uses engines[] (fuzzy lists + prefix direct). ! passes the literal text to Kagi via defaultSearchUrl.
  // Seeded empty; FileView.text() fills from websearch.json (Startpage, wikis, …).
  property var webEngines: []
  property string defaultSearchUrl: "https://kagi.com/search?q=%s"

  // FileView.text() is a method, not a property — passing bare `text` into
  // JSON.parse throws and silently kept the old hardcoded list (no "sp").
  FileView {
    id: websearchConfig
    path: root.websearchJsonPath
    watchChanges: true
    blockLoading: true
    onFileChanged: reload()
    onLoaded: root.parseWebsearchConfig(websearchConfig.text())
    onTextChanged: if (root) root.parseWebsearchConfig(websearchConfig.text())
    onLoadFailed: root.parseWebsearchConfig("")
  }

  // Quickshell rescans the app dirs on any create / rename in them or their parents (~ included) and sends this after
  // each scan, mostly with the same apps: entries two data dirs share (flatpak links in ~/.local/share/applications)
  // come back as new objects, each a remove + insert on `applications.values`. Bindings read `deApps`, the list as of
  // the last finished scan: the in-between lists moved the selection, and a reset to the first row ran on every scan.
  // filteredApps matches rows by id, so the selection stays; the icon index only rescans when the apps or icons changed.
  property var deApps: []
  property string deIds: ""
  Connections {
    target: DesktopEntries
    function onApplicationsChanged() {
      root.deApps = DesktopEntries.applications.values || []
      const ids = root.deApps.map(d => d.id + " " + d.icon).sort().join("\n")   // an update may rename its Icon=
      if (ids !== root.deIds) { root.deIds = ids; iconIndexDebounce.restart() }
    }
  }

  // --- Icon fallback index: one find over the XDG icon dirs into name -> path.
  // SVGs first; awk keeps the first hit per name (~9k lines to JS instead of ~54k).
  function iconIndexScanCommand() {
    return [
      'dirs="$HOME/.icons $HOME/.local/share/icons";',
      'IFS=":"; for d in ${XDG_DATA_DIRS:-/usr/local/share:/usr/share}; do dirs="$dirs $d/icons"; done; unset IFS;',
      '{ for ext in svg png; do',
      '  for base in $dirs; do',
      // Own icon dirs skip dangling links (RPM-era grok-bot.png links: first seen won, "Cannot open"); a stat per link
      // in /usr/share took the scan from 0.2 to 1.1 s.
      '    x=; case $base in "$HOME"/*) x="-xtype f";; esac;',
      '    [ -d "$base" ] && find "$base" \\( -path "*/apps/*" -o -path "*/devices/*" \\) -name "*.$ext" $x 2>/dev/null;',
      '  done;',
      '  find /usr/share/pixmaps -maxdepth 1 -name "*.$ext" 2>/dev/null;',
      'done; } | awk -F/ \'{ n = $NF; sub(/\\.[^.]*$/, "", n); if (!(n in seen)) { seen[n] = 1; print } }\''
    ].join(' ')
  }

  function indexIconLine(path) {
    const value = String(path || "").trim()
    if (value.length === 0) return
    const slash = value.lastIndexOf("/")
    const file = slash >= 0 ? value.slice(slash + 1) : value
    const dot = file.lastIndexOf(".")
    const name = dot > 0 ? file.slice(0, dot) : file
    if (name.length > 0 && root.pendingIconIndex[name] === undefined)
      root.pendingIconIndex[name] = value
  }

  Process {
    id: iconIndexScan
    command: ["bash", "-c", root.iconIndexScanCommand()]
    stdout: SplitParser { onRead: line => root.indexIconLine(line) }
    onStarted: root.pendingIconIndex = ({})
    // Swapping the property re-evaluates every resolveIconUrl binding.
    onExited: root.iconIndex = root.pendingIconIndex
  }

  // Coalesces bursts of app-list changes (a dnf install touches many entries).
  Timer {
    id: iconIndexDebounce
    interval: 750
    onTriggered: if (!iconIndexScan.running) iconIndexScan.running = true
  }

  // --- Hidden desktop entries (launcher.hides: one id per line, # comments).
  function isHiddenApp(a) {
    return root.hiddenAppIds[String((a && a.id) || "")] === true
  }

  function parseHides(text) {
    const next = {}
    const lines = String(text || "").split("\n")
    for (let i = 0; i < lines.length; i++) {
      let id = lines[i].trim()
      if (!id || id.charAt(0) === "#") continue
      if (id.endsWith(".desktop")) id = id.slice(0, -8)
      next[id] = true
    }
    root.hiddenAppIds = next
    root.hiddenVersion++
  }

  FileView {
    id: hidesFile
    path: root.hidesPath
    watchChanges: true
    blockLoading: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.parseHides(hidesFile.text())
    onTextChanged: if (root) root.parseHides(hidesFile.text())
    onLoadFailed: root.parseHides("")
  }

  // --- Nightlight state for the Actions checkmark (written by asahi-nightlight).
  function parseNightState(text) {
    // An empty / cut-short read is asahi-nightlight mid-rewrite: keep the last state (StatusIndicators).
    try { root.nightLightOn = !!JSON.parse(String(text || "").trim()).on } catch (e) { return }
    root.nightVersion++
  }

  // "21:00 07:00" (asahi-nightlight schedule), "" = none.
  property string nightSchedule: ""
  FileView {
    path: root.nightStatePath.replace(/[^/]*$/, "nightlight-schedule")
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { root.nightSchedule = String(text() || "").trim(); root.nightVersion++ }
    onLoadFailed: { root.nightSchedule = ""; root.nightVersion++ }
  }

  FileView {
    id: nightStateFile
    path: root.nightStatePath
    watchChanges: true
    blockLoading: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.parseNightState(nightStateFile.text())
    onTextChanged: if (root) root.parseNightState(nightStateFile.text())
    onLoadFailed: root.parseNightState("")
  }

  FileView {
    id: usageFile
    path: root.usagePath
    blockLoading: true
    printErrors: false
    onLoaded: {
      try { root.appUsage = JSON.parse(usageFile.text()) } catch (e) { root.appUsage = {} }
      root.appUsageVersion++
    }
  }

  FileView {
    id: pinsFile
    path: root.pinsPath
    blockLoading: true
    printErrors: false
    onLoaded: root.pinnedApps = pinsFile.text().split("\n").map(s => s.trim()).filter(s => s !== "")
  }

  FileView {
    id: nowPlayingFile
    path: root.nowPlayingPath
    blockLoading: true
    printErrors: false
    onLoaded: root.nowPlayingOn = nowPlayingFile.text().trim() !== "off"
  }

  FileView {
    id: appActionsFile
    path: root.appActionsPath
    blockLoading: true
    printErrors: false
    onLoaded: root.appActionsOn = appActionsFile.text().trim() !== "off"
  }
  FileView {
    id: filePreviewFile
    path: Quickshell.env("HOME") + "/.local/state/asahi/launcher-file-preview"
    blockLoading: true
    printErrors: false
    onLoaded: root.filePreviewOn = filePreviewFile.text().trim() !== "off"
  }
  FileView {
    id: zotTextFile
    path: Quickshell.env("HOME") + "/.local/state/asahi/launcher-zotero-text"
    blockLoading: true
    printErrors: false
    onLoaded: root.zotTextOn = zotTextFile.text().trim() === "on"
  }

  // --- Keyboard shortcuts: parse `hyprctl binds` into { combo, desc } rows, families folded (Data.foldBinds).
  function scanKeyBinds() {
    if (!keyBindsProc.running) keyBindsProc.running = true
  }

  Process {
    id: keyBindsProc
    command: ["hyprctl", "binds"]
    stdout: StdioCollector {
      onStreamFinished: { root.keyBinds = Data.foldBinds(Data.parseHyprBinds(text)); root.keysVersion++ }
    }
  }

  // --- Launch feedback: "Launching X…" toast when no window shows within 2s.
  // Running apps (open windows, by Wayland app id): app grid + app rows show a dot, the focused app a wider accent pill.
  // Bound to the toplevel list: it changes with windows, not on a timer.
  // app id (and its last dot segment) → open window count
  readonly property var runningIds: {
    const out = {}
    for (const t of ToplevelManager.toplevels.values) {
      const id = String(t.appId || "").toLowerCase()
      if (!id) continue
      const tail = id.split(".").pop()
      out[id] = (out[id] || 0) + 1
      if (tail !== id) out[tail] = (out[tail] || 0) + 1
    }
    return out
  }
  readonly property string activeId: String(ToplevelManager.activeToplevel?.appId || "").toLowerCase()
  function appKeys(d) {
    const out = []
    for (const s of [d?.id, d?.startupClass]) {
      const k = String(s || "").toLowerCase()
      if (k) out.push(k, k.split(".").pop())
    }
    return out
  }
  function windowCount(d) { return Math.max(0, ...root.appKeys(d).map(k => root.runningIds[k] || 0)) }
  // An app's open windows (app grid tooltip): title + workspace, at most `max`.
  function windowsOf(d, max) {
    const keys = root.appKeys(d)
    return (Hyprland.toplevels.values || []).filter(w => {
      const id = String((w.wayland && w.wayland.appId) || "").toLowerCase()
      return id !== "" && (keys.indexOf(id) >= 0 || keys.indexOf(id.split(".").pop()) >= 0)
    }).slice(0, max).map(w => ({ title: w.title || "", ws: w.workspace ? w.workspace.name : "" }))
  }
  function isActive(d) {
    const a = root.activeId
    return a !== "" && root.appKeys(d).some(k => k === a || k === a.split(".").pop())
  }

  function toplevelCount() {
    try { return ToplevelManager.toplevels.values.length } catch (e) { return 0 }
  }

  function beginLaunchFeedback(name) {
    root.launchToplevelCount = root.toplevelCount()
    root.launchActiveToplevel = ToplevelManager.activeToplevel
    root.launchFeedbackName = String(name || "application")
    launchDelay.restart()
    launchTimeout.restart()
  }

  function closeLaunchFeedback() {
    launchDelay.stop()
    launchTimeout.stop()
    if (root.launchOsdOpen) {
      if (root.osd && root.osd.dismissToast) root.osd.dismissToast()
      root.launchOsdOpen = false
    }
  }

  function maybeFinishLaunchFeedback() {
    if (!launchDelay.running && !launchTimeout.running && !root.launchOsdOpen) return
    if (root.toplevelCount() <= root.launchToplevelCount && ToplevelManager.activeToplevel === root.launchActiveToplevel) return
    root.closeLaunchFeedback()
  }

  Timer {
    id: launchDelay
    interval: 2000
    onTriggered: {
      if (root.toplevelCount() > root.launchToplevelCount || ToplevelManager.activeToplevel !== root.launchActiveToplevel) return
      if (root.osd && root.osd.toast) {
        root.launchOsdOpen = true
        root.osd.toast("󱓞", "Launching " + root.launchFeedbackName + "…", "", 0)
      }
    }
  }

  Timer {
    id: launchTimeout
    interval: 15000
    onTriggered: root.closeLaunchFeedback()
  }

  Connections {
    target: ToplevelManager
    function onActiveToplevelChanged() { root.maybeFinishLaunchFeedback() }
  }

  Connections {
    target: ToplevelManager.toplevels
    function onValuesChanged() { root.maybeFinishLaunchFeedback() }
  }

  Component.onCompleted: {
    root.deApps = DesktopEntries.applications.values || []
    iconIndexScan.running = true
  }

  function parseWebsearchConfig(text) {
    try {
      const parsed = WebSearch.parseConfig(text, root.webIconBase)
      if (parsed && parsed.engines.length > 0) {
        webEngines = parsed.engines
        if (parsed.defaultSearchUrl) defaultSearchUrl = parsed.defaultSearchUrl
      }
    } catch (e) {
    }
    webVersion++
  }

  // Default browser (xdg-open) first, then every WebBrowser desktop entry (gtk-launch fills %u, flatpak too).
  function urlResults(url) {
    const out = [{ id: "url", name: url, comment: "Enter to open in default browser", icon: "󰖟", special: "url", url: url }]
    for (const a of root.deApps) {
      if (a.noDisplay || root.isHiddenApp(a) || (a.categories || []).indexOf("WebBrowser") < 0) continue
      out.push({ id: "url-" + a.id, name: a.name, comment: url, icon: "󰖟", rawIcon: a.icon || "", special: "url", url: url, app: a.id })
    }
    return out
  }

  function getSpecialResults(qq) {
    const q = (qq || "").trim()
    if (!q) return null
    // Pasted URL (http(s)://, www., localhost:<port>): anchored regex fails on the first char for normal queries.
    if (/^(https?:\/\/|www\.)\S+$|^localhost:\d+([\/?#]\S*)?$/i.test(q))
      return root.urlResults(/^https?:/i.test(q) ? q : (/^www\./i.test(q) ? "https://" : "http://") + q)
    const actionResults = getActionResults(q)
    if (actionResults) return actionResults
    const emojiResults = getEmojiResults(q)
    if (emojiResults) return emojiResults
    const projectResults = getProjectResults(q)
    if (projectResults) return projectResults
    const fileResults = getFileResults(q)
    if (fileResults) return fileResults
    const zotResults = getZoteroResults(q)
    if (zotResults) return zotResults
    const dictResults = getDictResults(q)
    if (dictResults) return dictResults
    if (q.startsWith("=")) {
      return CalcHist.rows(q.substring(1), root.calcAns, root.calcHistory, root.calcResults, root.calcHistIndex)
    }
    if (q.startsWith("!")) {
      // Literal pass-through to Kagi (defaultSearchUrl). Whatever you type after ! is sent as the query string.
      const t = q.trim()
      if (t) {
        const tpl = root.defaultSearchUrl
        return [{
          id: "web",
          name: t,
          comment: "Kagi — Enter to search",
          icon: "󰖟",
          special: "web",
          url: tpl.replace("%s", encodeURIComponent(t))
        }]
      }
      return null
    }
    if (q.startsWith("@")) {
      const after = q.substring(1).trim()
      const la = after.toLowerCase()

      const engines = root.webEngines.length > 0 ? root.webEngines : [{
        name: "Kagi", prefix: "kagi", url: "https://kagi.com/search?q=%TERM%", icon: root.webIconBase + "kagi.png"
      }]

      // tiny subsequence fuzzy (for suggestion lists when typing partial @)
      const fuzzy = (hay, ned) => {
        if (!ned) return true
        hay = hay.toLowerCase(); ned = ned.toLowerCase()
        let i = 0
        for (const c of hay) { if (c === ned[i]) i++; if (i === ned.length) return true }
        return false
      }

      // exact prefix match for direct search (e.g. @ptdoc hello → PyTorch docs with the term)
      for (const e of engines) {
        const p = (e.prefix || "").toLowerCase()
        if (!p) continue
        if (la === p || la.startsWith(p + " ")) {
          let raw = after.substring(p.length).trim()
          const term = raw.replace(/^["'\s]+|["'\s]+$/g, "")
          let u = e.url
          if (term) u = u.replace("%TERM%", encodeURIComponent(term))
          else u = u.replace("%TERM%", "").replace(/\?q=$/, "").replace(/\?s=$/, "").replace(/&text=$/, "").replace(/search\?q=$/, "")
          return [{
            id: "doc-" + p,
            name: e.name + (term ? " — " + term : ""),
            comment: "Docs search — Enter to open",
            icon: e.icon,
            special: "doc",
            url: u
          }]
        }
      }

      // fuzzy list (matches prefix or name via subsequence) for @partial
      const f = engines.filter(e => fuzzy(e.prefix, la) || fuzzy(e.name, la) || la === "")
      if (f.length > 0) {
        return f.map(e => ({
          id: "doclist-" + e.prefix,
          name: e.name,
          comment: e.description || ("@" + e.prefix + " — select to search"),
          icon: e.icon,
          special: "doc",
          url: e.url.replace("%TERM%", ""),
          prefix: e.prefix
        }))
      }

      // fallback
      const t = after || ""
      const u = root.defaultSearchUrl.replace("%s", encodeURIComponent(t))
      return [{ id: "docdef", name: "Kagi — " + t, comment: "Enter to search", icon: "󰖟", special: "doc", url: u }]
    }
    return null
  }

  function handleEscape() {
    if (root.shotPreviewPath !== "") {
      root.shotPreviewPath = ""
      return
    }
    // A pane with its own layer (Backup: subfolder → snapshot home) takes the press first.
    if (root.quickMode && qdl.item && qdl.item.handleEscape && qdl.item.handleEscape()) return
    if (root.openWithPath) { root.closeOpenWith(); return }   // the apps → the files
    // One layer per press: Quick pane / category → home → close. Opened
    // straight into a pane by a shortcut → close (back where you came from).
    if (root.openedByShortcut) { root.shouldShow = false; return }
    if (root.argArmed) {
      root.clearArgument()
      root.focusLauncherInput()
      return
    }
    if (root.quickMode || root.categoryFilter !== "") {
      root.pointerLive = false
      root.categoryFilter = ""
      root.setSearchQuery("")
      root.selectedIndex = 0
      root.focusLauncherInput()
      return
    }
    root.shouldShow = false
  }

  // ---------- Launcher port: scoring + category overview (following bjarneo launcher ref style) ----------
  function goUp() {
    root.pointerLive = false
    if (root.argArmed) {
      root.clearArgument()
      return true
    }
    if (root.categoryFilter !== "") {
      root.categoryFilter = ""
      root.setSearchQuery("")
      root.selectedIndex = 0
      return true
    }
    return false
  }

  function actionSearchTerm() {
    let t = (root.query || "").trim()
    if (t.startsWith(":")) t = t.substring(1).trim()
    return t.toLowerCase()
  }

  // Windows mode (`,`): every open window, most recently focused first (the current one last) (focusHistoryID from the refresh on entry);
  // Enter focuses it (end-4 / dhrruvsharma switchers). Title + app name match like apps.
  property int winVersion: 0
  property string windowToFocus: ""
  // Close, then focus (address with or without 0x): once the launcher has unmapped, as its exclusive-focus layer hands
  // focus back to the old window on close. Windows mode and the Battery pane's "Kept awake by" card.
  function focusWindowAfterClose(address) {
    root.windowToFocus = String(address).replace(/^0x/, "")
    root.shouldShow = false
    focusAfterClose.restart()
  }
  Timer {
    id: focusAfterClose
    interval: Style.menuAnimOutMs + 80
    onTriggered: Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.focus({ window = \"address:0x" + root.windowToFocus + "\" })"])
  }
  Timer { id: winRefresh; interval: 150; onTriggered: root.winVersion++ }
  // A Keys row runs its bind once the launcher has closed: window binds act on the window under it.
  property string bindToRun: ""
  Timer {
    id: runBindAfterClose
    interval: Style.menuAnimOutMs + 80
    onTriggered: Quickshell.execDetached(["hyprctl", "eval", "asahi_run_bind(" + root.luaQuote(root.bindToRun) + ")"])
  }
  function refreshWindowsSoon() { Hyprland.refreshToplevels(); winRefresh.restart() }
  function windowResults(tokens) {
    root.winVersion
    const terms = tokens.length && tokens[0].startsWith(",") ? [tokens[0].substring(1)].concat(tokens.slice(1)).filter(t => t !== "") : tokens
    // focusHistoryID 0 = the window you are in: last, so a bare `,` + Enter goes back to the previous one (alt-tab).
    const rank = w => { const f = (w.lastIpcObject || {}).focusHistoryID ?? 99; return f === 0 ? 1000 : f < 0 ? 999 : f }
    const wins = (Hyprland.toplevels.values || []).slice().sort((a, b) => rank(a) - rank(b))
    const out = []
    for (const w of wins) {
      const cls = (w.wayland && w.wayland.appId) || (w.lastIpcObject || {}).class || ""
      const de = cls ? DesktopEntries.heuristicLookup(cls) : null
      const app = de ? de.name : cls
      const it = {
        id: "win-" + w.address, title: w.title || app, comment: app, accessory: w.workspace ? "ws " + w.workspace.name : "",
        rawIcon: de ? (de.icon || "") : "", glyph: de ? "" : "󰖯", category: "Windows", special: "window", address: w.address,
        _t: Data.fold(w.title), _k: Data.fold(app + " " + cls)
      }
      if (terms.length === 0 || root.scoreItem(it, terms) > 0) out.push(it)
    }
    return out.length <= root.maxResults ? out : out.slice(0, root.maxResults)
  }

  function keysSearchTerm() {
    let t = (root.query || "").trim()
    if (t.startsWith("?")) t = t.substring(1).trim()
    return t.toLowerCase()
  }

  function emojiSearchTerm() {
    let t = (root.query || "").trim()
    if (t.startsWith(";")) t = t.substring(1).trim()
    return t
  }

  function mapEmojiResults(list) {
    const src = list || []
    const out = []
    for (let i = 0; i < src.length; i++) {
      const e = src[i]
      out.push({
        id: "emoji-" + e.g + "-" + i,
        title: e.n,
        name: e.n,
        comment: e.k || "Enter to copy",
        glyph: e.g,
        copy: e.g,
        category: "Emoji",
        special: "emoji",
        _t: Data.fold(e.n),
        _k: Data.fold(e.k),
        _c: "emoji"
      })
    }
    return out
  }

  function getEmojiResults(q) {
    const term = Emoji.term(q)
    if (term === null) return null
    const hits = Emoji.search(term, root.maxResults)
    if (hits.length === 0) {
      return [{ id: "emoji-empty", name: "No emoji found", comment: term, glyph: "󰅙", special: "noop" }]
    }
    return root.mapEmojiResults(hits)
  }

  // `~`: git repos under ~ (asahi-projects; its list is kept a minute), rescanned on each entry, the last list shown
  // meanwhile. Enter = Neovim in the repo, Shift+Enter = Thunar there.
  property var projects: []
  Process {
    id: projectsProc
    command: [root.binDir + "/asahi-projects", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        const first = !root.projects.length
        root.projects = text.trim() ? JSON.parse(text) : []
        if (first && root.projectMode) Qt.callLater(() => root.listToTop(true))   // rows replaced the "Scanning" one: select the first
      }
    }
  }
  onProjectModeChanged: if (root.projectMode && !projectsProc.running) projectsProc.running = true

  function getProjectResults(q) {
    const term = Projects.term(q)
    if (term === null) return null
    const hits = Projects.search(root.projects, term, root.homeDir)
    if (hits.length === 0) {
      const busy = projectsProc.running && !root.projects.length
      return [{ id: "proj-empty", name: busy ? "Scanning ~ for git repos" : "No repository found", comment: term, glyph: "󰳏", special: "noop" }]
    }
    const now = Date.now() / 1000
    return hits.map(p => ({
      id: "proj-" + p.path, name: p.name, comment: Projects.subline(p, now, root.homeDir), glyph: "󰳏", tint: "green",
      special: "project", path: p.path, shift: { command: ["asahi-launch", "thunar", p.path] }
    }))
  }

  function mapActionEntry(a) {
    return {
      id: "action-" + a.key,
      key: a.key,
      title: root.actionLabel(a),
      comment: a.comment || "",
      glyph: root.actionGlyph(a),
      category: "Actions",
      special: "action",
      mode: a.mode || "",
      ipc: a.ipc || "",
      command: a.command || [],
      query: a.query || "",
      toggle: a.toggle || "",
      _t: Data.fold(a.name),
      _k: Data.fold((a.key || "") + " " + (a.aliases || []).join(" "))
    }
  }

  function mapWebEntry(e) {
    const icon = e.icon || (root.webIconBase + "kagi.png")
    return {
      id: "web-" + e.prefix,
      title: e.name,
      comment: e.description || ("Search with @" + e.prefix),
      icon: icon,
      category: "Websearch",
      special: "doc",
      url: e.url,
      prefix: e.prefix,
      _t: Data.fold(e.name),
      _k: Data.fold((e.prefix || "") + " " + (e.description || "")),
      _c: "websearch"
    }
  }

  // Name tiers (omarchy AppSearch): exact > prefix > word start > anywhere; then score, usage, shorter name.
  function primaryScore(item, tokens) {
    const title = item._t || ""
    if (title !== "" && title === tokens.join(" ")) return root.scExact
    const words = " " + title.replace(/[-_.]/g, " ")
    let total = 0
    for (let i = 0; i < tokens.length; i++) {
      const t = tokens[i]
      if (title.indexOf(t) === 0) total += root.scPrefix
      else if (words.indexOf(" " + t) >= 0) total += root.scWord
      else if (title.indexOf(t) >= 0) total += root.scTitle
    }
    return total
  }

  function scoreItem(item, tokens) {
    const title = item._t || ""
    const kw = item._k || ""
    const cat = item._c || ""
    const acro = item._a || ""
    let total = 0
    for (let i = 0; i < tokens.length; i++) {
      const t = tokens[i]
      let sub = 0
      if (title.indexOf(t) === 0) sub += root.scPrefix
      else if (title.indexOf(t) >= 0) sub += root.scTitle
      if (kw.indexOf(t) >= 0) sub += root.scKw
      if (cat.indexOf(t) >= 0) sub += root.scCat
      // Acronym rescue for short terms only: "ff" -> Firefox, "vsc" -> VS Code.
      if (sub === 0 && t.length <= 5 && acro.indexOf(t) >= 0) sub += root.scAcro
      // Typo rescue: a title word (or its start) one edit away; lowest score, so real matches stay first.
      if (sub === 0 && t.length >= 4 && title.split(/[\s\-_.]+/).some(w => Data.oneEdit(t, w) || Data.oneEdit(t, w.slice(0, t.length))))
        sub += 1
      if (sub === 0) return 0
      total += sub
    }
    return total
  }

  readonly property var queryTokens: {
    const q = Data.fold(root.query).trim()
    return q.length === 0 ? [] : q.split(/\s+/)
  }

  // The terms a row name can show: a leading category prefix (">", ":", "#", …) is no letter of a name.
  readonly property var markTokens: root.queryTokens.map((t, i) => i === 0 ? t.replace(/^[>,:?@;#=!~]/, "") : t).filter(t => t !== "")

  readonly property var navRows: Data.categoryNav

  // Pre-shutdown warnings (idea: end-4 SessionWarnings): with a power row in the list, `asahi-session check` says what a
  // restart would cut short (dnf, a download, a recording, a backup, Claude Code working); one red row above them.
  // Warns only. Checked when the System list opens and when a hold starts.
  property var powerWarnings: []
  function checkPower() { if (!powerCheck.running) powerCheck.running = true }
  Process {
    id: powerCheck
    command: [root.binDir + "/asahi-session", "check"]
    stdout: StdioCollector { onStreamFinished: root.powerWarnings = text.split("\n").map(s => s.trim()).filter(s => s !== "") }
  }
  // The warning row leads the list but runs nothing: a fresh list starts its selection on the row under it (else a
  // typed "restart" + held Enter held the warning).
  Connections {
    target: filteredApps
    function onValuesChanged() { Qt.callLater(() => { if (root.selectedIndex === 0) root.listToTop() }) }
  }
  function withPowerWarnings(list) {
    if (!root.powerWarnings.length || !list.some(e => e && e.confirm)) return list
    return [{ id: "power-warn", name: root.powerWarnings.join("  ·  "), comment: "finish or stop it before shutting down",
      glyph: "󰀦", tint: "red", special: "noop" }].concat(list)
  }

  function computeFiltered() {
    root.dictVersion; root.fileVersion; root.zotVersion; root.webVersion; root.appUsageVersion
    root.hiddenVersion; root.nightVersion; root.keysVersion; root.appActionsOn; root.pinnedApps; root.nowPlayingOn

    const tokens = root.queryTokens
    const filter = root.categoryFilter

    // Prefix specials still win (calc/web/@/dict/>/:/? ) for muscle memory + power
    const specials = root.getSpecialResults(root.query)
    if (specials && specials.length > 0) return specials

    if (filter === "Actions") {
      const term = root.actionSearchTerm()
      const acts = (root.quickActions || []).filter(a => root.actionMatches(a, term))
      const out = root.groupActions(acts.map(a => root.mapActionEntry(a)))
      return out.length <= root.maxResults ? out : out.slice(0, root.maxResults)
    }
    if (filter === "Websearch") {
      const after = (root.query || "").trim()
      const la = after.startsWith("@") ? after.substring(1).trim().toLowerCase() : after.toLowerCase()
      const engines = root.webEngines.length > 0 ? root.webEngines : [{
        name: "Kagi", prefix: "kagi", url: "https://kagi.com/search?q=%TERM%",
        icon: root.webIconBase + "kagi.png", description: "Web search"
      }]
      const webs = engines.filter(e => {
        if (!la) return true
        const p = (e.prefix || "").toLowerCase()
        const n = (e.name || "").toLowerCase()
        return p.indexOf(la) >= 0 || n.indexOf(la) >= 0 || p.startsWith(la) || n.startsWith(la)
      }).map(e => root.mapWebEntry(e))
      return webs.length <= root.maxResults ? webs : webs.slice(0, root.maxResults)
    }
    if (filter === "Emoji") {
      const term = root.emojiSearchTerm()
      return root.mapEmojiResults(Emoji.search(term, root.maxResults))
    }
    if (filter === "Keys") {
      const term = root.keysSearchTerm()
      const terms = term.length ? term.split(/\s+/) : []
      const binds = root.keyBinds || []
      const out = []
      // Enter runs the shortcut (idea: omarchy's keybindings menu dispatches the picked bind) by its desc through
      // bindings.lua's asahi_run_bind; folded families ("Workspace 1–10") and mouse binds only show (`info`).
      for (let i = 0; i < binds.length; i++) {
        const b = binds[i]
        const hay = (b.desc + " " + b.combo + " " + (b.keywords || "")).toLowerCase()
        let ok = true
        for (let j = 0; j < terms.length; j++) {
          if (hay.indexOf(terms[j]) < 0) { ok = false; break }
        }
        if (!ok) continue
        out.push({
          id: "key-" + i, title: b.desc, accessory: b.combo, desc: b.desc,
          glyph: "󰌌", category: "Keys", special: b.info ? "noop" : "bind"
        })
      }
      return out.length <= root.maxResults ? out : out.slice(0, root.maxResults)
    }

    if (filter === "Windows") return root.windowResults(tokens)

    if (root.quickMode) return []
    let pool = []
    if (filter !== "" && filter !== "Quick") {
      pool = (root.launcherItems || []).filter(it => it.category === filter)
    } else {
      pool = (root.launcherItems || []).slice()
    }

    // desktops ONLY for root search (tokens>0 && no drill or App) + App drill (per review)
    if ((tokens.length > 0 && (filter === "" || filter === "App")) || filter === "App") {
      const vals = root.deApps
      for (let i = 0; i < vals.length; i++) {
        const a = vals[i]
        if (a.noDisplay || root.isHiddenApp(a)) continue
        const t = Data.fold(a.name)
        const kws = Data.desktopKeywords(a)
        const k = Data.fold((a.genericName || "") + " " + (a.comment || "") + " " + kws + " " + (a.id || ""))
        const aid = "app-" + (a.id || a.name || i)
        pool.push({
          id: aid, title: a.name, accessory: root.isPinned(a) ? "󰐃 APP" : "APP",
          _t: t, _k: k, _c: "app",
          _a: Data.acronym((a.name || "") + " " + (a.genericName || "") + " " + kws + " " + (a.id || "")),
          category: "App", icon: "󰀻", rawIcon: a.icon || "", special: "app", raw: a
        })
        // The entry's own actions (idea: Ryoku / end-4): "New Private Window · Firefox", Ghostty "New Window",
        // Thunar "Trash". Typed queries only; they rank below apps on an equal score (usage -1, like actions).
        // Off with Actions › "App actions in search" (appActionsOn).
        if (tokens.length === 0 || !root.appActionsOn) continue
        const acts = a.actions || []
        for (let j = 0; j < acts.length; j++) {
          const act = acts[j]
          if (!act || !act.name) continue
          pool.push({
            id: aid + "-action-" + j, title: act.name + " · " + a.name, accessory: "ACTION",
            _t: Data.fold(act.name), _k: t + " " + k, _c: "app",
            category: "App", icon: "󰀻", rawIcon: act.icon || a.icon || "", special: "app-action", raw: a, action: act
          })
        }
      }
    }

    // Typing on the root (it drills into Apps) also finds the Quick panes and actions, Spotlight-style
    // ("bluet" → Bluetooth pane, "wall" → Wallpapers).
    if (tokens.length > 0 && (filter === "" || filter === "App"))
      for (const a of root.quickActions) pool.push(root.mapActionEntry(a))

    // Empty query: for App drill use limited usage tail (no flood); for other drills use pool; root: nav only
    if (tokens.length === 0) {
      if (filter !== "" && filter !== "Quick") {
        if (filter === "App") {
          const tail = []
          let allApps = root.deApps.filter(d => !d.noDisplay && !root.isHiddenApp(d))
          allApps = allApps.sort((a, b) => {
            if (root.pinRank(a) !== root.pinRank(b)) return root.pinRank(a) - root.pinRank(b)
            const au = root.appScore(a); const bu = root.appScore(b)
            if (au !== bu) return bu - au
            return (a.name || "").localeCompare(b.name || "")
          })
          for (let i = 0; i < allApps.length && tail.length < 20; i++) {
            const a = allApps[i]
            tail.push({
              id: "app-" + (a.id || a.name), title: a.name, accessory: root.isPinned(a) ? "󰐃 APP" : "APP",
              icon: "󰀻", rawIcon: a.icon || "",
              category: "App", special: "app", raw: a
            })
          }
          return tail.length <= root.maxResults ? tail : tail.slice(0, root.maxResults)
        }
        return pool.length <= root.maxResults ? pool : pool.slice(0, root.maxResults)
      }
      // Overview root empty: categories only (no apps shown by default)
      const out = root.navRows
      return out.length <= root.maxResults ? out : out.slice(0, root.maxResults)
    }

    const scored = []
    for (let i = 0; i < pool.length; i++) {
      const it = pool[i]
      const s = root.scoreItem(it, tokens)
      // Usage breaks ties; actions sit just below apps on an equal score ("s" must not start the screensaver).
      if (s > 0) scored.push({ s: s, p: root.primaryScore(it, tokens), u: it.special === "app" ? root.appScore(it.raw) + (root.isPinned(it.raw) ? 1e6 : 0)
        : it.special === "action" || it.special === "app-action" ? -1 : 0, item: it })
    }
    scored.sort((a, b) => {
      if (b.p !== a.p) return b.p - a.p
      if (b.s !== a.s) return b.s - a.s
      if (b.u !== a.u) return b.u - a.u
      const la = (a.item.title || "").length, lb = (b.item.title || "").length
      if (la !== lb) return la - lb
      return (a.item.title || "").localeCompare(b.item.title || "")
    })
    const lim = Math.min(scored.length, root.maxResults)
    const out = []
    for (let j = 0; j < lim; j++) out.push(scored[j].item)
    return out.length > 0 || (filter !== "" && filter !== "App") ? out : root.fallbackRows(root.query.trim())
  }

  // Nothing matched on the root: hand the text on (web, files, Look Up) instead of a dead end (idea: Spotlight / Raycast;
  // omarchy only says "no matches"). Enter on the first row searches the web.
  function fallbackRows(q) {
    const rows = [
      { id: "fb-web", name: "Search the web for “" + q + "”", comment: "Kagi", glyph: "󰖟", tint: "teal",
        special: "web", url: root.defaultSearchUrl.replace("%s", encodeURIComponent(q)) },
      { id: "fb-files", name: "Search files for “" + q + "”", comment: "fd in ~ · same as >" + q, glyph: "󰉋", tint: "yellow",
        special: "action", query: ">" + q }
    ]
    if (!/\s/.test(q)) rows.push({ id: "fb-def", name: "Look up “" + q + "”", comment: "definition + translation · same as :def " + q,
      glyph: "󰗚", tint: "peach", special: "lookup", word: q })
    // dict.cc (phrases too): arms the dict prompt with the query, its results list right away.
    rows.push({ id: "fb-dict", name: "Translate “" + q + "” with dict.cc", comment: "de ↔ en · same as dict " + q,
      icon: root.dictIcon, special: "action", arm: "dict", word: q })
    return rows
  }

  function isImageFile(p) {
    if (!p) return false
    const e = Data.fileExt(p)
    return Data.imageExts.indexOf(e) >= 0
  }
  function isTextFile(p) {
    if (!p) return false
    const e = Data.fileExt(p)
    return Data.textExts.indexOf(e) >= 0
  }

  function isPdfFile(p) {
    if (!p) return false
    const e = Data.fileExt(p)
    return e === "pdf"
  }
  function isVideoFile(p) { return !!p && Data.videoExts.indexOf(Data.fileExt(p)) >= 0 }

  property string filePreviewText: ""
  property string filePreviewMeta: ""
  property var fileFacts: null   // Data.fileFacts of the selected file
  property string pdfPreviewPath: ""
  property string pdfPreviewFor: ""   // the file the shown PDF page / video frame belongs to

  function currentFilePath() {
    const it = resultsList.currentItem ? resultsList.currentItem.modelData : null
    return it && it.path ? it.path : ""
  }
  // A preview process still busy with an older selection ignores `running = true`; each one records the
  // path it started for and, on exit, re-runs the preview if the selection moved on (fast ↑↓).
  function startPreview(proc, path, command) {
    if (proc.running) return
    proc.forPath = path
    proc.command = command
    proc.running = true
  }
  function previewStale(proc) {
    if (proc.forPath === root.currentFilePath()) return false
    root.updateFilePreview()
    return true
  }

  function updateFilePreview() {
    if (!root.fileSide) { root.filePreviewText = ""; root.filePreviewMeta = ""; root.pdfPreviewPath = ""; return }
    const p = root.currentFilePath()
    if (!p) {
      root.filePreviewText = ""; root.filePreviewMeta = ""; root.fileFacts = null; root.pdfPreviewPath = ""
      return
    }
    // Kind, size, date and one fact of its kind (pixels, pages, length, lines) for the line under the path.
    const kind = root.isPdfFile(p) ? "pdf" : root.isTextFile(p) ? "text" : root.isImageFile(p) ? "" : "media"
    root.startPreview(factsProc, p, ["sh", "-c", "stat -c '%s %Y' \"$1\" && file -b \"$1\"; case \"$2\" in "
      + "pdf) pdfinfo \"$1\" 2>/dev/null | grep '^Pages:';; text) wc -l < \"$1\";; "
      + "media) ffprobe -v error -select_streams v:0 -show_entries stream=width,height:format=duration -of default=nw=1:nk=1 \"$1\" 2>/dev/null;; "
      + "esac", "sh", p, kind])
    if (root.isImageFile(p)) { root.filePreviewText = ""; root.filePreviewMeta = ""; root.pdfPreviewPath = ""; return }
    if (root.isTextFile(p)) {
      // fire head for preview text (reuse style from file logic)
      root.filePreviewMeta = ""
      root.pdfPreviewPath = ""
      root.startPreview(headProc, p, ["head", "-c", "2048", p])
      return
    }
    if (root.isPdfFile(p) || root.isVideoFile(p)) {
      // A re-run after a stale facts / head process: this file's frame is shown already (it blanked and rendered again).
      if (root.pdfPreviewPath && root.pdfPreviewFor === p) return
      root.filePreviewText = ""
      root.filePreviewMeta = "Preview…"
      root.pdfPreviewPath = ""
      // One file in the private runtime dir (one 0644 PNG per PDF in /tmp stayed readable until reboot).
      const base = (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/launcher-pdf"
      // A video: the frame at 0.5 s, else its first one (a clip shorter than that); none = exit 1.
      const frame = "ffmpeg -v error -y $3 -i \"$1\" -frames:v 1 -vf scale=720:-2 \"$2.png\" </dev/null 2>/dev/null; [ -s \"$2.png\" ]"
      root.startPreview(pdfProc, p, root.isPdfFile(p)
        ? ["pdftoppm", "-png", "-f", "1", "-l", "1", "-r", "100", "-singlefile", p, base]
        : ["sh", "-c", "rm -f \"$2.png\"; set -- \"$1\" \"$2\" '-ss 0.5'; " + frame + " || { set -- \"$1\" \"$2\" ''; " + frame + "; }",
           "sh", p, base])
      // on success, pdfProc onExited sets pdfPreviewPath
      return
    }
    root.filePreviewText = ""
    root.filePreviewMeta = ""
    root.pdfPreviewPath = ""
  }

  Process {
    id: headProc
    property string forPath: ""
    stdout: StdioCollector { id: headOut }
    onExited: code => {
      if (root.previewStale(headProc)) return
      if (code === 0) root.filePreviewText = (headOut.text || "").replace(/\0/g, "")
    }
  }
  Process {
    id: factsProc
    property string forPath: ""
    stdout: StdioCollector { id: factsOut }
    onExited: {
      if (root.previewStale(factsProc)) return
      root.fileFacts = Data.fileFacts(factsOut.text, factsProc.forPath)
    }
  }

  Process {
    id: pdfProc
    property string forPath: ""
    onExited: code => {
      if (root.previewStale(pdfProc)) return
      if (code !== 0) {
        root.filePreviewMeta = "No preview"
        root.pdfPreviewPath = ""
      } else {
        // file now exists; set path to trigger Image load (no pre-load cannot-open)
        const base = (pdfProc.command && pdfProc.command.length > 1) ? pdfProc.command[pdfProc.command.length-1] : ""
        if (base) root.pdfPreviewPath = "file://" + base + ".png"
        root.pdfPreviewFor = pdfProc.forPath
        root.filePreviewMeta = ""
      }
    }
  }

  // call preview update on selection for files
  Connections {
    target: resultsList
    function onCurrentIndexChanged() { if (root.fileMode) root.updateFilePreview() }
  }

  ScriptModel {
    id: filteredApps
    objectProp: "id"
    values: {
      root.dictVersion
      root.fileVersion
      root.zotVersion
      root.webVersion
      root.appUsageVersion
      root.categoryFilter
      root.query
      root.powerWarnings
      return root.withPowerWarnings(root.computeFiltered())
    }
  }

  PanelWindow {
    id: launcherPanel
    visible: root.panelVisible
    focusable: true
    color: "transparent"

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.shouldShow ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "quickshell-launcher"
    exclusionMode: ExclusionMode.Ignore

    screen: root.launcherScreen

    anchors {
      top: true
      bottom: true
      left: true
      right: true
    }

    Menu.MenuBackdrop {
      reveal: root.chromeReveal
    }

    MouseArea {
      anchors.fill: parent
      enabled: root.shouldShow
      onClicked: root.shouldShow = false
    }

    Menu.MenuCard {
      id: launcherBox
      anchors.horizontalCenter: parent.horizontalCenter
      // The mouse's back (thumb) button walks back like Esc: pane / category → home → closed (idea: DMS settings).
      TapHandler { acceptedButtons: Qt.BackButton; onTapped: root.handleEscape() }
      // Raycast placement: card near the top, dropping in from the top edge
      // with the caelestia drawer spring.
      readonly property int restY: root.launcherGeom.cardY
      // Open: short drop + scale 0.92→1 from the top edge (Ryoku), on the spring.
      y: restY - Math.round(24 * (1 - root.chromeReveal))
      scale: 0.92 + 0.08 * root.chromeReveal
      transformOrigin: Item.Top
      // Exit / spring from each Behavior's target: `!root.shouldShow` was read stale on close (it left on the spring).
      Behavior on scale { id: boxScale; Menu.MenuAnim { exit: boxScale.targetValue < 1 } }
      width: root.launcherGeom.cardWidth
      // Size on the effects curve: the spring overshot ~4 px entering Quick (705 → 1015) and settled back for ~0.45 s.
      // Not while opening (chromeReveal 0): an open in another mode than the last close morphed from the old size.
      Behavior on width { enabled: root.chromeReveal > 0; Menu.MenuAnim { effects: true } }
      Behavior on y { id: boxY; Menu.MenuAnim { exit: boxY.targetValue < launcherBox.restY } }
      Behavior on height { enabled: root.chromeReveal > 0; Menu.MenuAnim { effects: true } }
      height: root.launcherGeom.cardHeight
      cardMargin: root.launcherGeom.cardMargin
      chromeReveal: root.chromeReveal
      focus: true
      activeFocusOnTab: true
      enabled: root.shouldShow
      Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Escape) {
          root.handleEscape()
          event.accepted = true
          return
        }
        if (!root.quickMode) return
        // A pane may step back one layer on Backspace (Bluetooth: settings / open device); others ignore it.
        if (event.key === Qt.Key_Backspace && qdl.item && qdl.item.handleBackspace && qdl.item.handleBackspace()) {
          event.accepted = true
          return
        }
        const cols = root.quickGridCols
        const hjkl = {}
        hjkl[Qt.Key_H] = Qt.Key_Left
        hjkl[Qt.Key_J] = Qt.Key_Down
        hjkl[Qt.Key_K] = Qt.Key_Up
        hjkl[Qt.Key_L] = Qt.Key_Right
        const qk = hjkl[event.key] !== undefined ? hjkl[event.key] : event.key
        if (qk === Qt.Key_Down) {
          root.selectDeckIndex(root.selectedIndex + cols)
          event.accepted = true
        } else if (qk === Qt.Key_Up) {
          root.selectDeckIndex(root.selectedIndex - cols)
          event.accepted = true
        } else if (qk === Qt.Key_Left) {
          root.selectDeckIndex(root.selectedIndex - 1)
          event.accepted = true
        } else if (qk === Qt.Key_Right) {
          root.selectDeckIndex(root.selectedIndex + 1)
          event.accepted = true
        } else if (qk === Qt.Key_Return || qk === Qt.Key_Enter) {
          root.launchCurrent()
          event.accepted = true
        } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
          // Tab steps the rail (it used to move focus out of the card).
          root.selectDeckIndex(root.selectedIndex + (event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier) ? -1 : 1))
          event.accepted = true
        } else if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32
          && event.text.charCodeAt(0) !== 127
          && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
          root.categoryFilter = ""
          root.setSearchQuery(event.text)
          event.accepted = true
        }
      }

      // Laid out at the card's target size, not its animated one: the width /
      // height spring overshoots, and a filling layout squeezed and re-stretched
      // the rows on every category switch. The card clips while it grows.
      ColumnLayout {
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.launcherGeom.cardWidth - 2 * root.launcherGeom.cardMargin
        height: root.launcherGeom.cardHeight - 2 * root.launcherGeom.cardMargin
        spacing: root.launcherGeom.colSpacing

        Menu.MenuHeader {
          Layout.fillWidth: true
          Layout.preferredHeight: (!root.quickMode && root.sectionName !== "") ? implicitHeight : 0
          visible: !root.quickMode && root.sectionName !== ""
          fontFamily: root.uiSans
          fontScale: root.uiFontScale
          title: "Launcher"
          sectionIcon: root.sectionIcon
          sectionName: root.sectionName
          countLine: root.resultText
          hintText: root.headerHintText
          subtitle: ""
        }

        Menu.MenuDivider {
          Layout.fillWidth: true
          Layout.preferredHeight: implicitHeight
          visible: !root.quickMode && root.sectionName !== ""
        }

        // Search pill under the header (caelestia pill, Raycast placement). Hidden
        // in quickMode so typing cannot pollute query/cat while the deck is shown.
        Item {
          Layout.fillWidth: true
          Layout.preferredHeight: root.quickMode ? 0 : root.launcherGeom.searchH
          visible: !root.quickMode
          clip: true

          Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Style.m3container
          }

          Text {
            id: searchPrompt
            anchors.left: parent.left
            anchors.leftMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            // The prompt names the mode (idea: hyprconf's Spotlight): calculator, files, else the open category's
            // glyph; plain search keeps the magnifier (typing at the root drills into "App": that is plain search
            // too). Accent while a mode is on.
            readonly property string modeGlyph: {
              if (root.calcMode) return "󰃬"
              if (root.fileMode) return "󰉖"
              if (root.projectMode) return "󰳏"
              const nav = Data.categoryNav.find(n => n.target === root.categoryFilter && n.target !== "Quick" && n.target !== "App")
              return nav ? nav.icon : ""
            }
            text: modeGlyph || "󰍉"
            color: modeGlyph ? Style.m3primary : Style.m3onSurfaceVariant
            Behavior on color { ColorAnimation { duration: Style.menuStateMs } }
            font.family: root.uiFont
            font.pixelSize: root.fontPx(15)
          }

          Rectangle {
            id: argChip
            visible: root.argArmed
            anchors.left: searchPrompt.right
            anchors.leftMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            width: chipLabel.implicitWidth + 16
            height: Math.round(parent.height * 0.6)
            radius: height / 2
            color: Style.m3secondaryContainer
            border.width: 0
            Text {
              id: chipLabel
              anchors.centerIn: parent
              text: root.argCommand
              color: Style.m3onSurface
              font.family: root.uiSans
              font.pixelSize: root.fontPx(12)
              font.weight: Font.Medium
            }
          }

          Item {
            anchors.left: root.argArmed ? argChip.right : searchPrompt.right
            anchors.leftMargin: 10
            anchors.right: modeSwitches.visible ? modeSwitches.left : parent.right
            anchors.rightMargin: modeSwitches.visible ? 10 : 16
            anchors.top: parent.top
            anchors.bottom: parent.bottom

          TextInput {
            id: searchInput
            anchors.fill: parent
            color: Style.m3onSurface
            font.family: root.uiDisplay
            font.pixelSize: root.fontPx(15)
            font.weight: Font.Medium
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            focus: true
            Accessible.role: Accessible.EditableText
            Accessible.name: root.argArmed ? (root.argPlaceholder || "Argument") : "Search applications"
            cursorDelegate: Rectangle {
              id: caret
              width: 2
              height: Math.round(searchInput.font.pixelSize * 1.05)
              radius: 1
              color: Style.menuAccent
              anchors.verticalCenter: parent ? parent.verticalCenter : undefined
              // Blink = a timer flipping a short fade: a looping sine fade kept the animation driver (and the
              // launcher's frames) running for as long as it sat open.
              property bool lit: true
              opacity: lit ? 1 : 0.15
              Behavior on opacity { NumberAnimation { duration: 100; easing.type: Easing.InOutSine } }
              Timer {
                interval: 560; repeat: true
                running: root.shouldShow && searchInput.activeFocus && searchInput.cursorVisible
                onRunningChanged: caret.lit = true
                onTriggered: caret.lit = !caret.lit
              }
            }

            Text {
              // Behind the caret: the hint is the empty-field ghost text, including while focused.
              z: -1
              anchors.fill: parent
              text: root.argArmed ? (root.argPlaceholder || "argument…") : (root.fileMode ? "Search files" : "Search")
              color: Style.m3onSurfaceVariant
              font: parent.font
              visible: !parent.text
              verticalAlignment: Text.AlignVCenter
            }
            // The prefixes the home rows do not show (they carry , > : ? ; @ # as keycaps), as keycaps too, quiet,
            // right-aligned; gone with the first key.
            Row {
              z: -1
              anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
              spacing: Math.round(10 * root.uiFontScale)
              visible: !parent.text && !root.argArmed && !root.fileMode
              opacity: 0.8
              Repeater {
                model: [["=", "calc"], ["!", "web"], ["~", "projects"], ["dict", "translate"], ["tab", "argument"]]
                delegate: Row {
                  required property var modelData
                  spacing: Math.round(4 * root.uiFontScale)
                  Menu.MenuKeycap { key: modelData[0]; fontScale: root.uiFontScale }
                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData[1]
                    color: Style.m3onSurfaceVariant
                    font.family: root.uiSans; font.pixelSize: root.fontPx(9)
                  }
                }
              }
            }

            onTextChanged: {
              const from = root.shownRows(), geom = root.launcherGeom   // before the query moves the rows
              root.openWithPath = ""   // typing goes back to the files
              if (!root.calcHistLock) root.calcHistIndex = -1
              root.query = root.argArmed ? ArgCommands.join(root.argCommand, text) : text
              if (root.quickMode) {
                // no schedules, no auto-cat from search while quick grid is active (hidden input; internal cat sets still ok)
                if (resultsList) resultsList.currentIndex = 0
                return
              }
              const shown = root.query
              const ft = root.fileTerm(shown)
              if (ft !== null && root.categoryFilter !== Data.fileCategory) {
                root.categoryFilter = Data.fileCategory
              }
              if (shown.trim().startsWith(":") && root.categoryFilter !== "Actions") {
                root.categoryFilter = "Actions"
              }
              if (shown.trim().startsWith("?") && root.categoryFilter !== "Keys") {
                root.categoryFilter = "Keys"
              }
              if (shown.trim().startsWith(",") && root.categoryFilter !== "Windows") {
                root.categoryFilter = "Windows"
              }
              if (shown.trim().startsWith("@") && root.categoryFilter !== "Websearch") {
                root.categoryFilter = "Websearch"
              }
              if (shown.trim().startsWith(";") && root.categoryFilter !== "Emoji") {
                root.categoryFilter = "Emoji"
              }
              if (shown.trim().startsWith("#") && root.categoryFilter !== "Zotero") {
                root.categoryFilter = "Zotero"
              }
              if (shown.trim() && !root.isPrefixSpecial(shown) && root.categoryFilter === "" && !root.quickMode) {
                root.categoryFilter = "App"
              }
              root.scheduleDictLookup()
              root.scheduleFileLookup()
              root.scheduleZotLookup()
              root.armKeys()
              root.listToTop(true)   // an unchanged row set sends no valuesChanged: the power-warn skip runs here too
              if (root.fileMode) root.updateFilePreview()
              const kind = root.categoryFilter + (root.isPrefixSpecial(shown) ? shown.trim().charAt(0) : "")
              const slow = Date.now() - root.typedAt >= 150 && kind === root.typedKind && !root.isPrefixSpecial(shown)
                && !Style.reduceMotion && root.chromeReveal === 1
              root.typedAt = Date.now()
              root.typedKind = kind
              if (slow || glideTimer.running) root.glideRows(slow ? from : null, geom)
            }

            Keys.onEscapePressed: root.handleEscape()
            // Shift+Enter: a file row shows it in its folder (Ctrl+Enter copies its path, Alt+Enter lists the apps to open it
            // with); a Zotero row copies \cite{citekey}; a project opens in Thunar.
            Keys.onReturnPressed: event => {
              const e = root.currentResultEntry()
              if (!root.quickMode && e && e.confirm) { if (!event.isAutoRepeat) root.startHold(e); return }
              if (e && e.stale) return   // an older term's Zotero row
              const shift = !!(event.modifiers & Qt.ShiftModifier)
              if ((event.modifiers & Qt.ControlModifier) && e && e.special === "project") {
                // A shell in the repo (git pull, uv run, claude) instead of Neovim.
                Quickshell.execDetached({ command: [root.binDir + "/asahi-launch-tui", Quickshell.env("SHELL") || "zsh"], workingDirectory: e.path })
                root.closeLauncher()
              } else if ((event.modifiers & Qt.ControlModifier) && e && e.special === "file" && e.path) {
                root.copyText(e.path); root.closeLauncher()
              } else if ((event.modifiers & Qt.ControlModifier) && e && e.special === "zotero") {
                Quickshell.execDetached([root.binDir + "/asahi-launch", "xdg-open", e.select]); root.closeLauncher()   // the item in Zotero
              } else if ((event.modifiers & Qt.AltModifier) && e && e.special === "file" && e.path) root.openWith(e.path)
              else if (shift && e && e.special === "file" && e.path) root.revealPath(e.path)
              else if (shift && e && e.special === "zotero") {
                if (e.citekey) { root.copyText(Papers.cite(e.citekey)); root.closeLauncher() }
                else if (root.osd && root.osd.toast) root.osd.toast("󱉟", "No citekey", "Nothing copied", 2000)   // never the PDF instead
              }
              else if (shift && e && e.shift) root.launchApp(e.shift)   // a project in Thunar
              else root.launchCurrent()
            }
            Keys.onReleased: event => {
              if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !event.isAutoRepeat) root.endHold()
            }
            Keys.onEnterPressed: event => {
              const e = root.currentResultEntry()
              if (!root.quickMode && e && e.confirm) { if (!event.isAutoRepeat) root.startHold(e); return }
              root.launchCurrent()
            }

            // Esc is onEscapePressed above. Quick mode hides this field and focuses launcherBox.
            Keys.onPressed: event => {
              if (event.key === Qt.Key_Backspace && root.argArmed && (searchInput.text || "") === "") {
                root.clearArgument()
                event.accepted = true
                return
              }
              if (event.key === Qt.Key_Backspace && (root.query || "").trim() === "") {
                if (root.goUp()) { event.accepted = true; return; }
              }
              const max = Math.max(0, root.resultCount - 1)
              if (event.key === Qt.Key_Tab && !(event.modifiers & Qt.ShiftModifier) && root.tryArmArgument()) {
                event.accepted = true
                return
              }
              // Vim keys while typing: Ctrl+j/k move, Ctrl+h goes up a level, Ctrl+l opens.
              const ctrl = !!(event.modifiers & Qt.ControlModifier)
              const ctrlDown = ctrl && event.key === Qt.Key_J
              const ctrlUp = ctrl && event.key === Qt.Key_K
              if ((event.key === Qt.Key_Up || ctrlUp) && root.walkCalcHistory(1)) {
                event.accepted = true
                return
              }
              if ((event.key === Qt.Key_Down || ctrlDown) && root.walkCalcHistory(-1)) {
                event.accepted = true
                return
              }
              if (ctrl && event.key === Qt.Key_P && root.fileMode) {
                event.accepted = true
                root.toggleFilePreview()
                return
              }
              if (ctrl && event.key === Qt.Key_T && root.zotMode) {
                event.accepted = true
                root.toggleZotText()
                return
              }
              if (ctrl && event.key === Qt.Key_H) {
                event.accepted = true
                root.goUp()
                return
              }
              if (ctrl && event.key === Qt.Key_L) {
                event.accepted = true
                root.launchCurrent()
                return
              }
              if (ctrlDown || event.key === Qt.Key_Down || (event.key === Qt.Key_Tab && !(event.modifiers & Qt.ShiftModifier))) {
                event.accepted = true
                root.armKeys()
                resultsList.currentIndex = Math.min(resultsList.currentIndex + 1, max)
                resultsList.positionViewAtIndex(resultsList.currentIndex, ListView.Contain)
              } else if (ctrlUp || event.key === Qt.Key_Up || event.key === Qt.Key_Backtab
                || (event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) {
                event.accepted = true
                root.armKeys()
                resultsList.currentIndex = Math.max(resultsList.currentIndex - 1, 0)
                resultsList.positionViewAtIndex(resultsList.currentIndex, ListView.Contain)
              }
            }
          }
          }

          // Mode switches at the bar's right end, with their key (his ask): they change the whole list; the highlighted
          // row's actions stay on the bottom line.
          Row {
            id: modeSwitches
            visible: root.fileMode || root.zotMode
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            RowPill {
              visible: root.fileMode; icon: root.filePreviewOn ? "󰈈" : "󰈉"; label: "Preview"; shortcut: "⌃P"
              selected: root.filePreviewOn; onClicked: root.toggleFilePreview()
            }
            RowPill {
              visible: root.zotMode; icon: "󰍉"; label: "PDF text"; shortcut: "⌃T"
              selected: root.zotTextOn; onClicked: root.toggleZotText()
            }
          }
        }


        // List area (with optional file preview split). Height is leftover
        // inside the card (ColumnLayout fill), not a fraction of the overlay.
        Item {
          id: listArea
          Layout.fillWidth: true
          Layout.fillHeight: !root.compactLauncher
          Layout.minimumHeight: root.compactLauncher
            ? root.launcherGeom.bodyHeight
            : root.launcherGeom.minList
          Layout.preferredHeight: root.launcherGeom.bodyHeight
          Layout.maximumHeight: root.compactLauncher
            ? root.launcherGeom.bodyHeight
            : 100000
          visible: true
          clip: true
          readonly property var tileGeom: LauncherGeom.tileMetrics(
            height,
            (root.quickDeck || []).length,
            true,
            root.launcherGeom.uiScale
          )

          // Normal results list (or split when preview for files)
          Item {
            anchors.fill: parent

            readonly property real listFrac: root.quickMode ? 0.22
              : (root.zotMode ? 0.52 : root.sideActive ? 0.46 : 1.0)   // paper titles are long
            // Icon disc + longest deck label, measured in the selected
            // (DemiBold) face MenuHudTile uses.
            TextMetrics {
              id: railLabelMetrics
              font.family: Style.menuSans
              font.pixelSize: root.fontPx(11) + 1
              font.weight: Font.DemiBold
              text: (root.quickDeck || []).reduce(function(a, t) {
                return (t.label || "").length > a.length ? t.label : a
              }, "")
            }
            readonly property int quickRailW: {
              // tile margins 2+2, row pads 10+12, disc, spacing 10
              const chrome = 4 + 10 + 12 + 10 + Math.round(root.fontPx(24) * 1.35)
              const want = chrome + Math.ceil(railLabelMetrics.advanceWidth) + 6
              const cap = Math.round(width * 0.32)
              return Math.max(root.launcherGeom.sideMin, Math.min(want, cap))
            }

            ListView {
              id: resultsList
              visible: !root.quickMode
              anchors.top: parent.top
              anchors.bottom: root.calcMode ? calcLegend.top : parent.bottom
              anchors.bottomMargin: root.calcMode ? 6 : 0
              anchors.left: parent.left
              width: parent.width * parent.listFrac
              clip: root.calcMode  // rows would draw over the legend card
              model: filteredApps
              spacing: 0
              boundsBehavior: Flickable.StopAtBounds
              currentIndex: 0
              highlightFollowsCurrentItem: false
              pixelAligned: true
              ScrollBar.vertical: Menu.MenuScrollBar { id: resultsScroll }
              Menu.MenuEdgeFade { parent: resultsList; surface: Style.m3surface; atTop: true; gutter: resultsScroll.width }
              Menu.MenuEdgeFade { parent: resultsList; surface: Style.m3surface; gutter: resultsScroll.width }
              // Rows stop short of the scrollbar (0 wide when nothing overflows).
              readonly property real rowW: width - resultsScroll.width
              highlight: Menu.MenuStretchPill {
                id: resultsPill
                radius: Style.menuSelRadius
                animate: root.chromeReveal === 1   // snaps while the card opens (slid from the last row to row 0)
                readonly property var cur: resultsList.currentItem
                opacity: cur ? cur.enterT * cur.glideIn : 1   // with its row
                width: resultsList.rowW
                targetTop: cur ? cur.y + cur.capH + 1 : 0
                targetBottom: cur ? cur.y + cur.height - 1 : 0
                // Rides its row's typing glide / entrance (the row's own Translate): the edges keep springing between slots
                // only (a per-frame target starved the spring).
                transform: Translate { y: resultsPill.cur ? Math.round((1 - resultsPill.cur.enterT) * 16 + resultsPill.cur.glideY) : 0 }
              }

              // Deferred: freeGeom's tallRows reads filteredApps.values, whose diff changes this count, so a write here landed
              // inside freeGeom's own evaluation (a binding loop on the launcher geometry, leaving Windows mode).
              onCountChanged: if (!root.quickMode) Qt.callLater(root.syncResultCount)
              // Hidden in Quick, where selectedIndex is the rail's: its model reset wrapped deck index 8+
              // (Storage, Backup, Clipboard; Super+Ctrl+R / V opened Dashboard, Screenshots, Media instead).
              onCurrentIndexChanged: if (currentIndex >= 0 && !root.quickMode) root.selectedIndex = currentIndex

              delegate: Item {
                id: delegateRoot
                required property var modelData
                required property int index
                width: resultsList.rowW
                readonly property string dName: modelData.name || modelData.title || "?"
                readonly property int capH: modelData.head ? root.fontPx(8) + 18 : 0   // section caption above the row
                readonly property string dSub: modelData.comment || ""
                readonly property bool dCat: !!modelData.isCategory
                height: (dCat || dSub === "" ? root.launcherGeom.rowH : root.launcherGeom.rowHTall) + capH
                readonly property bool isSelected: resultsList.currentIndex === index
                readonly property string dIcon: modelData.icon || ""
                readonly property string dRawIcon: modelData.rawIcon || ""
                readonly property string dImage: root.resolveIconUrl(dRawIcon || (dIcon.startsWith("file://") || dIcon.charAt(0) === "/" ? dIcon : ""))
                readonly property string dGlyph: modelData.glyph || (dImage === "" && dIcon !== "" ? dIcon : "")
                readonly property string dAcc: modelData.accessory || (modelData.isCategory ? "›" : "")
                readonly property color dTint: root.itemTintColor(modelData)

                Accessible.role: Accessible.Button
                Accessible.name: dName

                property real enterT: 1
                // Typing glide (root.glideRows): drawn glideY off its slot, easing to 0; glideIn hides a row until the glide ends.
                property real glideY: 0
                property real glideIn: 1
                function glide(dy, wait, snap) {
                  glideAnim.stop()
                  glideY = dy
                  if (dy) glideAnim.start()
                  if (wait && glideIn > 0) { glideIn = 0; glideInAnim.restart() }   // a pending wait runs on (steady typing)
                  if (snap) { glideInAnim.stop(); glideIn = 1 }
                }
                Menu.MenuAnim { id: glideAnim; target: delegateRoot; property: "glideY"; to: 0; effects: true }
                SequentialAnimation {
                  id: glideInAnim
                  PauseAnimation { duration: Style.menuAnimMs }
                  NumberAnimation { target: delegateRoot; property: "glideIn"; to: 1; duration: Style.menuStateMs }
                }
                opacity: enterT * glideIn
                transform: Translate { y: Math.round((1 - delegateRoot.enterT) * 16 + delegateRoot.glideY) }
                function enter() { if (delegateRoot.index < 12) { delegateRoot.enterT = 0; rowEnter.restart() } }
                // A row made while rows glide (the list grew on the card's new height) waits and fades in like the others.
                Component.onCompleted: if (root.cascadeNow()) delegateRoot.enter(); else if (glideTimer.running) delegateRoot.glide(0, true, false)
                Connections { target: root; function onOpenGenChanged() { if (root.cascadeNow()) delegateRoot.enter() } }
                SequentialAnimation {
                  id: rowEnter
                  PauseAnimation { duration: Math.max(0, delegateRoot.index) * 12 }
                  NumberAnimation { target: delegateRoot; property: "enterT"; to: 1; duration: Style.menuAnimMs; easing.type: Easing.OutCubic }
                }

                Menu.MenuCaption {
                  visible: delegateRoot.capH > 0
                  x: root.launcherGeom.rowPad
                  y: delegateRoot.capH - height - 6
                  text: modelData.head || ""
                  font.pixelSize: root.fontPx(8)
                }
                Rectangle {
                  anchors.fill: parent
                  anchors.topMargin: 1 + delegateRoot.capH
                  anchors.bottomMargin: 1
                  radius: Style.menuSelRadius   // the selection's shape: hover → select does not morph
                  color: rowMa.containsMouse && !delegateRoot.isSelected ? Style.m3stateHover : "transparent"
                  Behavior on color { ColorAnimation { duration: Style.menuStateMs } }
                }
                // Hold-to-confirm fill, left to right with a soft leading edge.
                readonly property bool holding: !!root.holdEntry && root.holdEntry.exec === modelData.exec && !!modelData.confirm
                ClippingRectangle {
                  anchors.fill: parent
                  anchors.topMargin: 1 + delegateRoot.capH
                  anchors.bottomMargin: 1
                  radius: Style.menuSelRadius
                  color: "transparent"
                  visible: delegateRoot.holding && root.holdProgress > 0
                  Rectangle {
                    width: parent.width * root.holdProgress
                    height: parent.height
                    gradient: Gradient {
                      orientation: Gradient.Horizontal
                      GradientStop { position: 0; color: Qt.alpha(Style.red, 0.16) }
                      GradientStop { position: 0.85; color: Qt.alpha(Style.red, 0.26) }
                      GradientStop { position: 1; color: Qt.alpha(Style.red, 0.5) }
                    }
                  }
                }

                RowLayout {
                  anchors.fill: parent
                  anchors.topMargin: delegateRoot.capH
                  anchors.leftMargin: root.launcherGeom.rowPad
                  anchors.rightMargin: root.launcherGeom.rowPad
                  spacing: root.launcherGeom.colSpacing

                  Item {
                    id: iconSlot
                    // Layout sizes, not width / height: RowLayout never re-reads an explicit width, so rows built
                    // before a screen change (other fontScale) kept the old slot and sat 8 px off their neighbours.
                    Layout.preferredWidth: root.launcherGeom.iconSlot
                    Layout.preferredHeight: root.launcherGeom.iconSlot
                    Layout.alignment: Qt.AlignVCenter
                    Image {
                      id: rowIcon
                      anchors.fill: parent
                      source: delegateRoot.dImage
                      fillMode: Image.PreserveAspectFit
                      sourceSize.width: 52
                      sourceSize.height: 52
                      smooth: true
                      asynchronous: true
                      visible: delegateRoot.dImage !== "" && status === Image.Ready
                    }
                    Rectangle {
                      anchors.centerIn: parent
                      width: parent.width
                      height: parent.height
                      radius: Style.menuRadiusSm
                      color: Qt.alpha(delegateRoot.dTint, 0.14)
                      visible: delegateRoot.dImage === "" || rowIcon.status !== Image.Ready
                    }
                    Text {
                      anchors.centerIn: parent
                      text: delegateRoot.dGlyph !== "" ? delegateRoot.dGlyph : delegateRoot.dName.charAt(0).toUpperCase()
                      color: delegateRoot.dTint
                      font.pixelSize: delegateRoot.dGlyph !== "" ? root.fontPx(20) : root.fontPx(15)
                      font.family: root.uiFont
                      visible: rowIcon.status !== Image.Ready
                    }
                  }

                  ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                      Layout.fillWidth: true
                      // The typed letters in the accent where they sit in the name (idea: end-4); escaped, else plain.
                      readonly property string marked: root.markTokens.length
                        ? Data.markMatch(delegateRoot.dName, root.markTokens, Style.m3primary) : ""
                      textFormat: marked !== "" ? Text.StyledText : Text.PlainText
                      text: marked !== "" ? marked : delegateRoot.dName
                      color: Style.m3onSurface
                      font.pixelSize: root.fontPx(14)
                      font.family: root.uiSans
                      font.weight: Font.Medium
                      font.variableAxes: Style.wghtTitle
                      elide: Text.ElideRight
                    }

                    Text {
                      Layout.fillWidth: true
                      visible: delegateRoot.dSub !== "" && !delegateRoot.dCat && !root.fileMode
                      textFormat: Text.PlainText
                      readonly property bool hinted: !!modelData.confirm && root.holdHint === modelData.exec
                      text: delegateRoot.holding ? "Keep holding…" : hinted ? "Hold to confirm" : delegateRoot.dSub
                      color: delegateRoot.holding || hinted ? Style.red : Style.m3outline
                      font.pixelSize: root.fontPx(11)
                      font.family: root.uiSans
                      font.variableAxes: Style.wghtBody
                      elide: Text.ElideRight
                      maximumLineCount: 1
                    }
                  }

                  Menu.MenuRunDots {   // running app: a dot per window, the focused app's first one an accent pill
                    Layout.alignment: Qt.AlignVCenter
                    Layout.rightMargin: 4
                    count: modelData.special === "app" && !!modelData.raw ? root.windowCount(modelData.raw) : 0
                    active: modelData.special === "app" && !!modelData.raw && root.isActive(modelData.raw)
                  }
                  // Nav rows: the prefix key as a keycap and the drill-in chevron centred in the same slot, so the
                  // column lines up (bare , ; : > @ sat on their own widths and baselines).
                  Rectangle {
                    readonly property bool chevron: delegateRoot.dAcc === "›"
                    visible: delegateRoot.dCat && delegateRoot.dAcc !== ""
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: root.fontPx(22)
                    Layout.preferredHeight: root.fontPx(20)
                    radius: Style.radiusSm
                    color: chevron ? "transparent" : Style.m3containerHigh
                    border.width: chevron ? 0 : 1
                    border.color: Style.menuHairline
                    Text {
                      anchors.centerIn: parent
                      text: delegateRoot.dAcc
                      color: Style.m3onSurfaceVariant
                      font.family: parent.chevron ? root.uiSans : Style.fontData
                      font.pixelSize: root.fontPx(parent.chevron ? 16 : 12)
                      font.weight: Font.DemiBold
                    }
                  }
                  Text {
                    textFormat: Text.PlainText
                    text: root.fileMode && modelData.special === "file"
                      ? Data.tildify(Data.dirname(modelData.path), root.homeDir)
                      : delegateRoot.dAcc
                    visible: text !== "" && !delegateRoot.dCat && modelData.category !== "Keys"
                    color: Style.m3outline
                    font.pixelSize: root.fontPx(11)
                    font.family: modelData.special === "file" ? Style.fontData : root.uiSans
                    elide: Text.ElideLeft
                    maximumLineCount: 1
                    // Key combos ("SUPER+SHIFT+ESCAPE") need more room than
                    // the short APP/category accessories.
                    Layout.maximumWidth: modelData.category === "Keys" ? root.launcherGeom.accMaxKeys : root.launcherGeom.accMax
                  }
                  // Keys overview: the combo as keycaps ("Super+Shift+E"; "Super++" keeps its "+"); a folded row's
                  // alternatives ("Super+Shift+TAB · Super+I/PgUp", Data.foldBinds) with a dot between.
                  Row {
                    visible: modelData.category === "Keys"
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 3
                    Repeater {
                      model: modelData.category === "Keys" ? String(modelData.accessory || "").split(" · ") : []
                      Row {
                        id: alt
                        required property string modelData
                        required property int index
                        spacing: 3
                        Text {
                          visible: alt.index > 0
                          anchors.verticalCenter: parent.verticalCenter
                          leftPadding: 2
                          rightPadding: 2
                          text: "·"
                          color: Style.m3outline
                          font.pixelSize: root.fontPx(12)
                        }
                        Repeater {
                          model: alt.modelData.split(/\+(?=.)/)
                          Menu.MenuKeycap { required property string modelData; key: modelData; fontScale: root.uiFontScale }
                        }
                      }
                    }
                  }
                }

                MouseArea {
                  id: rowMa
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  acceptedButtons: Qt.LeftButton | Qt.RightButton
                  onPositionChanged: mouse => { if (root.pointerMoved(mapToGlobal(mouse.x, mouse.y))) resultsList.currentIndex = delegateRoot.index }
                  onPressed: mouse => { if (mouse.button === Qt.LeftButton) root.startHold(delegateRoot.modelData) }
                  onReleased: root.endHold()
                  onCanceled: root.endHold()
                  onClicked: mouse => {
                    const e = delegateRoot.modelData
                    if (mouse.button === Qt.RightButton) { if (e.special === "app" && e.raw) root.togglePin(e.raw) }
                    else if (!e.confirm) root.launchApp(e)
                  }
                }
              }

              Menu.MenuEmptyState {
                anchors.centerIn: parent
                visible: root.resultCount === 0 && searchInput.text !== ""
                fontScale: root.uiFontScale
                glyph: root.calcMode ? "󰃬" : "󰍉"
                tint: Style.m3primary
                title: !root.calcMode ? "Nothing matches"
                  : root.query.trim() === "=" ? "Type an expression" : "Not a complete expression yet"
                detail: root.calcMode ? "e.g.  sin(30°)  ·  nCr(49, 6)  ·  2^10  ·  log(8, 2)" : "Try another query or prefix"
              }
            }

            // "=" legend: a card under the result + history rows, one column per group
            Rectangle {
              id: calcLegend
              visible: root.calcMode
              anchors.left: parent.left
              anchors.bottom: parent.bottom
              width: resultsList.width
              height: visible ? calcLegendRow.implicitHeight + 16 : 0
              radius: Style.menuSelRadius   // at the results' inset, like their selection
              color: Style.menuCardBg
              // Columns sit flush left and right; the leftover width is split evenly into the gaps.
              Row {
                id: calcLegendRow
                x: root.launcherGeom.rowPad
                y: 8
                readonly property real colsW: {
                  let w = 0
                  for (let i = 0; i < children.length; i++) w += children[i].implicitWidth
                  return w
                }
                spacing: Math.max(12, (calcLegend.width - 2 * x - colsW) / Math.max(1, CalcHist.LEGEND.length - 1))
                Repeater {
                  model: CalcHist.LEGEND
                  Column {
                    required property var modelData
                    spacing: 2
                    Menu.MenuCaption { text: modelData[0]; color: Style.menuAccent; font.pixelSize: root.fontPx(8); bottomPadding: 2 }
                    Repeater {
                      model: modelData[1]
                      Text {
                        required property string modelData
                        text: modelData
                        color: Style.m3onSurfaceVariant
                        font.family: root.uiSans
                        font.pixelSize: root.fontPx(11)
                      }
                    }
                  }
                }
              }
            }

            // `:def <word>` result under its (only) row: the Look Up card body, run and state from WritingTools
            // (text selections keep the popup). Loaded only while shown: writingTools arrives after creation.
            Loader {
              id: lookupPanel
              active: root.lookupShown
              anchors.left: parent.left
              anchors.top: parent.top
              anchors.topMargin: resultsList.contentHeight + 6
              width: resultsList.width
              height: item ? item.implicitHeight : 0
              sourceComponent: Writing.LookupView {
                tools: root.writingTools
                keyHints: false
                paneMax: Math.max(60, lookupPanel.parent.height - lookupPanel.anchors.topMargin - chrome)
                onLinkClicked: k => root.openLookupLink(k)
              }
            }

            // Quick grid (exact ref bjarneo style: compress width+cols+tileH on detail; 1 hairline sep; grid nav; sub hidden colmode)
            Flickable {
              id: quickSide
              visible: root.quickMode
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              anchors.left: parent.left
              width: root.quickMode
                ? parent.quickRailW
                : parent.width * parent.listFrac
              clip: true
              boundsBehavior: Flickable.StopAtBounds
              contentHeight: Math.max(height, listArea.tileGeom.tileColumnHeight)
              interactive: contentHeight > height + 1
              ScrollBar.vertical: Menu.MenuScrollBar {}

              // One selection pill that slides between rail entries on the shared spring, like the results list's
              // highlight (the tiles only tint their disc). Snaps while the card opens: no slide from the last pane.
              Menu.MenuStretchPill {
                radius: Style.menuSelRadius
                readonly property Item cur: quickRepeater.count > root.selectedIndex ? quickRepeater.itemAt(root.selectedIndex) : null
                visible: !!cur
                opacity: cur ? cur.enterT : 1   // arrives with its entry
                x: cur ? cur.x + 2 : 0
                width: cur ? cur.width - 4 : 0
                targetTop: cur ? cur.y + 2 : 0
                targetBottom: cur ? cur.y + cur.height - 2 : 0
                animate: root.chromeReveal === 1
              }

              Grid {
                id: quickGrid
                width: quickSide.width
                height: Math.max(1, listArea.tileGeom.tileColumnHeight)
                columns: root.quickGridCols
                rowSpacing: listArea.tileGeom.tileGap
                columnSpacing: listArea.tileGeom.tileGap
                clip: true
                readonly property int tileH: listArea.tileGeom.tileH
                Timer { interval: 0; running: root.quickMode; repeat: false; onTriggered: root.resultCount = (root.quickDeck || []).length }

              Repeater {
                id: quickRepeater
                model: root.quickDeck || []
                delegate: Item {
                  id: railItem
                  required property var modelData
                  required property int index
                  readonly property bool isSel: root.selectedIndex === index
                  property real enterT: 1
                  opacity: enterT
                  transform: Translate { x: Math.round((1 - railItem.enterT) * -14) }
                  function enter() { railItem.enterT = 0; railEnter.restart() }
                  Component.onCompleted: if (root.cascadeNow()) railItem.enter()
                  Connections { target: root; function onOpenGenChanged() { if (root.cascadeNow()) railItem.enter() } }
                  SequentialAnimation {
                    id: railEnter
                    PauseAnimation { duration: Math.max(0, railItem.index) * 10 }
                    NumberAnimation { target: railItem; property: "enterT"; to: 1; duration: Style.menuAnimMs; easing.type: Easing.OutCubic }
                  }
                  readonly property var t: modelData || {}
                  width: (quickGrid.width - (quickGrid.columns-1)*quickGrid.columnSpacing) / quickGrid.columns
                  height: quickGrid.tileH
                  Menu.MenuHudTile {
                    anchors.fill: parent
                    selected: isSel
                    hovered: qma.containsMouse
                    glyph: t.glyph || "󰘔"
                    label: t.label || ""
                    badge: root.railBadges[t.mode || t.key] || "transparent"
                    tint: root.tintColor(t.tint)
                    fontFamily: root.uiFont
                    glyphPx: root.fontPx(24)
                    labelPx: root.fontPx(11)
                  }
                  MouseArea {
                    id: qma
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.selectDeckIndex(index)
                  }
                }
              }
            }
            }

            // mid hairline sep (ref style between compressed grid and detail)
            Rectangle {
              id: quickSep
              visible: root.quickMode
              anchors.top: parent.top; anchors.bottom: parent.bottom
              anchors.left: quickSide.right; anchors.leftMargin: 12
              width: 1 / Screen.devicePixelRatio; color: Style.m3outlineVariant
              opacity: root.quickMode ? 1 : 0
              Behavior on opacity { NumberAnimation { duration: Style.menuAnimMs } }
            }

            // Preview pane (file only for now, launcher style split; or quick feature detail when expanded)
            Item {
              visible: root.sideActive
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              anchors.left: root.quickMode ? quickSep.right : resultsList.right
              anchors.leftMargin: root.quickMode ? root.launcherGeom.sidePad : root.launcherGeom.panePad
              anchors.right: parent.right

              // Quick pane body: left rail is the selection indicator; no title/close row. No fade on entering Quick:
              // the growing card already reveals it (with the fade the first frames showed an empty card).
              Item {
                visible: root.quickMode
                anchors.fill: parent
                clip: true
                // Two slots: the next pane builds in the background (asynchronous) while the shown one stays, then they
                // swap in one frame and the new one settles in (16 px from the direction of travel; no fade: from 0 it
                // blanked the pane for a frame on every swap, three times in a held ↓). One synchronous
                // Loader froze ~0.4 s per rail step under load (pill and fade ran out inside it); one asynchronous Loader
                // blanked the pane while it built (a flicker on every step). The first pane after entering Quick builds at
                // once; a held arrow key skips the panes it passes (a newer pick replaces the one building).
                Item {
                  id: qdl
                  anchors.fill: parent
                  transform: Translate { id: qdlShift }
                  property int front: 0
                  readonly property Loader frontSlot: front === 0 ? slotA : slotB
                  readonly property Loader backSlot: front === 0 ? slotB : slotA
                  readonly property var item: frontSlot.item
                  readonly property var comp: root.quickMode ? root.quickPaneComp : null
                  onCompChanged: qdl.load()
                  Component.onCompleted: qdl.load()   // opened straight into Quick: comp is set from the start
                  function load() {
                    if (!qdl.comp) { slotA.sourceComponent = null; slotB.sourceComponent = null; return }
                    if (qdl.frontSlot.sourceComponent === qdl.comp) { qdl.backSlot.sourceComponent = null; return }
                    if (!qdl.frontSlot.item) {   // entering Quick: built at once, in place (the card's growth is the motion)
                      qdl.frontSlot.asynchronous = false
                      qdl.frontSlot.sourceComponent = qdl.comp
                      return
                    }
                    qdl.backSlot.asynchronous = true
                    qdl.backSlot.sourceComponent = qdl.comp
                  }
                  function swap(slot) {
                    if (slot !== qdl.backSlot || slot.sourceComponent !== qdl.comp) return
                    const old = qdl.frontSlot
                    qdl.front = 1 - qdl.front
                    old.sourceComponent = null
                    paneIn.restart()
                  }
                  Loader { id: slotA; anchors.fill: parent; visible: qdl.front === 0; onLoaded: qdl.swap(slotA) }
                  Loader { id: slotB; anchors.fill: parent; visible: qdl.front === 1; onLoaded: qdl.swap(slotB) }
                }
                Menu.MenuAnim { id: paneIn; target: qdlShift; property: "y"; from: Style.reduceMotion ? 0 : 16 * root.paneDir; to: 0; effects: true }
              }

              Panes.WindowInspector {
                visible: root.windowMode
                anchors.fill: parent
                root: launcherSelf
                address: root.windowMode && resultsList.currentItem && resultsList.currentItem.modelData
                  ? (resultsList.currentItem.modelData.address || "") : ""
              }

              // The highlighted paper (`#`): what tells it from its neighbours, and what to do with it.
              ColumnLayout {
                id: paperCard
                readonly property var paper: {
                  const it = resultsList.currentItem ? resultsList.currentItem.modelData : null
                  return it && it.special === "zotero" ? it : null
                }
                visible: root.zotMode
                anchors.fill: parent
                spacing: 6

                Text {
                  Layout.fillWidth: true
                  visible: !!paperCard.paper
                  text: paperCard.paper ? paperCard.paper.name : ""
                  textFormat: Text.PlainText
                  color: Style.menuInk
                  font.family: root.uiSans; font.pixelSize: root.fontPx(14); font.weight: Font.DemiBold
                  wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
                }
                Text {
                  Layout.fillWidth: true
                  visible: text !== ""
                  text: paperCard.paper ? paperCard.paper.authors : ""
                  textFormat: Text.PlainText
                  color: Style.menuInk
                  font.family: root.uiSans; font.pixelSize: root.fontPx(11)
                  wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                }
                Text {
                  Layout.fillWidth: true
                  visible: text !== ""
                  text: paperCard.paper ? [paperCard.paper.year, paperCard.paper.venue].filter(Boolean).join("  ·  ") : ""
                  textFormat: Text.PlainText
                  color: Style.m3onSurfaceVariant
                  font.family: root.uiSans; font.pixelSize: root.fontPx(11); font.features: Style.fontTabular
                  wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                }
                Menu.MenuDivider { Layout.fillWidth: true; visible: !!paperCard.paper }
                Text {
                  Layout.fillWidth: true
                  Layout.fillHeight: true
                  text: !paperCard.paper ? "" : (paperCard.paper.abstract || "No abstract in Zotero.")
                  textFormat: Text.PlainText
                  color: Style.menuInkDeep
                  opacity: paperCard.paper && paperCard.paper.abstract ? 1 : 0.6
                  font.family: root.uiSans; font.pixelSize: root.fontPx(11)
                  lineHeight: 1.25
                  wrapMode: Text.Wrap; elide: Text.ElideRight
                  clip: true
                  // No paper highlighted (the hint row, no match): the library glyph, large and quiet.
                  Text {
                    anchors.centerIn: parent
                    visible: !paperCard.paper
                    text: "󱉟"
                    color: Style.m3outlineVariant
                    font.family: Style.menuMono; font.pixelSize: root.fontPx(72)
                  }
                }
                Flow {
                  Layout.fillWidth: true
                  spacing: 6
                  visible: !!paperCard.paper && paperCard.paper.tags.length > 0
                  Repeater {
                    model: paperCard.paper ? paperCard.paper.tags : []
                    Menu.MenuChip { required property string modelData; fontScale: root.uiFontScale; icon: "󰓹"; label: modelData }
                  }
                }
              }

              // file preview (only when not quick detail)
              ColumnLayout {
                visible: root.fileMode && !root.quickMode
                anchors.fill: parent
                spacing: 6

                Text {
                  Layout.fillWidth: true
                  text: {
                    const it = resultsList.currentItem ? resultsList.currentItem.modelData : null
                    return it && it.path ? Data.basename(it.path) : "File preview"
                  }
                  textFormat: Text.PlainText
                  color: Style.menuInk
                  font.family: root.uiSans
                  font.pixelSize: root.fontPx(14)
                  elide: Text.ElideRight
                }
                Text {
                  Layout.fillWidth: true
                  text: {
                    const it = resultsList.currentItem ? resultsList.currentItem.modelData : null
                    return it && it.path ? Data.tildify(Data.dirname(it.path), root.homeDir) : ""
                  }
                  textFormat: Text.PlainText
                  color: Style.menuInkDeep
                  font.family: Style.fontData   // the rows' path column, same face
                  font.pixelSize: root.fontPx(12)
                  opacity: 0.7
                  elide: Text.ElideLeft
                }
                // "MP4 video · 579 KiB · today 15:27 · 1280 × 720 · 0:12"
                Text {
                  Layout.fillWidth: true
                  visible: text !== ""
                  text: {
                    const f = root.fileFacts
                    return f ? [f.kind, root.prettyBytes(f.bytes), Data.fileWhen(f.mtime, Date.now() / 1000)].concat(f.extra).join("  ·  ") : ""
                  }
                  textFormat: Text.PlainText
                  color: Style.m3onSurfaceVariant
                  font.family: root.uiSans; font.features: Style.fontTabular
                  font.pixelSize: root.fontPx(11)
                  elide: Text.ElideRight
                }
                Menu.MenuDivider { Layout.fillWidth: true }

                Item {
                  Layout.fillWidth: true
                  Layout.fillHeight: true
                  clip: true

                  Image {
                    anchors.fill: parent
                    anchors.margins: 4
                    visible: root.fileMode && resultsList.currentItem && resultsList.currentItem.modelData && root.isImageFile(resultsList.currentItem.modelData.path || "")
                    source: root.fileSide && resultsList.currentItem && resultsList.currentItem.modelData
                      && root.isImageFile(resultsList.currentItem.modelData.path || "") && resultsList.currentItem.modelData.path
                      ? "file://" + resultsList.currentItem.modelData.path : ""
                    fillMode: Image.PreserveAspectFit
                    // Decode at preview size, not full resolution.
                    sourceSize.width: 1024
                    asynchronous: true
                    retainWhileLoading: true   // the last preview until the next decodes (blanked per arrow step)
                  }

                  Image {
                    anchors.fill: parent
                    anchors.margins: 4
                    // First page of a PDF, a frame of a video.
                    visible: root.fileMode && root.pdfPreviewPath !== ""
                    source: visible ? root.pdfPreviewPath : ""
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    cache: false
                  }

                  Text {
                    anchors.fill: parent
                    anchors.margins: 4
                    visible: root.fileMode && resultsList.currentItem && resultsList.currentItem.modelData && root.isTextFile(resultsList.currentItem.modelData.path || "")
                    textFormat: Text.PlainText
                    text: root.filePreviewText
                    color: Style.menuInkDeep
                    font.family: root.uiFont
                    font.pixelSize: root.fontPx(10)
                    wrapMode: Text.Wrap
                    elide: Text.ElideRight   // by height
                  }

                  Text {
                    anchors.fill: parent
                    anchors.margins: 4
                    visible: root.fileMode && root.filePreviewMeta !== ""
                    text: root.filePreviewMeta
                    color: Style.menuInkDeep
                    font.family: Style.fontData
                    font.pixelSize: root.fontPx(10)
                    wrapMode: Text.Wrap
                  }
                  // No picture of this kind (archive, audio, binary): its glyph, large and quiet.
                  Text {
                    anchors.centerIn: parent
                    visible: root.fileMode && root.currentFilePath() !== "" && root.filePreviewMeta === "" && root.pdfPreviewPath === ""
                      && !root.isImageFile(root.currentFilePath()) && !root.isTextFile(root.currentFilePath())
                    text: root.fileGlyph(Data.basename(root.currentFilePath()), false)
                    color: Style.m3outlineVariant
                    font.family: Style.menuMono
                    font.pixelSize: root.fontPx(72)
                  }
                }
              }
            }
          }
        }

        Text {
          Layout.fillWidth: true
          visible: !root.quickMode && text !== ""
          elide: Text.ElideRight
          text: {
            const it = resultsList.currentItem ? resultsList.currentItem.modelData : null
            if (root.quickMode) return ""
            if (!it) return ""
            if (it.footer) return it.footer
            if (it.special === "action" && it.command && it.command.length) return "$ " + it.command.join(" ")
            if (it.special === "file" && it.path) return "$ xdg-open " + it.path
            if (it.special === "bind") return "$ hyprctl eval 'asahi_run_bind(" + root.luaQuote(it.desc) + ")'"
            if (it.special === "project") return "$ cd " + Data.tildify(it.path, root.homeDir) + " && nvim ."
            // App rows keep the DesktopEntry under `raw`.
            if (it.execString || it.raw?.execString) return "$ " + (it.execString || it.raw.execString)
            if (it.exec) return "$ " + it.exec
            if (it.command && it.command.length) return "$ " + (it.command.join ? it.command.join(" ") : it.command)
            return it.comment || ""
          }
          textFormat: Text.PlainText
          color: Style.m3outline
          // A command line reads as one: mono (fontData); a plain comment stays sans.
          font.family: text.startsWith("$ ") ? Style.fontData : root.uiSans
          font.pixelSize: root.fontPx(11)
          rightPadding: rowActions.width > 0 ? rowActions.width + 10 : 0
          // The highlighted file's / paper's actions sit on this line: the side card's height is all the preview's.
          Row {
            id: rowActions
            readonly property string file: root.fileMode && !root.quickMode && !root.openWithPath ? root.currentFilePath() : ""
            readonly property var paper: root.zotMode ? paperCard.paper : null
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            RowPill { visible: rowActions.file !== ""; icon: "󰏌"; label: "Open"; onClicked: root.launchCurrent() }
            RowPill {
              visible: rowActions.file !== "" || root.openWithPath !== ""; icon: "󰀻"; label: "Open with"; selected: root.openWithPath !== ""
              onClicked: root.openWithPath ? root.closeOpenWith() : root.openWith(rowActions.file)
            }
            RowPill { visible: rowActions.file !== ""; icon: "󰉋"; label: "Show in folder"; onClicked: root.revealPath(rowActions.file) }
            RowPill {
              visible: rowActions.file !== ""; icon: "󰆏"; label: "Copy path"
              onClicked: { root.copyText(rowActions.file); root.closeLauncher() }
            }
            RowPill { visible: !!rowActions.paper && rowActions.paper.pdf !== ""; icon: "󰈦"; label: "Open PDF"; onClicked: root.launchCurrent() }
            RowPill {
              visible: !!rowActions.paper; icon: "󱉟"; label: "In Zotero"
              onClicked: { Quickshell.execDetached([root.binDir + "/asahi-launch", "xdg-open", rowActions.paper.select]); root.closeLauncher() }
            }
            RowPill {
              visible: !!rowActions.paper && rowActions.paper.link !== ""; icon: "󰌹"; label: "Web page"
              onClicked: { Quickshell.execDetached([root.binDir + "/asahi-launch", "xdg-open", rowActions.paper.link]); root.closeLauncher() }
            }
            RowPill {
              visible: !!rowActions.paper && rowActions.paper.citekey !== ""; icon: "󰆏"; label: "\\cite"
              onClicked: { root.copyText(Papers.cite(rowActions.paper.citekey)); root.closeLauncher() }
            }
          }
        }

      }

      // Screenshot preview overlay (copy / open / delete)
      Rectangle {
        anchors.fill: parent
        color: Style.menuDim
        visible: root.shotPreviewPath !== ""
        radius: Style.menuPanelRadius
        z: 30

        MouseArea { anchors.fill: parent; onClicked: root.shotPreviewPath = "" }

        Image {
          anchors.centerIn: parent
          width: parent.width * 0.86
          height: parent.height * 0.82
          source: root.shotPreviewPath !== "" ? ("file://" + root.shotPreviewPath) : ""
          fillMode: Image.PreserveAspectFit
          sourceSize.width: 2048
          asynchronous: true
          cache: false  // an annotated shot keeps its path
        }

        RowLayout {
          anchors.bottom: parent.bottom
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottomMargin: 28
          spacing: 10

          // Same pills as the gallery pane's header (Copy uses its glyph).
          Menu.MenuPill { icon: "󰅌"; label: "Copy"; fontScale: root.uiFontScale; onClicked: root.copyShot(root.shotPreviewPath) }
          Menu.MenuPill { icon: "󰏌"; label: "Open"; fontScale: root.uiFontScale; onClicked: root.openShot(root.shotPreviewPath) }
          Menu.MenuPill { icon: "󰏫"; label: "Annotate"; fontScale: root.uiFontScale; onClicked: root.annotateShot(root.shotPreviewPath) }
          Menu.MenuPill {
            icon: "󰆴"; label: "Delete"; fg: Style.red; fontScale: root.uiFontScale
            onClicked: root.deleteShot(root.shotPreviewPath)
          }
        }
      }
      // Cursor shield: after open / a layer change the card reflows under a
      // resting pointer, and every row sliding past flips the cursor shape and
      // hover. Swallow hover (not clicks) until the pointer really moves.
      MouseArea {
        anchors.fill: parent
        anchors.margins: -launcherBox.cardMargin
        z: 1000
        enabled: !root.pointerLive
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        cursorShape: Qt.ArrowCursor
        onPositionChanged: (mouse) => root.pointerMoved(mapToGlobal(mouse.x, mouse.y))
      }

    }
  }
}
