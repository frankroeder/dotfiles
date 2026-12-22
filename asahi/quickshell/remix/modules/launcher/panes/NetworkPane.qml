import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../menu" as Menu
import "../../../"
import "../../../services" as Services
import "../quick_models.js" as QuickModels
import "../net_detail.js" as NetDetail
// Qualified on purpose: shell.qml loads the launcher by Loader source, so qs never scans this directory and a bare
// sibling type (LanDevices) is "not a type" in the live shell (an offscreen file: harness hides that).
import "." as Panes

// Network pane: Wi-Fi / LAN / VPN state and controls, network list, tools.
// `root` is the LauncherWindow (fontPx, uiFont/uiSans, launcherGeom, quickMode, quickPaneKey, binDir, ...).
Item {
  property var root
  id: quickNetworkRoot
  anchors.fill: parent
  // full port of network from old (wifi enable/scan/list/conn + tooltip/ssid, eth toggle, refresh, state/procs; compressed)
  property var wifiNetworks: []
  // Diffed by ssid: a reassigned JS-array model resets the ListView and
  // jumped the scrolled list back to the top whenever a network appeared. Saved profiles the scan misses follow.
  ScriptModel {
    id: wifiNetworksModel; objectProp: "ssid"
    // "Scanning…" until the first list lands: instant when NetworkManager scanned in the last 30 s (`--rescan auto` takes
    // its list then), else its scan (~4 s) — no own cache of older, soon-replaced rows.
    values: !quickNetworkRoot.wifiScanned ? []
      : QuickModels.wifiListRows(quickNetworkRoot.wifiQuery === "" ? quickNetworkRoot.otherNetworks : quickNetworkRoot.wifiShown, quickNetworkRoot.wifiEnabled && !quickNetworkRoot.wifiMissing
        ? quickNetworkRoot.savedRows : [],
        quickNetworkRoot.knownOpen || quickNetworkRoot.wifiQuery !== "")
  }
  // `/` (or a list longer than 12) shows a filter: it searches every network the scan saw, not only the 20 listed.
  property string wifiQuery: ""
  property bool wifiSearch: false
  property var wifiAll: []
  function wifiMatch(n) { return n.ssid.toLowerCase().indexOf(quickNetworkRoot.wifiQuery.toLowerCase()) !== -1 }
  readonly property var wifiShown: quickNetworkRoot.wifiQuery === "" || !quickNetworkRoot.wifiEnabled ? quickNetworkRoot.wifiNetworks || []
    : QuickModels.wifiSections(quickNetworkRoot.wifiAll.filter(quickNetworkRoot.wifiMatch).slice(0, 20))
  // The connected network is the card above (signal, security, Disconnect, Details); only a filter lists it.
  readonly property var otherNetworks: (quickNetworkRoot.wifiNetworks || []).filter(n => !n.active)
  // NetworkManager lists no Wi-Fi device (brcmfmac or its firmware did not load): say so instead of "No network".
  property bool wifiMissing: false
  property bool knownOpen: false   // the "Known networks" fold, closed on every open of the pane
  property bool wifiEnabled: true
  property string currentWifiSsid: ""
  property bool wifiScanned: false
  // False until the first asahi-network answer: show "Checking…" instead of
  // flashing "No network" / "Not connected" for a frame.
  property bool wifiChecked: false
  // Cached NM state from asahi-network (full/limited/portal/none/unknown); refreshed with every scan.
  property string netConnectivity: "unknown"
  // The default route is metered (a phone hotspot; asahi-network) and what that link carried since it came up.
  property bool netMetered: false
  property real meteredBytes: 0
  // Same URL the NM probe hits (asahi-connectivity.conf): the portal intercepts it. Test-enforced equal.
  readonly property string portalUrl: "http://nmcheck.gnome.org/check_network_status.txt"
  property bool wifiScanning: false
  property string wifiDevice: ""
  property string wifiTooltip: ""
  property string ethDevice: ""
  property string ethState: ""
  property string ethConnection: ""
  property bool ethConnected: false
  property var ethDevices: []
  property bool showPasswordPrompt: false
  property string pendingSsid: ""
  property string pendingSec: ""
  property bool passReveal: false
  property string passwordError: ""
  property string connectingSsid: ""
  // OpenConnect login (TUHH): the passphrase dialog with a username row; vpnPrompt = the profile while it asks. The
  // password lives here only until the helper's stdin took it.
  property var vpnPrompt: null
  property string vpnPromptUser: ""
  property string vpnPass: ""

  // NetworkManager VPN / WireGuard profiles. TUHH is NM-openconnect: its pill opens the login dialog
  // (`asahi-vpn-openconnect`); `tuhhvpn` (terminal) only while no profile exists, to make one.
  readonly property string vpnTuhhScript: Quickshell.env("HOME") + "/.dotfiles/bin/Linux/tuhhvpn"
  property var vpnProfiles: []
  property var vpnTargets: []
  property var vpnExternal: []
  property var vpnTools: ({ openconnect: false, wireguard: false, openvpn: false, vpnc: false })
  property string vpnSummary: "No profiles"
  property string vpnPublicIp: ""
  property string vpnStatus: ""
  property string vpnError: ""
  property bool vpnBusy: false
  property var vpnPending: null
  property string vpnStage: ""
  property string vpnIpKey: ""
  // A reply landing after the pane is gone ran against a dead context (QuickModels null): abort it on the way out.
  property var vpnIpXhr: null
  Component.onCompleted: root.paneSeed("network", quickNetworkRoot)   // the last LAN list: Devices skips "Looking around…"
  Component.onDestruction: {
    root.paneKeep("network", quickNetworkRoot, ["lan"])
    if (vpnIpXhr) vpnIpXhr.abort()
    quickNetworkRoot.dropWifiQr()
  }
  property var vpnLastConns: []
  property var vpnLastDetails: ({})
  // Live tunnel facts from asahi-vpn-info (local reads: kill switch, default route, DNS, MTU); see vpnInfoKey.
  property var vpnInfo: ({})

  // Saved wifi profile names (known-network grouping, omarchy-style).
  property var savedWifi: ({})
  // The same profiles with uuid / last use (NetDetail.savedProfiles), and the ones no scan row shows.
  property var savedProfiles: []
  readonly property var savedRows: NetDetail.savedRows(quickNetworkRoot.savedProfiles.filter(p => quickNetworkRoot.wifiMatch({ ssid: p.name })),
    (quickNetworkRoot.wifiNetworks || []).map(n => n.ssid))

  // Detail sheet of one network over the pane (NetDetailSheet); uuid "" = a network without a profile.
  property bool detailOpen: false
  function openDetail(uuid, ssid) {
    detailSheet.uuid = uuid
    detailSheet.ssid = ssid
    detailSheet.load()
    quickNetworkRoot.detailOpen = true
  }
  function closeDetail() {
    quickNetworkRoot.detailOpen = false
    root.focusLauncherInput()
  }
  // The profile behind a scan row: the active one for the connected row (its name may differ), else by name.
  function profileFor(net) {
    const p = (quickNetworkRoot.savedProfiles || []).find(x => net.active ? x.active : x.name === net.ssid)
    return p ? p.uuid : ""
  }

  // Live throughput of the active device + connection quality (rolling
  // router/internet ping, packet loss) while the panel is open.
  property real netRxRate: 0
  property real netTxRate: 0
  property real prevRxBytes: -1
  property real prevTxBytes: -1
  property real prevSampleMs: 0
  property string statsDevice: ""
  property var routerPings: []
  property var netPings: []

  // Devices on this LAN (asahi-lan watch, idea: uBruckhaus/omarchy-wlan-monitor): one collector while the Devices tab is
  // shown (it pings a trusted network once on start, never in the background), a JSON line per change; edits (trust,
  // rename, pin, grouping) go back as JSON lines on its stdin.
  property string netTab: "networks"  // networks | devices
  // Shown tab: with Wi-Fi off on a wired link there are no networks to list, so Devices (who is on this LAN; untrusted
  // networks are never pinged) until a tab is picked. The saved netTab stays.
  property bool tabPicked: false
  readonly property string shownTab: !quickNetworkRoot.tabPicked && quickNetworkRoot.wifiCompact ? "devices" : quickNetworkRoot.netTab
  // The last tab survives closing the pane (the grouping already lives in lan.json).
  FileView {
    id: tabFile
    path: Quickshell.env("HOME") + "/.local/state/asahi/network-tab"
    blockLoading: true
    printErrors: false
    onLoaded: {
      const t = tabFile.text().trim()
      if (t === "devices") quickNetworkRoot.netTab = t
    }
  }
  onNetTabChanged: if (tabFile.text().trim() !== netTab) tabFile.setText(netTab)
  property var lan: ({})
  function lanCmd(cmd) {
    if (lanProc.running) lanProc.write((typeof cmd === "string" ? cmd : JSON.stringify(cmd)) + "\n")
  }
  // Launcher Esc: the detail sheet, then the Devices layers (rename, open row, search).
  function handleEscape() {
    if (quickNetworkRoot.detailOpen) { quickNetworkRoot.closeDetail(); return true }
    if (quickNetworkRoot.shownTab === "networks" && (quickNetworkRoot.wifiQuery || quickNetworkRoot.wifiSearch)) {
      wifiFilter.text = ""; quickNetworkRoot.wifiSearch = false; return true
    }
    return quickNetworkRoot.shownTab === "devices" && lanDevices.handleEscape()
  }
  Process {
    id: lanProc
    // pdeathsig: the collector (it shares port 5353 with avahi) dies with qs.
    command: ["setpriv", "--pdeathsig", "TERM", root.binDir + "/asahi-lan", "watch"]
    running: quickNetworkRoot.live && quickNetworkRoot.shownTab === "devices"
    stdinEnabled: true
    stdout: SplitParser { onRead: line => quickNetworkRoot.lan = JSON.parse(line) }
  }

  function pingAvg(samples) {
    let total = 0, count = 0
    for (let i = 0; i < samples.length; i++) {
      if (samples[i] !== null) { total += samples[i]; count++ }
    }
    return count > 0 ? total / count : -1
  }
  function fmtPing(ms) {
    if (ms < 0) return "--"
    return ms.toFixed(ms > 0 && ms < 10 ? 1 : 0) + " ms"
  }
  function pingLoss(samples) {
    if (samples.length === 0) return "--"
    let lost = 0
    for (let i = 0; i < samples.length; i++) if (samples[i] === null) lost++
    return Math.round(lost * 100 / samples.length) + "%"
  }
  function sampleThroughput() {
    const dev = quickNetworkRoot.ethConnected ? quickNetworkRoot.ethDevice : quickNetworkRoot.wifiDevice
    if (!dev || throughputProc.running) return
    if (dev !== quickNetworkRoot.statsDevice) {
      quickNetworkRoot.statsDevice = dev
      quickNetworkRoot.prevSampleMs = 0
    }
    throughputProc.command = ["cat",
      "/sys/class/net/" + dev + "/statistics/rx_bytes",
      "/sys/class/net/" + dev + "/statistics/tx_bytes"]
    throughputProc.running = true
  }

  function notifyNet(title, body) {
    Quickshell.execDetached(["notify-send", "-a", "Network", title, body])
  }
  function rescanWifi() { quickNetworkRoot.scanWifi(true) }
  function disconnectWifi() {
    if (!quickNetworkRoot.wifiDevice) return
    Quickshell.execDetached(["nmcli", "device", "disconnect", quickNetworkRoot.wifiDevice])
    quickNetworkRoot.currentWifiSsid = ""
    quickNetworkRoot.dropWifiQr()
    Qt.callLater(quickNetworkRoot.scanWifi)
  }
  // asahi-speedtest: ~15 s of curl against speed.cloudflare.com; `--live` prints each phase as it lands.
  property string speedResult: ""
  // Dials (idea: omarchy quattro SpeedTestOverlay): numbers parsed from the --live lines, one full scale for both that
  // steps up once a reading passes ~92 % of it, and a short sweep to full and back as a test starts.
  readonly property var speedNums: QuickModels.parseSpeedLine(quickNetworkRoot.speedResult)
  readonly property real speedScale: [100, 250, 500, 1000, 2500]
    .find(s => Math.max(quickNetworkRoot.speedNums.down || 0, quickNetworkRoot.speedNums.up || 0) <= s * 0.92) || 5000
  property bool speedIgnite: false
  Timer { id: igniteTimer; interval: 450; onTriggered: quickNetworkRoot.speedIgnite = false }
  function runSpeedtest() {
    if (speedProc.running) return
    quickNetworkRoot.speedResult = "Measuring latency…"
    quickNetworkRoot.speedIgnite = !Style.reduceMotion
    igniteTimer.restart()
    speedProc.running = true
  }
  Process {
    id: speedProc
    command: [root.binDir + "/asahi-speedtest", "--live"]
    stdout: SplitParser { onRead: line => { if (line.trim()) quickNetworkRoot.speedResult = line.trim() } }
    onExited: function(code) { if (code !== 0) quickNetworkRoot.speedResult = "Speed test failed (offline?)" }
  }
  // Join-QR for the active network (asahi-wifi-qr → PNG in XDG_RUNTIME_DIR).
  property string wifiQrPath: ""
  property string wifiQrFile: ""
  property string wifiQrError: ""
  function dropWifiQr() {
    if (quickNetworkRoot.wifiQrFile) Quickshell.execDetached(["rm", "-f", "--", quickNetworkRoot.wifiQrFile])
    quickNetworkRoot.wifiQrFile = ""
    quickNetworkRoot.wifiQrPath = ""
  }
  function toggleWifiQr() {
    if (quickNetworkRoot.wifiQrPath) { quickNetworkRoot.dropWifiQr(); return }
    if (wifiQrProc.running) return
    quickNetworkRoot.wifiQrError = ""
    wifiQrProc.running = true
  }
  Process {
    id: wifiQrProc
    command: [root.binDir + "/asahi-wifi-qr"]
    stdout: StdioCollector {
      onStreamFinished: if (text.trim()) {
        quickNetworkRoot.wifiQrFile = text.trim()
        quickNetworkRoot.wifiQrPath = "file://" + text.trim() + "?" + Date.now()
      }
    }
    stderr: StdioCollector { onStreamFinished: if (text.trim()) quickNetworkRoot.wifiQrError = text.trim().replace(/^asahi-wifi-qr: /, "") }
  }
  // asahi-wifi-band pins the profile to 2.4/5 GHz (band-steering flaps). Cycles auto → 5 → 2.4 (QuickModels.nextBand).
  property string wifiBand: ""
  // Band labels the current SSID has shown. Grows until the SSID changes: a one-AP scan must not hide the pill.
  property var heldBands: []
  // The band the link is on now ("5 GHz"), from the scan's in-use row: the Auto pill names it.
  readonly property string activeBand: ((quickNetworkRoot.wifiNetworks || []).find(n => n.active) || {}).band || ""
  // Facts copy on click (IP, gateway, BSSID…): the value flashes "Copied" for a moment.
  property string copiedFact: ""
  Timer { id: copiedFactTimer; interval: 1200; onTriggered: quickNetworkRoot.copiedFact = "" }
  function copyFact(key, value) {
    if (!value) return
    Quickshell.execDetached(["wl-copy", value])
    quickNetworkRoot.copiedFact = key
    copiedFactTimer.restart()
  }
  onCurrentWifiSsidChanged: {
    quickNetworkRoot.heldBands = []
    quickNetworkRoot.refreshBand()
  }
  function refreshBand() {
    if (!quickNetworkRoot.currentWifiSsid) { quickNetworkRoot.wifiBand = ""; return }
    if (!bandProc.running) bandProc.running = true
  }
  function cycleBand() {
    if (bandSetProc.running) return
    const next = QuickModels.nextBand(quickNetworkRoot.wifiBand, quickNetworkRoot.heldBands)
    if (next === (quickNetworkRoot.wifiBand || "auto")) return
    // A transient unit: destroying the pane mid-switch must not kill the script before its revert.
    bandSetProc.command = ["systemd-run", "--user", "--wait", "--quiet", "--collect",
      root.binDir + "/asahi-wifi-band", next]
    bandSetProc.running = true
  }
  Process {
    id: bandProc
    command: [root.binDir + "/asahi-wifi-band", "status", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        quickNetworkRoot.wifiBand = text.trim() ? JSON.parse(text).band : ""
      }
    }
  }
  Process {
    id: bandSetProc
    onExited: function(code) {
      if (code !== 0) quickNetworkRoot.notifyNet("Wi-Fi band", "Switch failed; kept the previous band")
      quickNetworkRoot.refreshBand()
      Qt.callLater(quickNetworkRoot.scanWifi)
    }
  }
  // Optimistic toggle with a settle window: while radioSettle runs, the
  // periodic power poll must not overwrite the button state (nmcli reports
  // the OLD radio state for a moment, which made the button flip-flop),
  // and no wifi rescans fire until the radio has actually switched.
  function toggleWifi() {
    const turningOn = !quickNetworkRoot.wifiEnabled
    quickNetworkRoot.wifiEnabled = turningOn
    if (!turningOn) {
      quickNetworkRoot.wifiNetworks = []
      quickNetworkRoot.currentWifiSsid = ""
      quickNetworkRoot.wifiScanning = false
    }
    radioSettle.stop()
    radioProc.command = ["nmcli", "radio", "wifi", turningOn ? "on" : "off"]
    radioProc.running = true
  }
  Process {
    id: radioProc
    onExited: radioSettle.restart()
  }
  Timer {
    id: radioSettle
    interval: 1500
    onTriggered: {
      if (quickNetworkRoot.wifiEnabled) quickNetworkRoot.scanWifi()
      else if (!wifiPowerCheck.running) wifiPowerCheck.running = true
    }
  }
  // One adapter (default: the card's own) up / down; a dock + a USB adapter each get a row.
  function toggleEth(dev, connected) {
    const d = dev || quickNetworkRoot.ethDevice
    const on = dev ? connected : quickNetworkRoot.ethConnected
    Quickshell.execDetached(["nmcli", "device", on ? "disconnect" : "connect", d])
    Qt.callLater(function() { ethCheck.running = true })
  }
  // The other wired adapters beside the card's own (a dock, a second USB adapter): one compact row each.
  readonly property var ethOthers: (quickNetworkRoot.ethDevices || []).filter(d => d.device !== quickNetworkRoot.ethDevice)
  function disconnectSsid(ssid) {
    Quickshell.execDetached(["nmcli", "con", "down", "id", ssid])
    quickNetworkRoot.currentWifiSsid = ""
    Qt.callLater(quickNetworkRoot.scanWifi)
  }
  // Forget a saved profile in place (omarchy's 'x'); the row drops from
  // "Known networks" on the next scan. By uuid where known (names need not be unique).
  property string forgetArmed: ""
  Timer { id: forgetDisarm; interval: 3000; onTriggered: quickNetworkRoot.forgetArmed = "" }
  function armForget(ssid, uuid) {
    if (quickNetworkRoot.forgetArmed !== ssid) { quickNetworkRoot.forgetArmed = ssid; forgetDisarm.restart(); return }
    quickNetworkRoot.forgetArmed = ""
    quickNetworkRoot.forgetSsid(ssid, uuid)
  }
  function forgetSsid(ssid, uuid) {
    if (!ssid && !uuid) return
    forgetProc.targetSsid = ssid
    forgetProc.command = ["nmcli", "connection", "delete"].concat(uuid ? ["uuid", uuid] : ["id", ssid])
    forgetProc.running = true
  }
  function applyVpnProfiles(connections, details) {
    quickNetworkRoot.vpnLastConns = connections || []
    quickNetworkRoot.vpnLastDetails = details || {}
    const merged = QuickModels.mergeVpnDetails(connections, details || {})
    const runnable = QuickModels.filterRunnableProfiles(merged, quickNetworkRoot.vpnTools)
    quickNetworkRoot.vpnProfiles = runnable
    let targets = QuickModels.nmTargets(runnable)
    let hasTuhh = false
    for (let i = 0; i < targets.length; i++) {
      if ((targets[i].gateway || "").indexOf("tuhh.de") !== -1 || targets[i].label === "TUHH-VPN")
        hasTuhh = true
    }
    if (quickNetworkRoot.vpnTools.openconnect && !hasTuhh) {
      targets = [{
        key: "cli:tuhh",
        label: "TUHH-VPN",
        detail: "No profile · tuhhvpn sets it up",
        glyph: QuickModels.GLYPH_SHIELD_LOCK,
        gateway: "any1.rz.tuhh.de",
        kind: "openconnect-cli",
        active: false
      }].concat(targets)
    }
    quickNetworkRoot.vpnTargets = targets
    quickNetworkRoot.vpnSummary = QuickModels.nmSummary(runnable)
    quickNetworkRoot.maybeFetchPublicIp()
    // IPC `launcher vpnSignIn <uuid>` (the "VPN dropped" card): that profile's login, once it is listed (the first
    // calls, from the tool checks, have no profiles yet). While a VPN action runs, tapVpn would drop it: the refresh
    // after that action picks the request up.
    const signIn = root.vpnSignInUuid ? targets.find(t => t.uuid === root.vpnSignInUuid) : null
    if (signIn && !quickNetworkRoot.vpnBusy) {
      root.vpnSignInUuid = ""
      // Its login card already up (a refused login's re-ask, a second Reconnect): keep what is typed there.
      const asking = quickNetworkRoot.showPasswordPrompt && quickNetworkRoot.vpnPrompt && quickNetworkRoot.vpnPrompt.uuid === signIn.uuid
      if (!signIn.active && !asking) quickNetworkRoot.tapVpn(signIn)
    }
  }
  Connections {   // asked while the pane is open: read the list now
    target: quickNetworkRoot.root
    function onVpnSignInUuidChanged() { if (quickNetworkRoot.root.vpnSignInUuid) quickNetworkRoot.refreshVpn() }
  }
  function launchTuhhVpn() {
    root.execAndClose([root.binDir + "/asahi-launch-or-focus-tui", quickNetworkRoot.vpnTuhhScript])
  }
  function refreshVpn() {
    if (vpnListProc.running || vpnDetailsProc.running) return
    vpnListProc.running = true
  }
  function startVpnUp(target) {
    // OpenConnect: the helper logs in with the dialog's username + password (stdin, written on start; never argv). A
    // transient unit, like the band switch: destroying the pane mid-login must not kill it.
    const login = target.kind === "openconnect"
    vpnConnectProc.command = login ? ["systemd-run", "--user", "--wait", "--quiet", "--collect", "--pipe",
      root.binDir + "/asahi-vpn-openconnect", target.uuid, quickNetworkRoot.vpnPromptUser]
      : ["nmcli"].concat(target.args || [])
    vpnConnectProc.stdinEnabled = login
    quickNetworkRoot.vpnStatus = (login ? "Signing in to " : "Connecting to ") + target.label + "…"
    quickNetworkRoot.vpnError = ""
    quickNetworkRoot.vpnBusy = true
    vpnConnectProc.running = true
  }
  // OpenConnect secrets are agent-only and no GUI secret agent runs (a plain `up` fails): ask here, then the helper
  // does what `nmcli --ask` did in a terminal. The username comes from the profile (saved there after a login); a
  // retry after a refused login keeps the one typed.
  function askVpnLogin(target, why) {
    quickNetworkRoot.vpnPrompt = target
    quickNetworkRoot.passwordError = why
    if (why) { quickNetworkRoot.showPasswordPrompt = true; return }
    vpnUserProc.command = ["nmcli", "-g", "vpn.user-name", "connection", "show", "uuid", target.uuid]
    vpnUserProc.running = true
  }
  Process {
    id: vpnUserProc
    stdout: StdioCollector {
      onStreamFinished: {
        quickNetworkRoot.vpnPromptUser = String(text || "").trim()
        if (quickNetworkRoot.showPasswordPrompt) passDialog.resetFields()   // already open (it was the Wi-Fi card): the user lands
        else quickNetworkRoot.showPasswordPrompt = true
      }
    }
  }
  function submitVpnLogin(user, pass) {
    const target = quickNetworkRoot.vpnPrompt
    quickNetworkRoot.vpnPromptUser = user
    quickNetworkRoot.vpnPass = pass
    quickNetworkRoot.showPasswordPrompt = false
    quickNetworkRoot.connectVpn(target)
  }
  function tapVpn(target) {
    if (!target || quickNetworkRoot.vpnBusy) return
    if (target.kind === "openconnect-cli") {   // no TUHH profile yet: tuhhvpn makes it (terminal)
      quickNetworkRoot.launchTuhhVpn()
      return
    }
    if (target.active) {
      quickNetworkRoot.vpnPending = null
      quickNetworkRoot.vpnStage = "final"
      quickNetworkRoot.vpnStatus = "Disconnecting…"
      quickNetworkRoot.vpnError = ""
      quickNetworkRoot.vpnBusy = true
      Services.BarData.vpnOffAt = Date.now()   // your own off: no "VPN dropped" toast
      vpnConnectProc.command = ["nmcli", "connection", "down", "uuid", target.uuid]
      vpnConnectProc.running = true
      return
    }
    if (target.kind === "openconnect") { quickNetworkRoot.askVpnLogin(target, ""); return }
    quickNetworkRoot.connectVpn(target)
  }
  function connectVpn(target) {
    // Refuse before the handover: a profile without its username used to drop the working VPN first.
    if (QuickModels.needsUsername(target) && target.hasUsername === false) {
      quickNetworkRoot.vpnError = "\"" + target.label + "\" has no username"
      return
    }
    const active = QuickModels.activeNmProfile(quickNetworkRoot.vpnProfiles)
    quickNetworkRoot.vpnPending = target
    if (active && active.uuid !== target.uuid) {
      quickNetworkRoot.vpnStage = "handover"
      quickNetworkRoot.vpnStatus = "Switching…"
      quickNetworkRoot.vpnError = ""
      quickNetworkRoot.vpnBusy = true
      Services.BarData.vpnOffAt = Date.now()
      vpnConnectProc.command = ["nmcli", "connection", "down", "uuid", active.uuid]
      vpnConnectProc.running = true
      return
    }
    quickNetworkRoot.vpnStage = "final"
    quickNetworkRoot.startVpnUp(target)
  }
  function copyPublicIp() {
    if (!quickNetworkRoot.vpnPublicIp) return
    Quickshell.execDetached(["wl-copy", quickNetworkRoot.vpnPublicIp])
    quickNetworkRoot.vpnStatus = "Copied " + quickNetworkRoot.vpnPublicIp
  }
  function maybeFetchPublicIp() {
    const ext = (quickNetworkRoot.vpnExternal[0] && quickNetworkRoot.vpnExternal[0].device) || ""
    // Another Wi-Fi / LAN / tunnel is another public IP: refetch, and drop the old one meanwhile.
    const key = [quickNetworkRoot.vpnSummary, ext, quickNetworkRoot.currentWifiSsid,
      quickNetworkRoot.ethConnected ? quickNetworkRoot.ethConnection : ""].join("|")
    if (key === quickNetworkRoot.vpnIpKey && quickNetworkRoot.vpnPublicIp) return
    if (key !== quickNetworkRoot.vpnIpKey) quickNetworkRoot.vpnPublicIp = ""
    quickNetworkRoot.vpnIpKey = key
    const xhr = new XMLHttpRequest()
    xhr.onreadystatechange = function() {
      if (xhr.readyState !== XMLHttpRequest.DONE) return
      if (xhr.status !== 200 || !quickNetworkRoot) return   // the pane may be gone (switched away while it ran)
      const ip = QuickModels.parsePublicIp(xhr.responseText)
      if (ip) quickNetworkRoot.vpnPublicIp = ip
    }
    quickNetworkRoot.vpnIpXhr = xhr
    xhr.open("GET", "https://checkip.amazonaws.com")
    xhr.send()
  }
  function tapNetwork(net) {
    if (net.active) { quickNetworkRoot.disconnectSsid(net.ssid); return }
    quickNetworkRoot.requestConnect(net.ssid, net.sec)
  }
  function requestConnect(ssid, sec) {
    // One attempt at a time: a second tap would overwrite targetSsid.
    if (connectProc.running || savedCheckProc.running) return
    if (!QuickModels.wifiNeedsPassword(sec)) { quickNetworkRoot.doConnect(ssid, null); return }
    savedCheckProc.targetSsid = ssid
    savedCheckProc.targetSec = sec || ""
    savedCheckProc.command = [
      "bash", "-c",
      // -e no: names with ':' or '\\' print unescaped, so grep -Fx matches (a miss would
      // treat a saved profile as new and delete it after a failed connect).
      "nmcli -e no -g NAME connection show | grep -Fx -- " + root.shQuote(ssid) + " >/dev/null && echo saved || echo new"
    ]
    savedCheckProc.running = true
  }
  // Stays open (omarchy behavior): the row shows "Connecting…", failures
  // reopen the passphrase prompt with the reason instead of bailing to an
  // external editor. A typed passphrase runs as a transient unit that deletes the
  // profile `connect` just created when it fails: a pane switch mid-connect used to
  // leave that wrong-passphrase profile, which later taps connected without a prompt.
  // SSID / PSK reach it through the environment (-E NAME copies ours), not systemd-run's argv,
  // and nmcli reads the PSK from stdin (`--ask`): no argv carries it.
  function doConnect(ssid, pass) {
    quickNetworkRoot.showPasswordPrompt = false
    quickNetworkRoot.passwordError = ""
    quickNetworkRoot.connectingSsid = ssid
    connectProc.targetSsid = ssid
    connectProc.usedPassword = !!pass
    // The unit writes nmcli's error to ERRF (systemd-run --wait drops the unit's output); the wrapper prints it.
    connectProc.environment = pass ? { SSID: ssid, PSK: pass, ERRF: Quickshell.env("XDG_RUNTIME_DIR") + "/asahi-wifi-connect.err" } : {}
    connectProc.command = pass
      ? ["bash", "-c", "systemd-run --user --wait --quiet --collect -E SSID -E PSK -E ERRF bash -c "
        + "'printf \"%s\\n\" \"$PSK\" | nmcli -w 30 --ask dev wifi connect \"$SSID\" 2>\"$ERRF\" || { nmcli connection delete id \"$SSID\" >/dev/null 2>&1; exit 1; }'; "
        + "rc=$?; cat \"$ERRF\" 2>/dev/null; rm -f \"$ERRF\"; exit $rc"]
      : ["nmcli", "-w", "30", "dev", "wifi", "connect", ssid]
    connectProc.running = true
  }

  // `rescan` forces a fresh scan (Rescan pill); the poll takes NetworkManager's list (auto: a forced
  // off-channel scan every 6 s skewed the latency chips and starved Bluetooth on the shared radio).
  function scanWifi(rescan) {
    // Radio off (or still settling after a toggle): no point scanning —
    // repeated failed scans while off were a major source of list churn.
    if (quickNetworkRoot.wifiEnabled && !radioSettle.running) {
      quickNetworkRoot.wifiScanning = true
      wifiListProc.command = ["nmcli", "-w", "8", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY,FREQ", "dev", "wifi", "list"]
        .concat(quickNetworkRoot.wifiDevice ? ["ifname", quickNetworkRoot.wifiDevice] : [], ["--rescan", rescan ? "yes" : "auto"])
      if (!wifiListProc.running) wifiListProc.running = true
    }
    wifiProc.running = true
    wifiPowerCheck.running = true
    ethCheck.running = true
    savedWifiProc.running = true
    quickNetworkRoot.refreshVpn()
  }

  Process {
    id: wifiProc
    command: [root.binDir + "/asahi-network"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const d = JSON.parse((text || "").trim() || "{}")
          quickNetworkRoot.wifiTooltip = d.tooltip || ""
          quickNetworkRoot.wifiChecked = true
          quickNetworkRoot.netConnectivity = d.connectivity || "unknown"
          quickNetworkRoot.netMetered = !!d.metered
          quickNetworkRoot.meteredBytes = Number(d.meteredBytes) || 0
          // Fast first answer while the first scan runs; after that the scan's in-use row owns the SSID.
          const m = (d.tooltip || "").match(/^Connected to (.+)$/m)
          if (m && !quickNetworkRoot.wifiScanned) quickNetworkRoot.currentWifiSsid = m[1].trim()
        } catch (_) {}
      }
    }
  }
  Process {
    id: wifiListProc
    command: ["true"]  // set dynamically in scanWifi before .running (avoids init-time wifiDevice + ensures reactive)
    stdout: StdioCollector { id: wifiListOut; waitForEnd: true }
    stderr: StdioCollector {}
    onExited: function(code) {
      quickNetworkRoot.wifiScanning = false
      // A failed / timed-out scan keeps the last list and SSID; a first one ends "Scanning…" (it stayed for good when all failed).
      if (code !== 0) { quickNetworkRoot.wifiScanned = true; return }
      const rows = (wifiListOut.text || "").trim().split("\n").filter(l => l).map(l => QuickModels.nmcliFields(l))
      // The SSID is the in-use row's, so a dropped link clears it (the status tooltip never did).
      const inUse = rows.find(p => p[0] === "*")
      const ssidNow = inUse ? inUse[1] || "" : ""
      // The SSID handler clears heldBands. A same-SSID scan then keeps the longer band list.
      quickNetworkRoot.currentWifiSsid = ssidNow
      quickNetworkRoot.heldBands = ssidNow
        ? QuickModels.holdBands(quickNetworkRoot.heldBands, QuickModels.ssidBands(rows, ssidNow))
        : []
      quickNetworkRoot.wifiScanned = true
      const out = []; const seen = {}
      // Several access points share a name (eduroam): the one in use comes first, so the row (and the hero's signal
      // and band) is the connected AP's, not the strongest namesake's (it read "2.4 GHz" on a ch 64 link). A split, not
      // a sort: V4's sort is not stable, it shuffled the other rows and their APs' signal / band twitched between scans.
      for (const p of rows.filter(r => r[0] === "*").concat(rows.filter(r => r[0] !== "*"))) {
        if (p.length < 3) continue
        const ssid = p[1] || ""
        if (!ssid || seen[ssid]) continue
        seen[ssid] = true
        out.push({
          ssid: ssid, signal: parseInt(p[2])||0, sec: p[3]||"", active: ssid === quickNetworkRoot.currentWifiSsid,
          known: quickNetworkRoot.savedWifi[ssid] === true,
          band: QuickModels.formatHeaderFreq(p[4] || "")
        })
      }
      // A scan can momentarily report only the active AP; keep the last list.
      let next = out
      if (out.length === 1 && out[0].active && (quickNetworkRoot.wifiNetworks || []).length > 1) {
        next = [out[0]].concat((quickNetworkRoot.wifiNetworks || []).filter(n => n.ssid !== out[0].ssid))
      }
      // The 20 best (connected, known, signal), in held order: rows on screen keep their place between scans. The filter
      // searches every network the scan saw (wifiAll).
      const all = QuickModels.wifiOrder(next, quickNetworkRoot.wifiNetworks)
      if (JSON.stringify(all) !== JSON.stringify(quickNetworkRoot.wifiAll)) quickNetworkRoot.wifiAll = all
      next = QuickModels.wifiSections(QuickModels.wifiOrder(next, quickNetworkRoot.wifiNetworks, 20))
      // Only reassign when contents actually changed — a fresh array per
      // 6s poll rebuilt every Repeater row and made the list twitch.
      if (JSON.stringify(next) !== JSON.stringify(quickNetworkRoot.wifiNetworks))
        quickNetworkRoot.wifiNetworks = next
    }
  }
  Process {
    id: wifiPowerCheck
    command: ["nmcli", "radio", "wifi"]
    stdout: StdioCollector {
      onStreamFinished: {
        // Don't fight an in-flight toggle: nmcli briefly reports the old
        // radio state, which flip-flopped the Enable/Disable button.
        if (radioProc.running || radioSettle.running) return
        quickNetworkRoot.wifiEnabled = (text || "").trim().indexOf("enabled") !== -1
        // Radio off, also from outside the pane: no stale list or "Connected".
        if (!quickNetworkRoot.wifiEnabled) {
          quickNetworkRoot.wifiNetworks = []
          quickNetworkRoot.currentWifiSsid = ""
          quickNetworkRoot.heldBands = []
        }
      }
    }
  }
  Process {
    id: ethCheck
    command: ["nmcli", "-t", "-f", "DEVICE,TYPE,STATE,CONNECTION", "device", "status"]
    stdout: StdioCollector {
      onStreamFinished: {
        const devices = []
        const lines = (text || "").trim().split("\n").filter(l => l)
        quickNetworkRoot.wifiMissing = lines.length > 0 && !lines.some(l => QuickModels.nmcliFields(l)[1] === "wifi")
        for (const line of lines) {
          const p = QuickModels.nmcliFields(line)
          if (p[1] === "wifi" && !quickNetworkRoot.wifiDevice) quickNetworkRoot.wifiDevice = p[0] || ""
          if (p[1] !== "ethernet") continue
          devices.push({ device: p[0] || "", state: p[2] || "", connection: p.slice(3).join(":") || "" })
        }
        quickNetworkRoot.ethDevices = devices
        const active = devices.find(d => d.state === "connected") || devices[0] || null
        quickNetworkRoot.ethDevice = active ? active.device : ""
        quickNetworkRoot.ethState = active ? active.state : ""
        quickNetworkRoot.ethConnection = active ? active.connection : ""
        quickNetworkRoot.ethConnected = active ? active.state === "connected" : false
        const names = {}
        const profiles = quickNetworkRoot.vpnProfiles || []
        for (let i = 0; i < profiles.length; i++) names[profiles[i].name] = true
        quickNetworkRoot.vpnExternal = QuickModels.parseExternalTunnels(text || "", names)
      }
    }
  }
  Process {
    id: savedCheckProc
    property string targetSsid: ""
    property string targetSec: ""
    stdout: StdioCollector {
      onStreamFinished: {
        const saved = (text || "").trim() === "saved"
        if (saved) quickNetworkRoot.doConnect(savedCheckProc.targetSsid, null)
        // `dev wifi connect` cannot make an 802.1X profile (identity, CA): every try read "wrong password".
        else if (QuickModels.wifiPlaceKind(savedCheckProc.targetSec) === "signin")
          quickNetworkRoot.notifyNet("Sign-in network", savedCheckProc.targetSsid + " needs a profile with identity and CA certificate: use Editor")
        else {
          quickNetworkRoot.pendingSsid = savedCheckProc.targetSsid
          quickNetworkRoot.pendingSec = savedCheckProc.targetSec
          quickNetworkRoot.passwordError = ""
          quickNetworkRoot.vpnPrompt = null   // a Wi-Fi prompt (an open VPN login switches over)
          quickNetworkRoot.showPasswordPrompt = true
        }
      }
    }
  }
  Process {
    id: connectProc
    property string targetSsid: ""
    property bool usedPassword: false
    stdout: StdioCollector { id: connectOut; waitForEnd: true }
    stderr: StdioCollector { id: connectErr; waitForEnd: true }
    onExited: function(code) {
      quickNetworkRoot.connectingSsid = ""
      const why = QuickModels.connectFailure((connectOut.text || "") + "\n" + (connectErr.text || ""))
      if (code === 0) {
        quickNetworkRoot.notifyNet("Connected", connectProc.targetSsid)
        quickNetworkRoot.currentWifiSsid = connectProc.targetSsid
      } else if (connectProc.usedPassword && why.reprompt) {
        // A refused passphrase (the unit dropped its new profile): re-prompt. Out of range / DHCP / timeout say so
        // instead; saved profiles never re-prompt (those failures must not delete their settings).
        quickNetworkRoot.pendingSsid = connectProc.targetSsid
        quickNetworkRoot.passwordError = why.message
        quickNetworkRoot.vpnPrompt = null
        quickNetworkRoot.showPasswordPrompt = true
      } else {
        // A saved profile never prompts: a refused stored key needs Forget + rejoin.
        quickNetworkRoot.notifyNet("Could not connect", connectProc.targetSsid + ": "
          + (!connectProc.usedPassword && why.message.indexOf("Wrong password") === 0 ? "saved password refused — Forget, then rejoin" : why.message))
      }
      Qt.callLater(quickNetworkRoot.scanWifi)
    }
  }
  Process {
    id: forgetProc
    property string targetSsid: ""
    onExited: function(code) {
      quickNetworkRoot.notifyNet(code === 0 ? "Forgotten" : "Could not forget", forgetProc.targetSsid)
      Qt.callLater(quickNetworkRoot.scanWifi)
    }
  }

  Process {
    id: savedWifiProc
    command: ["nmcli", "-t", "-f", "NAME,UUID,TYPE,TIMESTAMP,ACTIVE", "connection", "show"]
    stdout: StdioCollector {
      onStreamFinished: {
        // nmcli -t escapes ':' in values as '\:' (nmcliFields undoes it)
        const rows = (text || "").trim().split("\n").filter(l => l).map(l => QuickModels.nmcliFields(l))
        const profiles = NetDetail.savedProfiles(rows)
        const map = {}
        for (const p of profiles) map[p.name] = true
        quickNetworkRoot.savedWifi = map
        if (JSON.stringify(profiles) !== JSON.stringify(quickNetworkRoot.savedProfiles)) quickNetworkRoot.savedProfiles = profiles
      }
    }
  }
  Process {
    id: throughputProc
    command: ["true"]
    stdout: StdioCollector {
      onStreamFinished: {
        const values = (text || "").trim().split(/\s+/)
        if (values.length < 2) return
        const now = Date.now()
        const rx = Number(values[0]); const tx = Number(values[1])
        const seconds = (now - quickNetworkRoot.prevSampleMs) / 1000
        if (quickNetworkRoot.prevSampleMs > 0 && seconds > 0) {
          quickNetworkRoot.netRxRate = Math.max(0, (rx - quickNetworkRoot.prevRxBytes) / seconds)
          quickNetworkRoot.netTxRate = Math.max(0, (tx - quickNetworkRoot.prevTxBytes) / seconds)
        }
        quickNetworkRoot.prevRxBytes = rx
        quickNetworkRoot.prevTxBytes = tx
        quickNetworkRoot.prevSampleMs = now
      }
    }
  }
  Process {
    id: pingProc
    command: [root.binDir + "/asahi-net-quality"].concat(quickNetworkRoot.pingRouter ? [] : ["--no-router"])
    stdout: StdioCollector {
      onStreamFinished: {
        const p = (text || "").trim().split(/\s+/)
        if (p.length < 2) return
        const router = p[0] === "x" ? null : parseFloat(p[0])
        const inet = p[1] === "x" ? null : parseFloat(p[1])
        quickNetworkRoot.routerPings = quickNetworkRoot.routerPings.concat([router]).slice(-5)
        quickNetworkRoot.netPings = quickNetworkRoot.netPings.concat([inet]).slice(-5)
      }
    }
  }

  Process {
    command: ["sh", "-c", "command -v openvpn >/dev/null && echo ovpn; { test -x /usr/libexec/nm-vpnc-service || test -x /usr/lib/nm-vpnc-service; } && echo vpnc; true"]
    running: true
    stdout: StdioCollector {
      onStreamFinished: {
        const blob = (text || "")
        const next = Object.assign({}, quickNetworkRoot.vpnTools)
        next.openvpn = blob.indexOf("ovpn") !== -1
        next.vpnc = blob.indexOf("vpnc") !== -1
        quickNetworkRoot.vpnTools = next
        quickNetworkRoot.applyVpnProfiles(quickNetworkRoot.vpnLastConns, quickNetworkRoot.vpnLastDetails)
      }
    }
  }
  Process {
    command: ["sh", "-c", "command -v openconnect >/dev/null"]
    running: true
    onExited: function(code) {
      const next = Object.assign({}, quickNetworkRoot.vpnTools)
      next.openconnect = code === 0
      quickNetworkRoot.vpnTools = next
      quickNetworkRoot.applyVpnProfiles(quickNetworkRoot.vpnLastConns, quickNetworkRoot.vpnLastDetails)
    }
  }
  Process {
    id: vpnListProc
    command: ["nmcli", "-t", "-f", "NAME,UUID,TYPE,ACTIVE,FILENAME", "connection", "show"]
    property var pending: []
    stdout: StdioCollector {
      id: vpnListOut
      waitForEnd: true
    }
    onExited: function(code) {
      if (code !== 0) return
      const conns = QuickModels.parseNmcliConnections(vpnListOut.text || "")
      vpnListProc.pending = conns
      const uuids = []
      for (let i = 0; i < conns.length; i++) {
        if (conns[i].kind === "vpn") uuids.push(conns[i].uuid)
      }
      if (uuids.length === 0) {
        quickNetworkRoot.applyVpnProfiles(conns, {})
        return
      }
      vpnDetailsProc.command = ["nmcli", "-t", "-f", "connection.uuid,vpn.service-type,vpn.data", "connection", "show"].concat(uuids)
      vpnDetailsProc.running = true
    }
  }
  Process {
    id: vpnDetailsProc
    command: ["true"]
    stdout: StdioCollector {
      id: vpnDetailsOut
      waitForEnd: true
    }
    onExited: function(code) {
      if (code !== 0) {
        quickNetworkRoot.applyVpnProfiles(vpnListProc.pending || [], {})
        return
      }
      quickNetworkRoot.applyVpnProfiles(
        vpnListProc.pending || [],
        QuickModels.parseNmcliVpnDetails(vpnDetailsOut.text || "")
      )
    }
  }
  Process {
    id: vpnConnectProc
    command: ["true"]
    stdout: StdioCollector { id: vpnConnOut; waitForEnd: true }
    stderr: StdioCollector { id: vpnConnErr; waitForEnd: true }
    // asahi-vpn-openconnect: the password, then stdin closes (its read ends).
    onStarted: if (stdinEnabled) { write(quickNetworkRoot.vpnPass + "\n"); quickNetworkRoot.vpnPass = ""; stdinEnabled = false }
    onExited: function(code) {
      if (quickNetworkRoot.vpnStage === "handover") {
        quickNetworkRoot.vpnStage = ""
        vpnHandover.restart()
        return
      }
      const target = quickNetworkRoot.vpnPending
      quickNetworkRoot.vpnStage = ""
      quickNetworkRoot.vpnBusy = false
      quickNetworkRoot.vpnPending = null
      quickNetworkRoot.vpnPass = ""
      if (code !== 0) {
        const output = String(vpnConnErr.text || "") + "\n" + String(vpnConnOut.text || "")
        const why = output.replace(/\s+/g, " ").trim().slice(0, 140)
        quickNetworkRoot.vpnStatus = ""
        if (!quickNetworkRoot.live) quickNetworkRoot.notifyNet("VPN failed", why || "VPN command failed")   // the launcher closed meanwhile
        // The helper's 2 = the server refused the login: ask again, with its words.
        if (code === 2 && target && target.kind === "openconnect") quickNetworkRoot.askVpnLogin(target, why || "Login failed")
        else quickNetworkRoot.vpnError = why || "VPN command failed"
      } else {
        quickNetworkRoot.vpnError = ""
        quickNetworkRoot.vpnStatus = ""
      }
      Qt.callLater(quickNetworkRoot.refreshVpn)
    }
  }
  Timer {
    id: vpnHandover
    interval: 0
    onTriggered: {
      const target = quickNetworkRoot.vpnPending
      if (!target) { quickNetworkRoot.vpnBusy = false; return }
      quickNetworkRoot.vpnStage = "final"
      quickNetworkRoot.startVpnUp(target)
    }
  }

  // His rule: never ping hosts of a public / campus network. The router probe runs on a home (private) Wi-Fi or a LAN only.
  readonly property bool publicIpInCard: !!quickNetworkRoot.vpnPublicIp && !!quickNetworkRoot.currentWifiSsid
    && quickNetworkRoot.wifiEnabled && !quickNetworkRoot.ethDevice
  readonly property bool publicIpInLan: !!quickNetworkRoot.vpnPublicIp && quickNetworkRoot.wifiCompact
  // A LAN counts only once trusted in the Devices tab (`asahi-net-quality --trusted`: lan.json, iface + router MAC); a
  // campus port never is. Checked on open and on every wired change, never polled.
  // The wired link's facts for the LAN card: speed (sysfs), address, router, MAC. Local reads, with lanKey.
  property var ethFacts: ({})
  Process {
    id: ethFactsProc
    command: ["sh", "-c", "d=$1; echo \"speed=$(cat /sys/class/net/$d/speed 2>/dev/null)\"; "
      + "echo \"ip=$(ip -4 -o addr show dev $d | awk '{ print $4; exit }')\"; "
      + "echo \"gw=$(ip route show default dev $d | awk '{ print $3; exit }')\"; echo \"mac=$(cat /sys/class/net/$d/address)\"",
      "sh", quickNetworkRoot.ethDevice]
    stdout: StdioCollector {
      onStreamFinished: {
        const f = {}
        for (const line of (text || "").split("\n")) { const i = line.indexOf("="); if (i > 0) f[line.slice(0, i)] = line.slice(i + 1) }
        quickNetworkRoot.ethFacts = f
      }
    }
  }
  readonly property var ethFactRows: [
    { label: "IP", v: quickNetworkRoot.ethFacts.ip || "" }, { label: "Gateway", v: quickNetworkRoot.ethFacts.gw || "" },
    { label: "Speed", v: Number(quickNetworkRoot.ethFacts.speed) > 0
      ? (Number(quickNetworkRoot.ethFacts.speed) >= 1000 ? Number(quickNetworkRoot.ethFacts.speed) / 1000 + " Gbit/s" : quickNetworkRoot.ethFacts.speed + " Mbit/s") : "" },
    { label: "MAC", v: quickNetworkRoot.ethFacts.mac || "" }
  ]
  // Wi-Fi off with a wired link: the Wi-Fi card shrinks to its switch, the LAN card is the hero (his pick 2026-12-02).
  readonly property bool wifiCompact: quickNetworkRoot.wifiChecked && !quickNetworkRoot.wifiEnabled && quickNetworkRoot.ethConnected
  property bool lanTrusted: false
  readonly property string lanKey: quickNetworkRoot.live && quickNetworkRoot.ethConnected ? quickNetworkRoot.ethDevice + "|" + quickNetworkRoot.ethConnection : ""
  onLanKeyChanged: { quickNetworkRoot.lanTrusted = false; if (lanKey) { trustProc.running = true; ethFactsProc.running = true } }
  Process {
    id: trustProc
    command: [root.binDir + "/asahi-net-quality", "--trusted"]
    stdout: StdioCollector { onStreamFinished: quickNetworkRoot.lanTrusted = text.trim() === "yes" }
  }
  readonly property bool pingRouter: quickNetworkRoot.ethConnected ? quickNetworkRoot.lanTrusted || !!quickNetworkRoot.lan.trusted
    : quickNetworkRoot.wifiKind === "private"
  readonly property bool live: root.shouldShow && root.quickMode && root.quickPaneKey === "network"
  Timer { interval: 6000; running: quickNetworkRoot.live; repeat: true; triggeredOnStart: true; onTriggered: quickNetworkRoot.scanWifi() }
  Timer { interval: 1500; running: quickNetworkRoot.live; repeat: true; triggeredOnStart: true; onTriggered: quickNetworkRoot.sampleThroughput() }
  Timer { interval: 4000; running: quickNetworkRoot.live; repeat: true; triggeredOnStart: true; onTriggered: { if (!pingProc.running) pingProc.running = true } }

  // ---- M3 building blocks (caelestia look) ----
  readonly property var activeNet: (quickNetworkRoot.wifiNetworks || []).find(function(n) { return n.active }) || null
  readonly property int activeSignal: quickNetworkRoot.activeNet ? quickNetworkRoot.activeNet.signal : 0
  readonly property var signalGlyphs: ["󰤯", "󰤟", "󰤢", "󰤥", "󰤨"]
  function signalGlyph(pct) { return quickNetworkRoot.signalGlyphs[Math.max(0, Math.min(4, Math.ceil(pct / 20) - 1))] }
  // Excellent ≥ 70, Good ≥ 50, Fair ≥ 30, Weak below.
  function signalWord(pct) { return pct >= 70 ? "Excellent" : pct >= 50 ? "Good" : pct >= 30 ? "Fair" : "Weak" }
  function signalColor(pct) {
    return pct >= 70 ? Style.green : pct >= 50 ? Style.yellow : pct >= 30 ? Style.orange : Style.red
  }
  // One labelled line from the asahi-network tooltip ("IP: …"). The key is one of ours.
  function wifiFact(key) {
    const m = (quickNetworkRoot.wifiTooltip || "").match(new RegExp("^" + key + ": (.+)$", "m"))
    return m ? m[1].trim() : ""
  }
  // Fixed model. A fresh array on each tooltip would rebuild the rows and shift the card.
  readonly property var wifiFactRows: [
    { label: "IP", key: "IP" }, { label: "Gateway", key: "Gateway" },
    { label: "Rate", key: "Bitrate" }, { label: "BSSID", key: "BSSID" }
  ]
  readonly property bool wifiHasFacts: quickNetworkRoot.wifiChecked && quickNetworkRoot.wifiFactRows.some(function(row) {
    return quickNetworkRoot.wifiFact(row.key) !== ""
  })
  // Protection, band, channel and dBm on one line under the network name.
  readonly property string wifiPlace: {
    const net = quickNetworkRoot.activeNet
    if (!net) return ""
    const parts = [QuickModels.wifiSecurityLabel(net.sec)]
    if (net.band) parts.push(net.band)
    const ch = quickNetworkRoot.wifiFact("Channel")
    if (ch) parts.push("ch " + ch)
    const dbm = quickNetworkRoot.wifiFact("dBm")
    if (dbm) parts.push(dbm + " dBm")
    return parts.join(" · ")
  }
  readonly property string wifiKind: quickNetworkRoot.activeNet ? QuickModels.wifiPlaceKind(quickNetworkRoot.activeNet.sec) : ""
  // Public orange, sign-in yellow, private `other` (green on the card word, grey / primary elsewhere).
  function placeColor(kind, other) { return kind === "public" ? Style.orange : kind === "signin" ? Style.yellow : other }
  readonly property string wifiKindWord: quickNetworkRoot.activeNet ? QuickModels.wifiPlaceWord(quickNetworkRoot.activeNet.sec) : ""
  readonly property string wifiNote: quickNetworkRoot.activeNet ? QuickModels.wifiPlaceNote(quickNetworkRoot.activeNet.sec) : ""
  // The live tunnel, NM profile or not (the Proton app's WireGuard connection is an "external" one): "ProtonVPN XX#1 · up 3m".
  readonly property bool vpnUp: !!QuickModels.activeNmProfile(quickNetworkRoot.vpnProfiles) || (quickNetworkRoot.vpnExternal || []).length > 0
  readonly property string vpnLine: ((quickNetworkRoot.wifiTooltip || "").match(/^VPN: (.+)$/m) || ["", ""])[1].replace(" (external tunnel)", "")
  // Tunnel facts are read when the pane opens and when the tunnel changes, never polled; hidden pane = nothing runs.
  readonly property string vpnInfoKey: quickNetworkRoot.live && quickNetworkRoot.vpnUp
    ? quickNetworkRoot.vpnSummary + "|" + JSON.stringify(quickNetworkRoot.vpnExternal) : ""
  onVpnInfoKeyChanged: {
    if (vpnInfoKey) vpnInfoProc.running = true
    else vpnInfo = ({})
  }
  // "Kill switch on · All traffic · DNS 10.2.0.1 · MTU 1420"; the kill switch only where such a profile exists (Proton).
  readonly property string vpnFacts: {
    const v = quickNetworkRoot.vpnInfo
    if (!v.up) return ""
    const parts = []
    if (v.killswitch) parts.push("Kill switch " + v.killswitch)
    parts.push(v.routed ? "All traffic" : "Split tunnel")
    if ((v.dns || []).length) parts.push("DNS " + v.dns.slice(0, 2).join(", "))
    if (v.mtu > 0) parts.push("MTU " + v.mtu)
    return parts.join(" · ")
  }
  Process {
    id: vpnInfoProc
    command: [root.binDir + "/asahi-vpn-info"]
    stdout: StdioCollector {
      onStreamFinished: {
        if (!quickNetworkRoot.vpnInfoKey) return  // pane closed meanwhile
        try { quickNetworkRoot.vpnInfo = JSON.parse((text || "").trim() || "{}") } catch (_) {}
      }
    }
  }

  component Card: Rectangle {
    radius: Style.menuRadiusLg
    color: Style.m3container
  }

  component Pill: Menu.MenuPill { fontScale: quickNetworkRoot.root.uiFontScale }
  // Stats chip: `widest` keeps a live number's room, `clickable` for the public IP (copies).
  component Chip: Menu.MenuChip { fontScale: quickNetworkRoot.root.uiFontScale }
  component LinkBtn: Menu.MenuLinkBtn { fontScale: quickNetworkRoot.root.uiFontScale }
  component IconBtn: Menu.MenuIconBtn { fontScale: quickNetworkRoot.root.uiFontScale }

  component CardTitle: Text {
    color: Style.m3onSurface
    font.family: quickNetworkRoot.root.uiSans
    font.pixelSize: quickNetworkRoot.root.fontPx(13)
    font.weight: Font.DemiBold
  }
  component Secondary: Text {
    color: Style.m3onSurfaceVariant
    font.family: quickNetworkRoot.root.uiSans
    font.pixelSize: quickNetworkRoot.root.fontPx(10)
    elide: Text.ElideRight
    textFormat: Text.PlainText  // SSIDs, connection names
  }

  ColumnLayout {
    anchors.fill: parent
    spacing: 12

    // Wi-Fi + LAN cards.
    RowLayout {
      Layout.fillHeight: false
      Layout.fillWidth: true
      spacing: 10
      Card {
        // The join code stays inside this card. Without the clip it paints over the LAN card.
        clip: true
        // Wi-Fi off on a wired link: a narrow card, its switch only; the LAN card is the hero (his pick 2026-12-02).
        Layout.fillWidth: !quickNetworkRoot.wifiCompact
        Layout.fillHeight: true
        Layout.preferredWidth: quickNetworkRoot.wifiCompact ? Math.round(170 * root.uiFontScale) : 3
        implicitHeight: wifiCol.implicitHeight + 24
        ColumnLayout {
          id: wifiCol
          anchors.fill: parent
          anchors.margins: 12
          spacing: 6
          RowLayout {
            Layout.fillHeight: false
            Layout.fillWidth: true
            spacing: 8
            Menu.MenuGlyphTile { glyph: "󰤨"; fontScale: root.uiFontScale; tint: quickNetworkRoot.wifiEnabled ? Style.m3primary : Style.m3onSurfaceVariant }
            CardTitle { text: "Wi-Fi" }
            Secondary {
              text: quickNetworkRoot.wifiChecked
                ? QuickModels.wifiRadioStatus(quickNetworkRoot.wifiEnabled, quickNetworkRoot.currentWifiSsid) : "Checking…"
            }
            Item { Layout.fillWidth: true }
            Menu.MenuSwitch { checked: quickNetworkRoot.wifiEnabled; onToggled: quickNetworkRoot.toggleWifi() }
          }
          RowLayout {
            visible: !quickNetworkRoot.wifiCompact
            Layout.fillHeight: false
            Layout.fillWidth: true
            spacing: 12
            ColumnLayout {
              Layout.fillWidth: true
              spacing: 4
              RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                  Layout.fillWidth: true
                  textFormat: Text.PlainText
                  text: quickNetworkRoot.currentWifiSsid
                    || (!quickNetworkRoot.wifiChecked ? "Checking…" : quickNetworkRoot.wifiMissing ? "No Wi-Fi adapter"
                      : (quickNetworkRoot.wifiEnabled ? "No network" : "—"))
                  color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(15)
                  font.weight: Font.DemiBold; elide: Text.ElideRight
                }
                Text {
                  visible: !!quickNetworkRoot.activeNet
                  text: quickNetworkRoot.signalGlyph(quickNetworkRoot.activeSignal)
                  color: quickNetworkRoot.signalColor(quickNetworkRoot.activeSignal); font.family: root.uiFont; font.pixelSize: root.fontPx(14)
                  Layout.minimumWidth: implicitWidth; Layout.maximumWidth: implicitWidth
                }
                Text {
                  visible: !!quickNetworkRoot.activeNet
                  text: quickNetworkRoot.activeSignal + "% · " + quickNetworkRoot.signalWord(quickNetworkRoot.activeSignal)
                  textFormat: Text.PlainText
                  color: quickNetworkRoot.signalColor(quickNetworkRoot.activeSignal); font.family: root.uiSans; font.pixelSize: root.fontPx(11)
                  font.weight: Font.DemiBold
                  Layout.minimumWidth: implicitWidth; Layout.maximumWidth: implicitWidth
                }
                Text {
                  visible: quickNetworkRoot.wifiKindWord !== ""
                  text: quickNetworkRoot.wifiKindWord
                  textFormat: Text.PlainText
                  color: quickNetworkRoot.placeColor(quickNetworkRoot.wifiKind, Style.green)
                  font.family: root.uiSans; font.pixelSize: root.fontPx(11); font.weight: Font.DemiBold
                  Layout.minimumWidth: implicitWidth; Layout.maximumWidth: implicitWidth
                }
              }
              Menu.MenuMeter {
                visible: !quickNetworkRoot.wifiScanned || quickNetworkRoot.activeSignal > 0   // laid out until the scan lands
                Layout.fillWidth: true
                value: quickNetworkRoot.activeSignal / 100
                fill: quickNetworkRoot.signalColor(quickNetworkRoot.activeSignal)
              }
              Secondary {
                visible: !quickNetworkRoot.wifiScanned || quickNetworkRoot.wifiPlace !== ""
                Layout.fillWidth: true
                text: quickNetworkRoot.wifiPlace || " "
                color: quickNetworkRoot.placeColor(quickNetworkRoot.wifiKind, Style.m3onSurfaceVariant)
              }
              // Until the first tooltip the four rows show blank: the card keeps its height. Two columns while the Wi-Fi
              // card has the row to itself (no LAN card): two lines less, more room for the network list.
              Grid {
                id: factCol
                visible: !quickNetworkRoot.wifiChecked || quickNetworkRoot.wifiHasFacts
                Layout.fillWidth: true
                columns: quickNetworkRoot.ethDevice ? 1 : 2
                columnSpacing: 16
                rowSpacing: 1
                readonly property real cellW: (width - columnSpacing * (columns - 1)) / columns
                Repeater {
                  model: quickNetworkRoot.wifiFactRows
                  delegate: Row {
                    required property var modelData
                    readonly property string fact: quickNetworkRoot.wifiFact(modelData.key)
                    visible: fact !== "" || !quickNetworkRoot.wifiChecked
                    width: factCol.cellW
                    spacing: 10
                    Secondary { text: modelData.label; width: root.fontPx(10) * 5.5 }
                    Secondary {
                      text: quickNetworkRoot.copiedFact === modelData.key ? "Copied" : fact
                      color: quickNetworkRoot.copiedFact === modelData.key ? Style.green : factHover.hovered ? Style.m3primary : Style.m3onSurface
                      font.family: Style.fontData   // addresses read as data
                      width: Math.max(0, factCol.cellW - root.fontPx(10) * 5.5 - 10)
                      HoverHandler { id: factHover; cursorShape: Qt.PointingHandCursor }
                      TapHandler { onTapped: quickNetworkRoot.copyFact(modelData.key, fact) }
                    }
                  }
                }
              }
              Menu.MenuEmptyState {
                visible: quickNetworkRoot.wifiChecked && !!quickNetworkRoot.currentWifiSsid && !quickNetworkRoot.wifiHasFacts
                quiet: true; fontScale: root.uiFontScale
                glyph: "󰋼"
                title: "No connection details"
              }
              Secondary {
                visible: !!quickNetworkRoot.wifiQrError && !quickNetworkRoot.wifiQrPath
                Layout.fillWidth: true; text: quickNetworkRoot.wifiQrError; color: Style.red
              }
              Secondary {
                visible: quickNetworkRoot.netConnectivity === "portal" || quickNetworkRoot.netConnectivity === "limited"
                Layout.fillWidth: true
                text: quickNetworkRoot.netConnectivity === "portal" ? "Sign-in required" : "Limited connectivity"
                color: Style.connectivityColor(quickNetworkRoot.netConnectivity)
              }
            }
            Rectangle {
              visible: !!quickNetworkRoot.wifiQrPath
              Layout.alignment: Qt.AlignTop
              // A raw width reserved no space: it drew over the LAN card.
              Layout.preferredWidth: 112; Layout.minimumWidth: 112; Layout.maximumWidth: 112
              Layout.preferredHeight: 112; Layout.minimumHeight: 112; Layout.maximumHeight: 112
              radius: Style.menuRadiusMd; color: "white"
              Image {
                anchors.fill: parent; anchors.margins: 6; source: quickNetworkRoot.wifiQrPath
                cache: false; smooth: false; fillMode: Image.PreserveAspectFit
              }
            }
          }
          // Full card width, under the code, so opening it does not squeeze or shift these.
          RowLayout {
            visible: !quickNetworkRoot.wifiCompact
            Layout.topMargin: 2
            Layout.fillWidth: true
            Layout.preferredHeight: 32
            spacing: 8
            Pill {
              visible: !!quickNetworkRoot.currentWifiSsid && !!quickNetworkRoot.wifiDevice && quickNetworkRoot.wifiEnabled
              icon: "󰌸"; label: "Disconnect"; fg: Style.red
              onClicked: quickNetworkRoot.disconnectWifi()
            }
            Pill {
              visible: quickNetworkRoot.netConnectivity === "portal"
              icon: ""; label: "Sign into network"; fg: Style.red
              onClicked: Quickshell.execDetached([root.binDir + "/asahi-captive-portal", quickNetworkRoot.portalUrl])
            }
            Pill {
              visible: !!quickNetworkRoot.currentWifiSsid && quickNetworkRoot.wifiEnabled
              icon: "󰐲"; label: quickNetworkRoot.wifiQrPath ? "Hide QR" : "Share QR"
              bg: Style.m3secondaryContainer; selected: !!quickNetworkRoot.wifiQrPath
              onClicked: quickNetworkRoot.toggleWifiQr()
            }
            Pill {
              visible: quickNetworkRoot.wifiEnabled && QuickModels.showBandControl(
                quickNetworkRoot.wifiBand, quickNetworkRoot.heldBands, bandSetProc.running)
              icon: "󰖩"
              label: bandSetProc.running ? "Switching…"
                : (!quickNetworkRoot.wifiBand || quickNetworkRoot.wifiBand === "auto"
                  ? (quickNetworkRoot.activeBand ? "Auto · " + quickNetworkRoot.activeBand : "Band auto")
                  : quickNetworkRoot.wifiBand + " GHz")
              bg: Style.m3secondaryContainer; selected: !!quickNetworkRoot.wifiBand && quickNetworkRoot.wifiBand !== "auto"
              onClicked: quickNetworkRoot.cycleBand()
            }
            Pill {
              visible: !!quickNetworkRoot.currentWifiSsid && quickNetworkRoot.wifiEnabled
              icon: "󰋼"; label: "Details"; bg: Style.m3secondaryContainer
              onClicked: quickNetworkRoot.openDetail(quickNetworkRoot.profileFor({ active: true }), quickNetworkRoot.currentWifiSsid)
            }
            Item { Layout.fillWidth: true }
            // The public address sits here while Wi-Fi is up (the stats strip then fits one line); click copies.
            Chip {
              visible: quickNetworkRoot.publicIpInCard
              icon: "󰩟"; label: quickNetworkRoot.vpnPublicIp
              fontFamily: Style.fontData
              bg: Style.m3tertiaryContainer; clickable: true
              onClicked: quickNetworkRoot.copyPublicIp()
            }
          }
          Item { Layout.fillHeight: true }
        }
      }

      Card {
        visible: !!quickNetworkRoot.ethDevice
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredWidth: 2
        implicitHeight: ethCol.implicitHeight + 24
        ColumnLayout {
          id: ethCol
          anchors.fill: parent
          anchors.margins: 12
          spacing: 6
          RowLayout {
            Layout.fillHeight: false
            Layout.fillWidth: true
            spacing: 8
            Menu.MenuGlyphTile { glyph: "󰈀"; fontScale: root.uiFontScale; tint: quickNetworkRoot.ethConnected ? Style.m3primary : Style.m3onSurfaceVariant }
            CardTitle { text: "LAN" }
            Secondary {
              text: quickNetworkRoot.ethDevice ? quickNetworkRoot.ethState : "No device"
              color: quickNetworkRoot.ethConnected ? Style.green : Style.m3onSurfaceVariant
            }
            Item { Layout.fillWidth: true }
            LinkBtn {
              visible: !!quickNetworkRoot.ethDevice && !quickNetworkRoot.wifiCompact
              active: quickNetworkRoot.ethConnected; onClicked: quickNetworkRoot.toggleEth()
            }
          }
          // Connected: the profile as the name, the adapter under it, then its facts (two columns as the hero)
          // and Disconnect + the public address. Else the adapter and why it is idle.
          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: quickNetworkRoot.ethConnected && quickNetworkRoot.ethConnection ? quickNetworkRoot.ethConnection
              : quickNetworkRoot.ethDevice ? quickNetworkRoot.ethDevice : "No ethernet device"
            color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(15); font.weight: Font.DemiBold; elide: Text.ElideRight
          }
          Secondary {
            Layout.fillWidth: true
            text: quickNetworkRoot.ethConnected ? quickNetworkRoot.ethDevice + (quickNetworkRoot.lanTrusted ? " · trusted" : "")
              : quickNetworkRoot.ethConnection || "No active LAN"
          }
          GridLayout {
            visible: quickNetworkRoot.ethConnected
            Layout.fillWidth: true
            columns: quickNetworkRoot.wifiCompact ? 2 : 1
            columnSpacing: 16
            rowSpacing: 1
            uniformCellWidths: true
            Repeater {
              model: quickNetworkRoot.ethFactRows
              delegate: RowLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: 10
                Secondary { text: modelData.label; Layout.preferredWidth: root.fontPx(10) * 5.5 }
                Secondary {
                  Layout.fillWidth: true
                  text: modelData.v || " "; color: Style.m3onSurface
                  font.family: Style.fontData   // addresses read as data
                }
              }
            }
          }
          // Every other adapter: name, profile, state, its own link button.
          Repeater {
            model: quickNetworkRoot.ethOthers
            delegate: RowLayout {
              required property var modelData
              readonly property bool up: modelData.state === "connected"
              Layout.fillWidth: true
              Layout.topMargin: 2
              spacing: 8
              Text {
                text: "󰈀"; color: up ? Style.m3primary : Style.m3onSurfaceVariant
                font.family: root.uiFont; font.pixelSize: root.fontPx(13)
              }
              Text {
                Layout.fillWidth: !quickNetworkRoot.wifiCompact
                textFormat: Text.PlainText
                text: modelData.connection || modelData.device
                color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(11); font.weight: Font.Medium
                elide: Text.ElideRight; Layout.maximumWidth: quickNetworkRoot.wifiCompact ? ethCol.width * 0.5 : -1
              }
              Secondary {   // adapter + state only while LAN has the row (beside Wi-Fi the name needs the room)
                visible: quickNetworkRoot.wifiCompact
                Layout.fillWidth: true
                text: (modelData.connection ? modelData.device + " · " : "") + modelData.state
                color: up ? Style.green : Style.m3onSurfaceVariant
              }
              LinkBtn { active: parent.up; onClicked: quickNetworkRoot.toggleEth(modelData.device, parent.up) }
            }
          }
          RowLayout {
            visible: quickNetworkRoot.wifiCompact
            Layout.topMargin: 2
            Layout.fillWidth: true
            Layout.preferredHeight: 32
            Pill {
              icon: "󰌸"; label: "Disconnect"; fg: Style.red
              onClicked: quickNetworkRoot.toggleEth()
            }
            Item { Layout.fillWidth: true }
            Chip {
              visible: quickNetworkRoot.publicIpInLan
              icon: "󰩟"; label: quickNetworkRoot.vpnPublicIp
              fontFamily: Style.fontData
              bg: Style.m3tertiaryContainer; clickable: true
              onClicked: quickNetworkRoot.copyPublicIp()
            }
          }
          Item { Layout.fillHeight: true }
        }
      }
    }

    // Stats strip: throughput, latency, loss, public IP. Flow wraps instead of
    // widening the whole column past the pane (a RowLayout's minimum is the chip sum).
    Flow {
      Layout.fillWidth: true
      spacing: 6
      Chip {
        icon: "󰕒"; numeric: true
        label: QuickModels.formatRate(quickNetworkRoot.netTxRate)
        widest: QuickModels.WIDEST_RATE; valueRight: true
      }
      Chip {
        icon: "󰇚"; numeric: true
        label: QuickModels.formatRate(quickNetworkRoot.netRxRate)
        widest: QuickModels.WIDEST_RATE; valueRight: true
      }
      Chip {
        visible: quickNetworkRoot.pingRouter
        icon: "󰑩"; numeric: true; widest: "Router 888 ms"; label: "Router " + quickNetworkRoot.fmtPing(quickNetworkRoot.pingAvg(quickNetworkRoot.routerPings))
      }
      Chip { icon: "󰖟"; numeric: true; widest: "Internet 888 ms"; label: "Internet " + quickNetworkRoot.fmtPing(quickNetworkRoot.pingAvg(quickNetworkRoot.netPings)) }
      Chip {
        readonly property string loss: quickNetworkRoot.pingLoss(quickNetworkRoot.netPings)
        icon: "󰀦"; numeric: true; label: "Loss " + loss
        bg: loss !== "--" && loss !== "0%" ? Qt.alpha(Style.red, 0.22) : Style.m3secondaryContainer
      }
      // Only on a metered link: backups (asahi-timemachine) and the update check wait there.
      Chip {
        visible: quickNetworkRoot.netMetered
        icon: "󰄜"; numeric: true; label: "Metered · " + QuickModels.formatData(quickNetworkRoot.meteredBytes)
        bg: Qt.alpha(Style.orange, 0.22)
      }
      Chip {
        visible: !!quickNetworkRoot.vpnPublicIp && !quickNetworkRoot.publicIpInCard && !quickNetworkRoot.publicIpInLan
        icon: "󰩟"; label: quickNetworkRoot.vpnPublicIp
        fontFamily: Style.fontData
        bg: Style.m3tertiaryContainer; clickable: true
        onClicked: quickNetworkRoot.copyPublicIp()
      }
    }

    // VPN card: one row — status on the left, every runnable profile as a pill on the right (tap = connect / disconnect,
    // active = selected, busy = "Connecting…"), a tunnel the pane did not start (the Proton app's WireGuard) as a green
    // chip. Profile details show in the status slot while a pill is hovered (no height change); a second line only for
    // the live tunnel's facts or a message. Was a header + a row per profile + facts: ~2× the height for the same.
    Card {
      Layout.fillWidth: true
      implicitHeight: vpnCol.implicitHeight + 20
      property var hoverTarget: null
      id: vpnCard
      ColumnLayout {
        id: vpnCol
        anchors.fill: parent
        anchors.margins: 10
        anchors.leftMargin: 12
        spacing: 4
        RowLayout {
          Layout.fillHeight: false
          Layout.fillWidth: true
          spacing: 8
          Menu.MenuGlyphTile { id: vpnTile; glyph: "󰦝"; fontScale: root.uiFontScale; tint: quickNetworkRoot.vpnUp ? Style.m3primary : Style.m3onSurfaceVariant }
          CardTitle { text: "VPN" }
          Secondary {
            readonly property var t: vpnCard.hoverTarget
            Layout.fillWidth: true
            text: t ? (t.active ? "Connected · tap to disconnect" : t.detail + (t.gateway ? "  ·  " + t.gateway : ""))
              : (quickNetworkRoot.vpnTargets || []).length === 0 && (quickNetworkRoot.vpnExternal || []).length === 0
                ? "No VPN profiles (TUHH: run tuhhvpn)"
              : quickNetworkRoot.vpnUp ? (quickNetworkRoot.vpnLine || "Connected") : "Not connected"
            color: !t && quickNetworkRoot.vpnUp ? Style.green : Style.m3onSurfaceVariant
          }
          // Right-to-left so the pills sit at the card's right edge; models reversed to keep their order.
          Flow {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            layoutDirection: Qt.RightToLeft
            spacing: 6
            Repeater {
              model: (quickNetworkRoot.vpnTargets || []).slice().reverse()
              delegate: Pill {
                required property var modelData
                readonly property bool busy: quickNetworkRoot.vpnBusy && !!quickNetworkRoot.vpnPending
                  && quickNetworkRoot.vpnPending.key === modelData.key
                icon: modelData.glyph || "󰯄"
                label: busy ? "Connecting…" : modelData.label
                selected: !!modelData.active
                HoverHandler { onHoveredChanged: vpnCard.hoverTarget = hovered ? modelData : (vpnCard.hoverTarget === modelData ? null : vpnCard.hoverTarget) }
                onClicked: quickNetworkRoot.tapVpn(modelData)
              }
            }
            Repeater {
              model: (quickNetworkRoot.vpnExternal || []).slice().reverse()
              delegate: Chip {
                required property var modelData
                icon: "󰯄"; label: modelData.connection || modelData.device
                bg: Qt.alpha(Style.green, 0.2)
              }
            }
          }
        }
        // The live tunnel's facts (plain text: the resolver list comes from the VPN server), or a status / error.
        Secondary {
          visible: text !== ""
          Layout.fillWidth: true
          Layout.leftMargin: vpnTile.width + 8   // under the title, not the tile
          text: quickNetworkRoot.vpnError || quickNetworkRoot.vpnStatus || (quickNetworkRoot.vpnUp ? quickNetworkRoot.vpnFacts : "")
          color: quickNetworkRoot.vpnError ? Style.red : Style.m3onSurfaceVariant
        }
      }
    }

    // Networks card: count + rescan, scrolling list of known / other networks.
    Card {
      Layout.fillWidth: true
      Layout.fillHeight: true
      ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 6
        RowLayout {
          Layout.fillHeight: false
          Layout.fillWidth: true
          Layout.leftMargin: 2
          spacing: 8
          // Tabs: Wi-Fi networks nearby, the devices on this LAN. A static model: one that read `lan` rebuilt both pills
          // on every snapshot.
          Repeater {
            model: [{ key: "networks", icon: "󰖩", label: "Networks" }, { key: "devices", icon: "󰉹", label: "Devices" }]
            delegate: Pill {
              required property var modelData
              readonly property int count: modelData.key === "devices" ? (quickNetworkRoot.lan.total || 0)
                : (quickNetworkRoot.wifiEnabled ? quickNetworkRoot.otherNetworks.length : 0)
              icon: modelData.icon
              label: modelData.label + (count ? " " + count : "")
              selected: quickNetworkRoot.shownTab === modelData.key
              bg: "transparent"; fg: Style.m3onSurfaceVariant
              onClicked: { quickNetworkRoot.tabPicked = true; quickNetworkRoot.netTab = modelData.key }
            }
          }
          Item { Layout.fillWidth: true }
          // The filter field (the LAN list's search look), in the tab row so the list keeps its height: `/` focuses it, Esc clears it.
          Rectangle {
            visible: quickNetworkRoot.shownTab === "networks" && quickNetworkRoot.wifiEnabled
              && (quickNetworkRoot.wifiSearch || quickNetworkRoot.wifiAll.length > 12 || quickNetworkRoot.wifiQuery !== "")
            Layout.preferredWidth: Math.round(root.fontPx(10) * 17)
            implicitHeight: root.fieldHSm; radius: Style.menuRadiusFull
            color: wifiFilter.activeFocus ? Style.m3containerHigh : Style.m3container
            border.width: wifiFilter.activeFocus ? Style.focusRingWidth : 0; border.color: Style.focusRing
            Text {
              id: wifiFilterGlyph
              anchors.left: parent.left; anchors.leftMargin: 12; anchors.verticalCenter: parent.verticalCenter
              text: "󰍉"; color: wifiFilter.activeFocus ? Style.m3primary : Style.m3onSurfaceVariant
              font.family: root.uiFont; font.pixelSize: root.fontPx(11)
            }
            TextInput {
              id: wifiFilter
              anchors.left: wifiFilterGlyph.right; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom
              anchors.leftMargin: 8; anchors.rightMargin: 12
              color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(10)
              clip: true; verticalAlignment: TextInput.AlignVCenter
              onTextChanged: quickNetworkRoot.wifiQuery = text.trim()
              // Keys the field leaves unhandled would reach the launcher's tiles.
              Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) { quickNetworkRoot.handleEscape(); root.focusLauncherInput(); event.accepted = true }
                else if ([Qt.Key_Up, Qt.Key_Down, Qt.Key_Return, Qt.Key_Enter, Qt.Key_Tab, Qt.Key_Backtab].indexOf(event.key) !== -1)
                  event.accepted = true
              }
              Text {
                anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                text: "Filter " + quickNetworkRoot.wifiAll.length + " networks by name"
                color: Style.m3onSurfaceVariant; font: parent.font
                visible: parent.text === "" && !parent.activeFocus
              }
            }
          }
          Pill {
            visible: quickNetworkRoot.shownTab === "networks" && !quickNetworkRoot.wifiMissing
            icon: quickNetworkRoot.wifiScanning ? "󰔟" : "󰤨"; label: "Rescan networks"
            bg: Style.m3primaryContainer
            onClicked: quickNetworkRoot.rescanWifi()
          }
          // Trust = this network may be pinged (once per opening) and gets NEW badges; untrusted ones never are.
          Pill {
            visible: quickNetworkRoot.shownTab === "devices" && !!quickNetworkRoot.lan.can_trust
            icon: "󰒘"; label: quickNetworkRoot.lan.trusted ? "Trusted" : "Trust"
            selected: !!quickNetworkRoot.lan.trusted; bg: Style.m3secondaryContainer
            onClicked: quickNetworkRoot.lanCmd(quickNetworkRoot.lan.trusted ? "untrust" : "trust")
          }
          Pill {
            visible: quickNetworkRoot.shownTab === "devices" && !!quickNetworkRoot.lan.active
            icon: "󰕰"; label: lanDevices.modeLabel((quickNetworkRoot.lan.view || {}).mode)
            bg: Style.m3secondaryContainer
            onClicked: lanDevices.toggleMode()
          }
          Pill {
            visible: quickNetworkRoot.shownTab === "devices" && !!quickNetworkRoot.lan.active
            icon: quickNetworkRoot.lan.scanning ? "󰔟" : "󰑐"
            // Untrusted networks are never pinged: Refresh only asks for the names again.
            label: quickNetworkRoot.lan.scanning ? "Scanning…" : (quickNetworkRoot.lan.trusted ? "Rescan" : "Refresh")
            bg: Style.m3primaryContainer
            onClicked: quickNetworkRoot.lanCmd("rescan")
          }
        }
        Secondary {
          visible: quickNetworkRoot.shownTab === "devices" && !!quickNetworkRoot.lan.active && !quickNetworkRoot.lan.vpn_blocked
          Layout.fillWidth: true
          wrapMode: Text.Wrap
          elide: Text.ElideNone
          text: quickNetworkRoot.lan.trusted
            ? "Trusted. Checked once when you open this list, and when you press Rescan."
            : "Not scanned. Only devices this computer already sees."
        }
        Secondary {
          visible: quickNetworkRoot.shownTab === "networks" && quickNetworkRoot.wifiNote !== ""
          Layout.fillWidth: true
          wrapMode: Text.Wrap
          elide: Text.ElideNone
          color: quickNetworkRoot.placeColor(quickNetworkRoot.wifiKind, Style.orange)
          text: quickNetworkRoot.wifiNote
        }
        Panes.LanDevices {
          id: lanDevices
          visible: quickNetworkRoot.shownTab === "devices"
          Layout.fillWidth: true
          Layout.fillHeight: true
          root: quickNetworkRoot.root
          lan: quickNetworkRoot.lan
          onCommand: cmd => quickNetworkRoot.lanCmd(cmd)
        }
        Shortcut {
          enabled: quickNetworkRoot.visible && quickNetworkRoot.shownTab === "networks" && !wifiFilter.activeFocus
            && quickNetworkRoot.wifiEnabled && !quickNetworkRoot.showPasswordPrompt
          sequences: ["/"]
          context: Qt.WindowShortcut
          onActivated: { quickNetworkRoot.wifiSearch = true; Qt.callLater(() => wifiFilter.forceActiveFocus()) }
        }
        ListView {
          id: netList
          visible: quickNetworkRoot.shownTab === "networks"
          Layout.fillWidth: true
          Layout.fillHeight: true
          clip: true
          spacing: 2
          boundsBehavior: Flickable.StopAtBounds
          ScrollBar.vertical: Menu.MenuScrollBar { id: netScroll }
          Menu.MenuEdgeFade { parent: netList; surface: Style.m3container; atTop: true; gutter: netScroll.width }
          Menu.MenuEdgeFade { parent: netList; surface: Style.m3container; gutter: netScroll.width }
          model: wifiNetworksModel
          delegate: Column {
            id: netDelegate
            required property var modelData
            // Gutter so the scrollbar never sits on the connect buttons.
            width: netList.width - (netScroll.overflow ? netScroll.implicitWidth + 4 : 0)
            spacing: 2
            // The fold: caption, count and a chevron; a click opens / closes the known networks below it.
            Item {
              visible: !!netDelegate.modelData.header
              width: parent.width; height: knownCap.implicitHeight
              Menu.MenuCaption {
                id: knownCap
                text: "Known networks · " + (netDelegate.modelData.count || 0)
                font.pixelSize: quickNetworkRoot.root.fontPx(8)
                leftPadding: 10; topPadding: 8; bottomPadding: 4
              }
              Text {
                anchors.left: knownCap.right; anchors.leftMargin: 4; anchors.verticalCenter: knownCap.verticalCenter
                anchors.verticalCenterOffset: 2
                text: "󰅂"; rotation: netDelegate.modelData.open ? 90 : 0
                color: Style.m3onSurfaceVariant; font.family: root.uiFont; font.pixelSize: root.fontPx(10)
                Behavior on rotation { enabled: !Style.reduceMotion; NumberAnimation { duration: 150 } }
              }
              MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: quickNetworkRoot.knownOpen = !quickNetworkRoot.knownOpen
              }
            }
            Menu.MenuCaption {
              visible: !netDelegate.modelData.header && !!netDelegate.modelData.section
              text: netDelegate.modelData.section || ""
              font.pixelSize: quickNetworkRoot.root.fontPx(8)
              leftPadding: 10; topPadding: 8; bottomPadding: 4
            }
            Rectangle {
              visible: !netDelegate.modelData.header
              width: parent.width
              height: root.listRowH
              radius: Style.menuRowRadius
              color: netMa.containsMouse ? Style.m3stateHover : "transparent"
              MouseArea {
                id: netMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                // A saved row the scan misses cannot `dev wifi connect`: it opens its sheet.
                onClicked: netDelegate.modelData.saved ? quickNetworkRoot.openDetail(netDelegate.modelData.uuid, netDelegate.modelData.ssid)
                  : quickNetworkRoot.tapNetwork(netDelegate.modelData)
              }
              RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10; anchors.rightMargin: 6
                spacing: 10
                Text {
                  text: quickNetworkRoot.signalGlyph(netDelegate.modelData.signal)
                  color: netDelegate.modelData.signal > 0 ? quickNetworkRoot.signalColor(netDelegate.modelData.signal)
                    : (netDelegate.modelData.active ? Style.m3primary : Style.m3onSurfaceVariant)
                  Layout.preferredWidth: root.listSlot; horizontalAlignment: Text.AlignHCenter
                  font.family: root.uiFont; font.pixelSize: root.fontPx(15)
                }
                Text {
                  opacity: QuickModels.wifiSecurityLabel(netDelegate.modelData.sec) !== "Open" ? 1 : 0   // fixed slot: SSIDs line up
                  text: "󰌾"; color: Style.m3onSurfaceVariant
                  font.family: root.uiFont; font.pixelSize: root.fontPx(11)
                }
                Text {
                  textFormat: Text.PlainText
                  text: netDelegate.modelData.ssid
                  color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(11)
                  font.weight: netDelegate.modelData.active ? Font.Medium : Font.Normal; elide: Text.ElideRight
                  Layout.maximumWidth: netList.width * 0.45
                }
                Secondary {
                  Layout.fillWidth: true
                  text: netDelegate.modelData.saved ? NetDetail.savedRowDetail(netDelegate.modelData.ts, Date.now() / 1000)
                    : QuickModels.wifiRowDetail(netDelegate.modelData, quickNetworkRoot.connectingSsid === netDelegate.modelData.ssid)
                  color: netDelegate.modelData.saved ? Style.m3onSurfaceVariant
                    : quickNetworkRoot.placeColor(QuickModels.wifiPlaceKind(netDelegate.modelData.sec),
                      netDelegate.modelData.active ? Style.m3primary : Style.m3onSurfaceVariant)
                }
                Secondary {   // one right-aligned number column
                  visible: !netDelegate.modelData.saved; text: netDelegate.modelData.signal + "%"
                  Layout.minimumWidth: root.fontPx(28); horizontalAlignment: Text.AlignRight; font.features: Style.fontTabular
                }
                IconBtn {
                  icon: "󰋼"; iconPx: 17   // filled: the outline one read as a blurry speck at row size
                  onClicked: quickNetworkRoot.openDetail(netDelegate.modelData.uuid || quickNetworkRoot.profileFor(netDelegate.modelData),
                    netDelegate.modelData.ssid)
                }
                IconBtn {   // a fixed slot, so the signal column and the buttons line up row to row
                  readonly property bool shown: netDelegate.modelData.known && !netDelegate.modelData.active
                  readonly property bool armed: quickNetworkRoot.forgetArmed === netDelegate.modelData.ssid
                  opacity: shown ? 1 : 0; enabled: shown
                  icon: "󰩺"; hot: Style.red
                  tone: armed ? Style.red : Style.m3onSurfaceVariant
                  bg: armed ? Qt.alpha(Style.red, 0.18) : "transparent"
                  onClicked: quickNetworkRoot.armForget(netDelegate.modelData.ssid, netDelegate.modelData.uuid || "")
                }
                LinkBtn {
                  visible: !netDelegate.modelData.saved
                  active: !!netDelegate.modelData.active
                  busy: quickNetworkRoot.connectingSsid === netDelegate.modelData.ssid
                  onClicked: quickNetworkRoot.tapNetwork(netDelegate.modelData)
                }
              }
            }
          }
          Menu.MenuEmptyState {
            visible: wifiNetworksModel.values.length === 0
            anchors.centerIn: parent
            fontScale: root.uiFontScale
            iconFamily: root.uiFont
            fontFamily: root.uiSans
            readonly property bool scanning: quickNetworkRoot.wifiScanning || !quickNetworkRoot.wifiScanned
            readonly property bool missing: quickNetworkRoot.wifiMissing
            glyph: missing || !quickNetworkRoot.wifiEnabled ? "󰤮" : (scanning ? "󰐷" : "󰤯")
            tint: quickNetworkRoot.wifiEnabled && !missing ? Style.m3primary : Style.m3onSurfaceVariant
            title: missing ? "No Wi-Fi adapter" : !quickNetworkRoot.wifiEnabled ? "Networks hidden"
              : quickNetworkRoot.wifiQuery !== "" ? "No network named “" + quickNetworkRoot.wifiQuery + "”"
              : (scanning ? "Scanning…" : quickNetworkRoot.activeNet ? "No other networks found" : "No networks found")
            detail: missing ? "NetworkManager sees no Wi-Fi device: the driver or its firmware did not load (journalctl -k -g brcmfmac)."
              : !quickNetworkRoot.wifiEnabled ? "Turn on Wi-Fi to see networks nearby." : ""
            actionIcon: !quickNetworkRoot.wifiEnabled ? "󰤨" : "󰑐"
            actionLabel: missing ? "" : !quickNetworkRoot.wifiEnabled ? "Turn on Wi-Fi" : (scanning ? "" : "Rescan")
            onAction: quickNetworkRoot.wifiEnabled ? quickNetworkRoot.rescanWifi() : quickNetworkRoot.toggleWifi()
          }
        }
      }
    }

    // Tools.
    RowLayout {
      Layout.fillHeight: false
      Layout.fillWidth: true
      spacing: 8
      // Equal thirds (preferredWidth 1 each): by text width Speed test was wider and "Testing…" resized all three.
      Pill {
        Layout.fillWidth: true; Layout.preferredWidth: 1; icon: "󰈀"; label: "Editor"
        onClicked: root.execAndClose([root.binDir + "/asahi-launch", "nm-connection-editor"])
      }
      Pill {
        Layout.fillWidth: true; Layout.preferredWidth: 1; icon: "󱘖"; label: "nmtui"
        onClicked: root.execAndClose([root.binDir + "/asahi-launch-or-focus-tui", "nmtui"])
      }
      Pill {
        Layout.fillWidth: true; Layout.preferredWidth: 1
        icon: "󰓅"; label: speedProc.running ? "Testing…" : "Speed test"
        bg: Style.m3secondaryContainer
        onClicked: quickNetworkRoot.runSpeedtest()
      }
    }
    // Speed test: Down / Up dials + ping in place of the result line while a test runs and after it; a failure stays text.
    // The number beside a dial counts with its arc; "…" = that phase still runs (the ignition sweep is the arc only).
    component SpeedNum: Text {
      color: Style.m3onSurface
      font.family: quickNetworkRoot.root.uiSans
      font.pixelSize: quickNetworkRoot.root.fontPx(13)
      font.weight: Font.DemiBold
      font.features: Style.fontTabular
    }
    RowLayout {
      id: speedDials
      visible: speedProc.running || quickNetworkRoot.speedNums.up !== null
      Layout.alignment: Qt.AlignHCenter
      spacing: 24
      Repeater {
        model: [{ key: "down", glyph: "↓", name: "Download" }, { key: "up", glyph: "↑", name: "Upload" }]
        RowLayout {
          id: speedCell
          required property var modelData
          readonly property var mbps: quickNetworkRoot.speedNums[modelData.key]
          spacing: 8
          Menu.MenuHudDial {
            id: speedDial
            Layout.preferredWidth: root.fontPx(40)
            Layout.preferredHeight: root.fontPx(40)
            value: quickNetworkRoot.speedIgnite ? quickNetworkRoot.speedScale : (speedCell.mbps || 0)
            maxValue: quickNetworkRoot.speedScale
            readout: speedCell.modelData.glyph
            fontFamily: root.uiFont
            labelFamily: root.uiSans
          }
          Column {
            Layout.preferredWidth: root.fontPx(84)  // fixed: the centred row must not shift as numbers land
            SpeedNum { text: (speedCell.mbps === null ? "…" : Math.round(speedDial.shown)) + " Mbit/s" }
            Secondary { text: speedCell.mbps === null && speedProc.running ? "Measuring…" : speedCell.modelData.name }
          }
        }
      }
      Column {
        SpeedNum { text: (quickNetworkRoot.speedNums.ping === null ? "…" : quickNetworkRoot.speedNums.ping) + " ms" }
        Secondary { text: "Ping" }
      }
    }
    Secondary {
      visible: !!quickNetworkRoot.speedResult && !speedDials.visible
      Layout.fillWidth: true
      text: quickNetworkRoot.speedResult
      horizontalAlignment: Text.AlignHCenter
    }
  }

  // Detail sheet over the whole pane: the networks card alone is about two rows tall at rest.
  Panes.NetDetailSheet {
    id: detailSheet
    anchors.fill: parent
    z: 10
    root: quickNetworkRoot.root
    pane: quickNetworkRoot
    open: quickNetworkRoot.detailOpen
  }

  // Passphrase dialog (scrim + M3 card); for an OpenConnect login (vpnPrompt) it adds a username row.
  Rectangle {
    id: passDialog
    readonly property bool vpnMode: quickNetworkRoot.vpnPrompt !== null
    anchors.fill: parent
    radius: Style.menuRadiusLg
    color: Style.menuDim
    visible: quickNetworkRoot.showPasswordPrompt
    // Fresh fields for the prompt shown (the VPN user only on a shown VPN login), focus on the first empty one.
    function resetFields() {
      netPassInput.text = ""
      netUserInput.text = visible && vpnMode ? quickNetworkRoot.vpnPromptUser : ""
      quickNetworkRoot.passReveal = false
      if (visible) (vpnMode && netUserInput.text === "" ? netUserInput : netPassInput).forceActiveFocus()
    }
    // Clear the field and hand focus back on hide; otherwise keystrokes go into the invisible input.
    onVisibleChanged: {
      resetFields()
      if (!visible) { quickNetworkRoot.vpnPrompt = null; root.focusLauncherInput() }
    }
    // A VPN login landing on the open Wi-Fi card (a refused login's re-ask, the toast's Reconnect) or the reverse: the
    // typed text belongs to the other prompt (a half-typed Wi-Fi passphrase went to the VPN gateway on Enter).
    onVpnModeChanged: if (visible) resetFields()
    z: 20
    MouseArea { anchors.fill: parent; onClicked: if (netPassInput.text === "") quickNetworkRoot.showPasswordPrompt = false }
    Rectangle {
      anchors.centerIn: parent
      width: Math.min(380, parent.width - 40)
      implicitHeight: passCol.implicitHeight + 40
      radius: Style.menuPaneRadius
      color: Style.m3container
      MouseArea { anchors.fill: parent }
      ColumnLayout {
        id: passCol
        readonly property bool passOk: passDialog.vpnMode ? netUserInput.text.trim() !== "" && netPassInput.text !== ""
          : QuickModels.passphraseOk(quickNetworkRoot.pendingSec, netPassInput.text)
        function submit() {
          if (!passOk) return
          if (passDialog.vpnMode) quickNetworkRoot.submitVpnLogin(netUserInput.text.trim(), netPassInput.text)
          else quickNetworkRoot.doConnect(quickNetworkRoot.pendingSsid, netPassInput.text)
        }
        anchors.fill: parent
        anchors.margins: 20
        spacing: 10
        RowLayout {
          Layout.fillWidth: true
          spacing: 8
          Text { text: "󰌾"; color: Style.m3primary; font.family: root.uiFont; font.pixelSize: root.fontPx(16) }
          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: passDialog.vpnMode ? quickNetworkRoot.vpnPrompt.label : quickNetworkRoot.pendingSsid
            color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(14); font.weight: Font.DemiBold; elide: Text.ElideRight
          }
        }
        Secondary {
          readonly property bool bad: !passDialog.vpnMode && netPassInput.text !== "" && !passCol.passOk
          Layout.fillWidth: true
          text: quickNetworkRoot.passwordError && netPassInput.text === "" ? quickNetworkRoot.passwordError
            : passDialog.vpnMode ? "Sign in to " + (quickNetworkRoot.vpnPrompt.gateway || quickNetworkRoot.vpnPrompt.label)
            : bad ? (QuickModels.wifiSecurityLabel(quickNetworkRoot.pendingSec) === "WEP" ? "WEP key: 5 or 13 characters, or 10 or 26 hex digits"
              : "8–63 characters, or 64 hex digits")
            : "Enter the network passphrase"
          color: quickNetworkRoot.passwordError && netPassInput.text === "" ? Style.red : bad ? Style.orange : Style.m3onSurfaceVariant
        }
        Rectangle {   // username (OpenConnect login only)
          visible: passDialog.vpnMode
          Layout.fillWidth: true
          Layout.preferredHeight: root.fieldH
          radius: Style.menuRadiusFull
          color: Style.m3containerHigh
          border.width: netUserInput.activeFocus ? Style.focusRingWidth : 0
          border.color: Style.focusRing
          Text {
            anchors.fill: netUserInput
            verticalAlignment: Text.AlignVCenter
            visible: netUserInput.text === ""
            text: "Username"
            color: Style.m3onSurfaceVariant; font.family: root.uiSans; font.pixelSize: root.fontPx(12)
          }
          TextInput {
            id: netUserInput
            anchors.fill: parent
            anchors.leftMargin: 16; anchors.rightMargin: 16
            color: Style.m3onSurface
            font.family: root.uiSans
            font.pixelSize: root.fontPx(12)
            verticalAlignment: TextInput.AlignVCenter
            // Same rule as the password field: no key leaves the dialog. Return / Tab go on to the password.
            Keys.onPressed: event => {
              if (event.key === Qt.Key_Escape) { quickNetworkRoot.showPasswordPrompt = false; event.accepted = true }
              else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Tab) {
                netPassInput.forceActiveFocus(); event.accepted = true
              }
              else if (event.key === Qt.Key_Up || event.key === Qt.Key_Down || event.key === Qt.Key_Backtab)
                event.accepted = true
              else if ((event.key === Qt.Key_Left && cursorPosition === 0)
                       || (event.key === Qt.Key_Right && cursorPosition === text.length)) event.accepted = true
            }
          }
        }
        Rectangle {
          Layout.fillWidth: true
          Layout.preferredHeight: root.fieldH
          radius: Style.menuRadiusFull
          color: Style.m3containerHigh
          border.width: netPassInput.activeFocus ? Style.focusRingWidth : 0
          border.color: Style.focusRing
          Text {
            anchors.fill: netPassInput
            verticalAlignment: Text.AlignVCenter
            visible: passDialog.vpnMode && netPassInput.text === ""
            text: "Password"
            color: Style.m3onSurfaceVariant; font.family: root.uiSans; font.pixelSize: root.fontPx(12)
          }
          TextInput {
            id: netPassInput
            anchors.fill: parent
            anchors.leftMargin: 16; anchors.rightMargin: 40
            color: Style.m3onSurface
            font.family: quickNetworkRoot.passReveal ? Style.fontData : root.uiSans
            font.pixelSize: root.fontPx(12)
            echoMode: quickNetworkRoot.passReveal ? TextInput.Normal : TextInput.Password
            verticalAlignment: TextInput.AlignVCenter
            // Keep keys in the dialog: unhandled arrows, Esc and Return would reach the launcher (tile
            // navigation destroys the pane and the typed passphrase).
            Keys.onPressed: event => {
              if (event.key === Qt.Key_Escape) { quickNetworkRoot.showPasswordPrompt = false; event.accepted = true }
              // Not onAccepted: Return would still bubble on.
              else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                passCol.submit()
                event.accepted = true
              }
              else if (event.key === Qt.Key_Backtab && passDialog.vpnMode) { netUserInput.forceActiveFocus(); event.accepted = true }
              // Tab would move focus to the launcher: the rest of the passphrase landed, readable, in its search field.
              else if (event.key === Qt.Key_Up || event.key === Qt.Key_Down || event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)
                event.accepted = true
              else if ((event.key === Qt.Key_Left && cursorPosition === 0)
                       || (event.key === Qt.Key_Right && cursorPosition === text.length)) event.accepted = true
            }
          }
          IconBtn {   // show / hide the typed passphrase
            anchors.right: parent.right; anchors.rightMargin: 4; anchors.verticalCenter: parent.verticalCenter
            implicitWidth: 28; implicitHeight: 28
            icon: quickNetworkRoot.passReveal ? "󰈉" : "󰈈"
            onClicked: { quickNetworkRoot.passReveal = !quickNetworkRoot.passReveal; netPassInput.forceActiveFocus() }
          }
        }
        RowLayout {
          Layout.fillWidth: true
          spacing: 8
          Item { Layout.fillWidth: true }
          Pill { label: "Cancel"; bg: "transparent"; fg: Style.m3onSurfaceVariant; onClicked: quickNetworkRoot.showPasswordPrompt = false }
          Pill {
            icon: "󰌷"; label: "Connect"; bg: Style.m3primary; fg: Style.m3onPrimary
            enabled: passCol.passOk; opacity: enabled ? 1 : 0.4
            onClicked: passCol.submit()
          }
        }
      }
    }
  }
}
