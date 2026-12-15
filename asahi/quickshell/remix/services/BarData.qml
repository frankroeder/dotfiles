pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "../modules/bar/BarModel.js" as BarModel

// What every bar shows, fetched once: with two bars each one polled, forked and parsed the same data
// (two dnf checks, two nmcli monitors, two `hyprctl clients` per window event). Bars bind to this.
Singleton {
  id: root

  readonly property string binDir: Quickshell.env("HOME") + "/.dotfiles/asahi/bin"

  // ---- CPU / RAM / heatpipe / SMC temperature, sampled in-process every 3 s ----
  property real cpuPerc: 0
  property real memPerc: 0
  property real heatpipeW: -1
  property real tempAvg: -1
  // tempAvg is the SoC die sensor when the kernel has one (Aurora: macsmc "SoC Die Temperature"), else the SMC average.
  property bool tempIsDie: false
  property var cpuHistory: []
  property var memHistory: []
  readonly property int maxGraphHist: 22
  property real cpuPrevTotal: 0
  property real cpuPrevIdle: 0
  property string heatpipePath: ""
  property var tempPaths: []

  function sampleStats() {
    procStat.reload()
    const f = procStat.text().split("\n", 1)[0].trim().split(/\s+/)
    let total = 0
    for (let i = 1; i <= 8; i++) total += Number(f[i]) || 0
    const idle = (Number(f[4]) || 0) + (Number(f[5]) || 0)
    const dt = total - cpuPrevTotal
    if (cpuPrevTotal > 0 && dt > 0) cpuPerc = Math.max(0, Math.round(100 * (dt - (idle - cpuPrevIdle)) / dt))
    cpuPrevTotal = total
    cpuPrevIdle = idle
    cpuHistory.push(cpuPerc)
    if (cpuHistory.length > maxGraphHist) cpuHistory.shift()

    procMeminfo.reload()
    const mt = /MemTotal:\s+(\d+)/.exec(procMeminfo.text())
    const ma = /MemAvailable:\s+(\d+)/.exec(procMeminfo.text())
    if (mt && ma) memPerc = Math.floor(100 * (Number(mt[1]) - Number(ma[1])) / Number(mt[1]))
    memHistory.push(memPerc)
    if (memHistory.length > maxGraphHist) memHistory.shift()

    if (heatpipePath !== "") {
      heatpipeFile.reload()
      const uw = Number(heatpipeFile.text().trim())
      heatpipeW = isFinite(uw) && heatpipeFile.text().trim() !== "" ? Math.round(uw / 100000) / 10 : -1
    }

    // The die sensor alone, else the average of the SMC system temperatures (storage / battery outliers excluded at
    // discovery), millidegrees. One SMC read every 3 s instead of 23 with the die sensor.
    let sum = 0, n = 0
    for (let i = 0; i < tempFiles.count; i++) {
      const fv = tempFiles.objectAt(i)
      fv.reload()
      const v = Number(fv.text().trim())
      if (fv.text().trim() !== "" && isFinite(v)) { sum += v; n++ }
    }
    tempAvg = n > 0 ? Math.round(sum / n / 1000) : -1
  }

  // Locked (asahi-lock holds $XDG_RUNTIME_DIR/asahi-locked for the whole lock) or the saver up (an overlay on every
  // output, up to 12.5 min per AC idle): the bar is covered, so its polling pauses (`paused`: stats every 3 s
  // repainted every bar, the 30 s network poll, Ccu's refresh and chip roll); each runs once when it ends
  // (triggeredOnStart). nmcli monitor's pushes keep working.
  property bool locked: false
  FileView {
    path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/asahi-locked"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.locked = true
    onLoadFailed: root.locked = false
  }
  // The screensaver is up (it holds $XDG_RUNTIME_DIR/asahi-saver while a scene shows): toasts wait under it.
  property bool saverUp: false
  readonly property bool paused: locked || saverUp
  FileView {
    path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/asahi-saver"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.saverUp = true
    onLoadFailed: root.saverUp = false
  }
  // A resume: Qt timers stand still through s2idle, so a SystemClock waited out its old minute timer and showed the
  // time from before the sleep for up to a minute after wake. asahi-idle wake (hypridle's after_sleep_cmd, and every
  // return from idle) touches $XDG_RUNTIME_DIR/asahi-idle-wake; that and the unlock bump clockEpoch, the bar clocks
  // re-read the time (Clock.qml).
  property int clockEpoch: 0
  onLockedChanged: root.clockEpoch++
  FileView {
    path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/asahi-idle-wake"
    watchChanges: true
    printErrors: false
    onFileChanged: { root.clockEpoch++; root.wokeAt = Date.now() }
  }

  Timer { interval: 3000; running: !root.paused; repeat: true; triggeredOnStart: true; onTriggered: root.sampleStats() }
  FileView { id: procStat; path: "/proc/stat"; blockLoading: true }
  FileView { id: procMeminfo; path: "/proc/meminfo"; blockLoading: true }
  FileView { id: heatpipeFile; path: root.heatpipePath; blockLoading: true }
  Instantiator {
    id: tempFiles
    model: root.tempPaths
    delegate: FileView { required property string modelData; path: modelData; blockLoading: true }
  }
  Process {
    running: true
    command: ["sh", "-c", "for d in /sys/class/hwmon/hwmon*; do [ \"$(cat \"$d/name\")\" = macsmc_hwmon ] || continue; "
      + "for t in \"$d\"/temp*_input; do [ \"$(cat \"${t%_input}_label\" 2>/dev/null)\" = 'SoC Die Temperature' ] && { echo \"DIE $t\"; exit; }; done; "
      + "for t in \"$d\"/temp*_input; do case \"$(cat \"${t%_input}_label\" 2>/dev/null)\" in *NAND*|*Battery*) ;; "
      + "*) echo \"$t\";; esac; done; done"]
    stdout: StdioCollector {
      onStreamFinished: {
        const lines = text.split("\n").filter(p => p !== "")
        root.tempIsDie = lines.length === 1 && lines[0].indexOf("DIE ") === 0
        root.tempPaths = root.tempIsDie ? [lines[0].slice(4)] : lines
      }
    }
  }
  Process {
    running: true
    command: ["sh", "-c", "for f in /sys/class/hwmon/hwmon*/power*_label; do " +
      "case $(cat \"$f\") in Heatpipe*) echo \"${f%_label}_input\"; exit;; esac; done"]
    stdout: StdioCollector { onStreamFinished: root.heatpipePath = text.trim() }
  }

  // ---- SysPanel detail: per-core list and tooltips, only while a panel asks (the scripts fork) ----
  property string cpuTooltip: ""
  property string memTooltip: ""
  property var cpuCores: []
  function refreshDetail() {
    if (!cpuScriptProc.running) cpuScriptProc.running = true
    if (!memScriptProc.running) memScriptProc.running = true
  }
  Process {
    id: cpuScriptProc
    command: [root.binDir + "/asahi-cpu"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const data = JSON.parse(text.trim())
          root.cpuTooltip = data.tooltip || ""
          root.cpuCores = data.cores || []
        } catch (e) {}
      }
    }
  }
  Process {
    id: memScriptProc
    command: [root.binDir + "/asahi-memory"]
    stdout: StdioCollector {
      onStreamFinished: {
        try { root.memTooltip = JSON.parse(text.trim()).tooltip || "" } catch (e) {}
      }
    }
  }

  // ---- Apple Silicon (notch geometry) ----
  property bool appleSiliconHost: false
  Process {
    running: true
    command: ["bash", "-c", "grep -qi apple /proc/device-tree/compatible 2>/dev/null && echo yes || echo no"]
    stdout: StdioCollector { onStreamFinished: root.appleSiliconHost = text.trim() === "yes" }
  }

  // ---- Package updates, every 30 min ----
  property bool updatesAvailable: false
  Process {
    id: updatesProc
    // No --cacheonly: as a user it reads ~/.cache/libdnf5 even when days old (asahi-pkg updates).
    // Offline (exit 1) falls back to the cache, so known updates do not vanish from the bar. Then the Flatpaks
    // (remote-ls, offline its cache): Firefox and the other apps update there. On a metered default route (a phone
    // hotspot, NetworkManager's "yes" / "yes (guessed)") both read their caches only, like offline.
    command: ["sh", "-c", "case $(nmcli -t -f METERED general 2>/dev/null) in yes*) m=1;; *) m=;; esac; "
      + "if [ -n \"$m\" ]; then c=1; else dnf check-update -q >/dev/null 2>&1; c=$?; fi; "
      + "[ $c = 1 ] && { dnf check-update --cacheonly -q >/dev/null 2>&1; c=$?; }; [ $c = 100 ] && { echo 1; exit; }; "
      + "f=$([ -z \"$m\" ] && flatpak remote-ls --updates --columns=application 2>/dev/null) "
      + "|| f=$(flatpak remote-ls --updates --cached --columns=application 2>/dev/null); [ -n \"$f\" ] && echo 1 || echo 0"]
    stdout: StdioCollector { onStreamFinished: root.updatesAvailable = text.trim() === "1" }
  }
  Timer {
    interval: 1800000; running: true; repeat: true; triggeredOnStart: true
    onTriggered: if (!updatesProc.running) updatesProc.running = true
  }
  // After an upgrade (asahi-pkg tui-upgrade / tui-flatpak-update, the `update` autoload): check at once, else the
  // updates icon stayed lit up to 30 min (idea: dhrruvsharma).
  IpcHandler {
    target: "updates"
    function refresh(): void { if (!updatesProc.running) updatesProc.running = true }
  }

  // ---- Hyprland clients for the workspace icons ----
  property var hyprClients: []
  property int wsWindowVersion: 0
  property int wsIconRefreshes: 0
  property bool clientsAgain: false   // asked during a run: that run's list may predate the change (one more run)
  // refreshMonitors: Quickshell applies `workspace` before `focusedmon` (stale activeWorkspace).
  function refreshWorkspaceIcons(retries) {
    wsWindowVersion = (wsWindowVersion + 1) % 10000
    Hyprland.refreshMonitors()
    if (hyprClientsProc.running) root.clientsAgain = true; else hyprClientsProc.running = true
    if (retries > wsIconRefreshes) wsIconRefreshes = retries
    if (wsIconRefreshes > 0 && !wsIconRefreshTimer.running) wsIconRefreshTimer.restart()
  }
  Process {
    id: hyprClientsProc
    command: ["hyprctl", "clients", "-j"]
    onExited: if (root.clientsAgain) { root.clientsAgain = false; Qt.callLater(root.refreshWorkspaceIcons, 0) }
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.hyprClients = JSON.parse(text.trim())
          root.wsWindowVersion = (root.wsWindowVersion + 1) % 10000
          // Every window has its class: the retries after an open (8 × 180 ms, for a class that comes late) are done.
          if (!root.clientsAgain && root.hyprClients.every(c => c.class)) { root.wsIconRefreshes = 0; wsIconRefreshTimer.stop() }
        } catch (e) {}
      }
    }
    Component.onCompleted: root.refreshWorkspaceIcons(0)
  }
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      const n = event.name || ""
      // Not activewindow: it fires on every pointer crossing (the glyph follows activeToplevel).
      if (["openwindow", "closewindow", "movewindow", "workspace", "focusedmon", "changefloatingmode", "fullscreen", "pin",
           "togglegroup", "moveintogroup", "moveoutofgroup"].some(x => n.includes(x)))
        root.refreshWorkspaceIcons(n.includes("openwindow") ? 8 : 0)
    }
  }
  Connections {
    target: Hyprland.toplevels
    ignoreUnknownSignals: true
    function onValuesChanged() { root.refreshWorkspaceIcons(4) }
  }
  Connections {
    target: Hyprland.workspaces
    ignoreUnknownSignals: true
    function onValuesChanged() { root.refreshWorkspaceIcons(0) }
  }
  Timer {
    id: wsIconRefreshTimer
    interval: 180
    repeat: true
    onTriggered: {
      root.wsIconRefreshes--
      root.refreshWorkspaceIcons(0)
      if (root.wsIconRefreshes <= 0) stop()
    }
  }

  // ---- Network: nmcli monitor pushes changes; the slow poll only tracks Wi-Fi signal ----
  property string netText: "󰤨"
  property string netName: ""
  property string netConnectivity: "unknown"
  property bool vpnUp: false
  property string vpnName: ""
  property string vpnUuid: ""   // the NetworkManager profile; "" for an external tunnel
  property int vpnSince: 0
  // "VPN dropped" toast (BarModel.vpnDropped): the VPN went by itself while its link stayed up. Expected, so silent:
  // the Network pane or `tuhhvpn down` switched it off (vpnOffAt), or the machine just woke (wokeAt: a suspend takes
  // all down), or its profile is gone (the Proton app's disconnect deletes it: nothing to reconnect, the toast's
  // Reconnect failed).
  property real vpnOffAt: 0
  property real wokeAt: 0
  FileView {
    path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/asahi-vpn-off"   // tuhhvpn down touches it
    watchChanges: true
    printErrors: false
    onFileChanged: root.vpnOffAt = Date.now()
  }
  function vpnDropToast(name, uuid) {
    // notify-send waits, detached, for the click or the card closing; a failed reconnect says why. OpenConnect (TUHH)
    // needs a login (no GUI secret agent: a plain `up` always failed with "Secrets were required"): the Network pane's
    // login dialog opens for it (IPC `launcher vpnSignIn`).
    Quickshell.execDetached(["sh", "-c",
      "nmcli connection show uuid \"$2\" >/dev/null 2>&1 || exit 0; " +
      "a=$(notify-send -a Network -A reconnect=Reconnect 'VPN dropped' \"$1 went down, the network is still up\"); " +
      "[ \"$a\" = reconnect ] || exit 0; " +
      "case $(nmcli -g vpn.service-type connection show uuid \"$2\" 2>/dev/null) in " +
      "*openconnect*) exec qs -c remix ipc --any-display call launcher vpnSignIn \"$2\" ;; esac; " +
      "e=$(nmcli -w 30 connection up uuid \"$2\" 2>&1) || notify-send -a Network 'VPN reconnect failed' \"$e\"",
      "sh", name, uuid])
  }
  // A refresh asked for during a run runs once after it (dropped, the change waited for the next push).
  property bool netAgain: false
  function refreshNet() { if (netProc.running) root.netAgain = true; else netProc.running = true }
  // An off counts until 15 s after the last time the VPN was seen up, not 15 s of clock: the next sample can come much
  // later (a dropped refresh, while locked) and toasted "VPN dropped" for his own off. Seen = a sample, or a 30 s tick
  // while up (NM pushes every change: no push = still up; else a switch's stamp hid a later real drop for good).
  property real vpnSeenAt: 0
  Process {
    id: netProc
    command: [root.binDir + "/asahi-network", "--bar"]
    onExited: if (root.netAgain) { root.netAgain = false; Qt.callLater(root.refreshNet) }
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const data = JSON.parse(text.trim())
          const now = Date.now()
          if (BarModel.vpnDropped({ vpn: root.vpnUp, uuid: root.vpnUuid, link: root.netName }, { vpn: !!data.vpn, link: data.name || "" },
            root.vpnOffAt > root.vpnSeenAt - 15000 || now - root.wokeAt < 30000)) root.vpnDropToast(root.vpnName, root.vpnUuid)
          if (data.vpn) root.vpnSeenAt = now
          root.netText = data.text || "󰤮"
          root.netName = data.name || ""
          root.netConnectivity = data.connectivity || "unknown"
          root.vpnUp = !!data.vpn
          root.vpnName = data.vpnName || ""
          root.vpnUuid = data.vpnUuid || ""
          root.vpnSince = Number(data.vpnSince) || 0
        } catch (e) {}
      }
    }
  }
  Process {
    running: true
    // pdeathsig: nmcli dies with qs (a SIGTERMed qs would orphan it).
    command: ["setpriv", "--pdeathsig", "TERM", "nmcli", "monitor"]
    stdout: SplitParser { onRead: netDebounce.restart() }
  }
  Timer { id: netDebounce; interval: 500; onTriggered: root.refreshNet() }
  // NetworkManager pushes every change (nmcli monitor); the 30 s tick only follows the Wi-Fi signal: the link level
  // from /proc/net/wireless, no fork (the script is 40 tasks a run). A tick after a pause (start, unlock, saver gone)
  // runs the whole script once.
  FileView { id: wirelessFile; path: "/proc/net/wireless"; blockLoading: true; printErrors: false }
  function sampleSignal() {
    if (BarModel.wifiGlyphs.indexOf(root.netText) < 0) return   // not on Wi-Fi: nothing to follow
    wirelessFile.reload()
    // A reading is negative dBm with the kernel's "updated" dot; no station info prints the line with a bare 0 (full bars).
    const m = /^\s*\w+:\s+\S+\s+\S+\s+(-\d+)\./m.exec(wirelessFile.text())
    if (m) root.netText = BarModel.wifiGlyph(m[1])
  }
  Timer {
    interval: 30000; running: !root.paused; repeat: true; triggeredOnStart: true
    property real last: 0
    onTriggered: {
      if (Date.now() - last > 31000) root.refreshNet()
      else { root.sampleSignal(); if (root.vpnUp) root.vpnSeenAt = Date.now() }
      last = Date.now()
    }
  }

  // ---- Agent usage (asahi-ccu): one run feeds every bar's usage chip (a Process per bar ran it twice a tick, the
  // second waiting on ccu.lock). timeout: a provider fetch that never answered held a run (25 MB) for minutes. ----
  property var ccuData: null
  signal ccuFailed()   // unreadable output: the chips show "CCu ?"
  function refreshCcu() { if (!ccuProc.running) ccuProc.running = true }
  Process {
    id: ccuProc
    command: ["timeout", "60", "/usr/bin/python3", root.binDir + "/asahi-ccu"]
    stdout: StdioCollector {
      onStreamFinished: {
        try { root.ccuData = JSON.parse(text.trim()) } catch (e) { root.ccuFailed() }
      }
    }
  }
  Timer { interval: 5 * 60 * 1000; running: !root.paused; repeat: true; triggeredOnStart: true; onTriggered: root.refreshCcu() }

  // ---- Airplane mode (asahi-airplane): every radio blocked. rfkill's own event stream — each radio at start, then
  // every change, the Wi-Fi / Bluetooth switches' too — so nothing polls (BarModel.rfkillAirplane). ----
  property bool airplane: false
  property var radios: ({})
  Process {
    running: true
    command: ["setpriv", "--pdeathsig", "TERM", "rfkill", "event"]
    stdout: SplitParser {
      onRead: line => { const a = BarModel.rfkillAirplane(root.radios, line); if (a !== null) root.airplane = a }
    }
  }
}
