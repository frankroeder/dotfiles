import QtQuick
import Quickshell
import Quickshell.Hyprland
import "../../"
import "BarModel.js" as BarModel
import "components" as BarComponents
import "../../services" as Services

// Bar content (PanelWindow wrapper lives in shell.qml so Variants injects modelData correctly).
Item {
  id: barWindow

  property var barScreen: null
  property var notificationCenter: null
  property bool calendarOpen: false
  property bool launcherOpen: false
  // One bar popup at a time: "", "sys", "rec", "media", "ccu", "tray" or "night". The calendar
  // (shell.qml) and the notification sheet close it, and opening it closes them.
  property string openPanel: ""
  onLauncherOpenChanged: if (launcherOpen) barWindow.openPanel = ""
  onCalendarOpenChanged: { if (calendarOpen) barWindow.openPanel = ""; barWindow.reportPopupSide() }
  onOpenPanelChanged: barWindow.reportPopupSide()
  // Bar popups cover toasts (NotificationCenter.setPopupSide): tell it which half the open one hangs
  // in, from its chip. The tray panel is a layer surface under the toasts: not reported.
  function reportPopupSide() {
    const chip = barWindow.calendarOpen ? clockBlock
      : ({ sys: sysBlock, media: mediaBlock, rec: statusBlock, ccu: ccuBlock, night: statusBlock })[barWindow.openPanel]
    const side = !chip ? "" : chip.mapToItem(barWindow, chip.width / 2, 0).x < barWindow.width / 2 ? "left" : "right"
    if (barWindow.notificationCenter && barWindow.barScreen) barWindow.notificationCenter.setPopupSide(barWindow.barScreen.name, side)
  }
  signal calendarToggle()
  // Chip clicks open their Quick pane (updates chip: PkgManager's Updates tab) through shell.qml in-process,
  // no `qs ipc` client fork per click.
  signal quickRequested(string key)
  function closeHistory() { if (barWindow.notificationCenter) barWindow.notificationCenter.historyVisible = false }
  Connections {
    target: barWindow.notificationCenter
    function onHistoryVisibleChanged() { if (barWindow.notificationCenter.historyVisible) barWindow.openPanel = "" }
  }
  function togglePanel(name) {
    if (barWindow.calendarOpen) barWindow.calendarToggle()
    barWindow.closeHistory()
    barWindow.openPanel = barWindow.openPanel === name ? "" : name
  }
  // macOS menu-bar rule: while one of this bar's popups (or its calendar) is open, resting 120 ms on another popup chip
  // switches to that popup (the open one leaves as usual); nothing opens from rest. The rest keeps a sweep across the bar
  // from flicking through every popup on the way.
  property string hoveredChip: ""
  function chipHovered(name, on) {
    if (on) barWindow.hoveredChip = name
    else if (barWindow.hoveredChip === name) barWindow.hoveredChip = ""
    hoverSwitch.restart()
  }
  Timer {
    id: hoverSwitch
    interval: 120
    onTriggered: {
      const name = barWindow.hoveredChip
      if (name === "" || barWindow.openPanel === "" && !clockBlock.showCalendar) return
      if (name === "calendar") { if (!barWindow.calendarOpen) barWindow.calendarToggle() }
      else if (barWindow.openPanel !== name) barWindow.togglePanel(name)
    }
  }
  // IPC `media panel` / Super+Alt+R (shell.qml signals): only the bar on the focused monitor answers. Media without
  // its chip (no player, or no room) opens the launcher's Media pane instead (Super+Ctrl+M did nothing).
  function requestPanel(name) {
    const mon = Hyprland.focusedMonitor
    if (mon && barWindow.barScreen && mon.name !== barWindow.barScreen.name) return
    if (name === "media" && !mediaBlock.visible) { barWindow.quickRequested("media"); return }
    barWindow.togglePanel(name)
  }

  readonly property string binDir: Quickshell.env("HOME") + "/.dotfiles/asahi/bin"
  readonly property int barSize: Style.barHeight
  readonly property bool appleSiliconHost: Services.BarData.appleSiliconHost
  // The plate is clear. Ink is the sampled light or dark; on a mist it stays the theme text.
  // The first answer snaps, later ones fade with the wallpaper cut.
  property color barForeground: Services.BarInk.ink
  Behavior on barForeground {
    enabled: Services.BarInk.animate
    ColorAnimation { duration: 300; easing.type: Easing.OutCubic }
  }

  readonly property int notchFloor: BarModel.barStripHeight(
    appleSiliconHost, barScreen?.name, barScreen?.width, barScreen?.height, barSize)

  // One screen asks for the ink (the built-in panel when it is there). Spans are the two clusters.
  readonly property bool inkLeader: {
    const screens = Quickshell.screens
    let lead = screens[0]
    for (let i = 0; i < screens.length; i++) {
      if (String(screens[i].name).indexOf("eDP") === 0) { lead = screens[i]; break }
    }
    return !!lead && !!barScreen && lead.name === barScreen.name
  }
  function inkSpanText() {
    const w = width
    if (!(w > 0)) return ""
    const parts = []
    function add(item) {
      if (!item || !item.visible || item.width <= 0) return
      const x = item.mapToItem(barWindow, 0, 0).x
      parts.push([Math.max(0, x / w), Math.min(1, (x + item.width) / w)])
    }
    add(leftSection)
    add(rightSection)
    return BarModel.joinInkSpans(parts)
  }
  Timer {
    id: inkSpans
    interval: 300
    onTriggered: {
      if (!barWindow.inkLeader || !barWindow.barScreen) return
      Services.BarInk.note(barWindow.barScreen, barWindow.notchFloor, barWindow.inkSpanText())
    }
  }
  Component.onCompleted: inkSpans.start()
  onWidthChanged: if (inkSpans) inkSpans.restart()
  onInkLeaderChanged: if (inkSpans) inkSpans.restart()   // the built-in display went off or came back
  // Chips that arrive after the first answer (tray, usage, media) are checked for speckle too.
  Connections { target: leftSection; function onWidthChanged() { inkSpans.restart() } }
  Connections { target: rightSection; function onWidthChanged() { inkSpans.restart() } }

  readonly property int notchSpacerWidth: appleSiliconHost
    ? BarModel.notchSpacerWidth(barScreen?.name, barScreen?.width)
    : 0

  // Distance from either bar edge to the cutout — the wall each cluster stops at.
  readonly property int notchInset: BarModel.notchRegionInset(barContent.width, notchSpacerWidth)

  // The right side always shows the bell, the usage ring, mic + volume, network, Bluetooth, battery and the clock
  // (airplane mode: one plane for network + Bluetooth).
  // Everything else is granted while it fits, most important first: the status chips that say something now (REC,
  // timer, stay awake on, night light), the tray's one icon or its "+N" pill, the idle stay-awake button, the updates
  // box, more tray icons (at most 3), then the optional words — never one past the first that does not fit (the VPN
  // uptime never shows without its name): the usage countdown, the VPN's name, its uptime, the network's name.
  // Beside the notch the room is short and what gets none is hidden whole (it used to be cut at the bell); an external
  // screen has room for all (BarModel.rightGrants). Every width here is what the part costs shown or not, so the
  // answer cannot change the question.
  // The bell is pinned to the cutout's wall on the notched panel (4 px guard), else it leads the row. Never measure
  // the hidden twin: a hidden layout keeps the width it last had (the bell without its count).
  readonly property real bellWidth: notchInset > 0 ? notifNotch.implicitWidth + 4 : notifBlock.implicitWidth + rightSection.spacing
  readonly property real rightBase: bellWidth + ccuBlock.compactWidth + audioGroup.implicitWidth + netBlock.baseWidth
    + (netBlock.airplane ? 0 : btBlock.implicitWidth) + battBlock.implicitWidth + clockBlock.implicitWidth + 4 * rightSection.spacing
  readonly property real rightRoom: (notchInset > 0 ? rightRegion.width : barContent.width - leftSection.width - 48) - rightBase
  readonly property var grants: BarModel.rightGrants(rightRoom, {
    rec: statusBlock.recWidth, share: statusBlock.shareWidth, timer: statusBlock.timerWidth,
    awake: statusBlock.stayAwake ? statusBlock.cupWidth : 0, night: statusBlock.nightWidth,
    cup: statusBlock.stayAwake ? 0 : statusBlock.cupWidth, updates: statusBlock.updatesWidth,
    ccu: ccuBlock.fullWidth - ccuBlock.compactWidth, vpnName: netBlock.vpnNameWidth,
    vpnAge: netBlock.vpnAgeWidth, netName: netBlock.nameWidth
  }, trayBlock.wantedCount, Style.barIconSlot + 2, notchInset > 0, trayBlock.hiddenCount)
  readonly property int trayInline: grants.trayInline
  // Temperature in the CPU / RAM chip only when it fits: with media playing the chip must keep
  // 200 px (its natural width, not the capped one — that would make the answer change the question).
  readonly property real leftSpare: leftRegion.width - wsBlock.implicitWidth - sysBlock.baseWidth
    - (backupBlock.visible ? backupBlock.implicitWidth + leftSection.spacing : 0) - 2 * leftSection.spacing
  readonly property bool showTemp: tempAvg > 0
    && leftSpare - (mediaBlock.hasMedia ? Math.min(mediaBlock.naturalWidth, 200) : 0) >= sysBlock.tempWidth
  readonly property bool ccuCompact: !grants.ccu

  implicitWidth: parent ? parent.width : 0
  implicitHeight: notchFloor

  // Shared with every bar (services/BarData.qml): read here so the chips and panels keep their names.
  readonly property string cpuTooltip: Services.BarData.cpuTooltip
  readonly property string memTooltip: Services.BarData.memTooltip
  readonly property bool updatesAvailable: Services.BarData.updatesAvailable
  readonly property real cpuPerc: Services.BarData.cpuPerc
  readonly property real memPerc: Services.BarData.memPerc
  readonly property real heatpipeW: Services.BarData.heatpipeW
  readonly property real tempAvg: Services.BarData.tempAvg
  readonly property bool tempIsDie: Services.BarData.tempIsDie
  readonly property var cpuCores: Services.BarData.cpuCores
  readonly property var cpuHistory: Services.BarData.cpuHistory
  readonly property var memHistory: Services.BarData.memHistory
  readonly property int wsWindowVersion: Services.BarData.wsWindowVersion
  readonly property var hyprClients: Services.BarData.hyprClients

  function fmt2(n) {
    n = Math.round(n)
    if (n > 99) n = 99
    if (n < 0) n = 0
    return n < 10 ? "0" + n : "" + n
  }

  // SysPanel's per-core list and tooltips fork scripts: only while this bar's panel is open.
  Timer {
    interval: 3000; repeat: true; triggeredOnStart: true
    running: barWindow.openPanel === "sys"
    onTriggered: Services.BarData.refreshDetail()
  }

  function refreshWorkspaceIcons(retries) { Services.BarData.refreshWorkspaceIcons(retries) }

  function activateWorkspace(wsId) {
    // Hyprland 0.56 lua treats `dispatch workspace N` as `hl.dispatch(workspace N)` (syntax error).
    // Quickshell's ws.activate() uses that classic dispatcher, so bar clicks never switch.
    Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.focus({ workspace = " + wsId + " })"])
    refreshWorkspaceIcons(2)
  }

  function cycleWorkspace(next) {
    const step = next ? "e+1" : "e-1"
    Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.focus({ workspace = \"" + step + "\" })"])
    refreshWorkspaceIcons(2)
  }

  function appIconSource(t) {
    const candidates = appCandidates(t)
    if (candidates.length === 0) return ""
    for (let i = 0; i < candidates.length; i++) {
      const name = candidates[i]
      // Papirus-Dark has no grok-bot; grokbot.sh links the AppImage's hicolor pngs into ~/.local/share/icons.
      if (String(name).toLowerCase() === "grok-bot")
        return "file://" + Quickshell.env("HOME") + "/.local/share/icons/hicolor/48x48/apps/grok-bot.png"
      const entry = DesktopEntries.heuristicLookup(name)
      const source = Quickshell.iconPath(entry?.icon || name, true)
      if (source !== "") return source
    }
    return ""
  }

  function appCandidates(t) {
    const values = [
      t.class, t.initialClass, t.title, t.initialTitle, t.appId,
      t.lastIpcObject?.class, t.lastIpcObject?.initialClass,
      t.lastIpcObject?.title, t.lastIpcObject?.initialTitle
    ]
    const candidates = []
    for (let i = 0; i < values.length; i++) {
      const raw = String(values[i] || "").trim()
      if (raw === "") continue
      const lower = raw.toLowerCase()
      candidates.push(raw, lower)
      if (lower.includes(".")) candidates.push(lower.split(".").pop())
      const words = lower.split(/[^a-z0-9]+/).filter(w => w.length > 2)
      for (let j = words.length - 1; j >= 0; j--) candidates.push(words[j])
    }
    return [...new Set(candidates)]
  }

  function appFallbackText(t) {
    const candidates = appCandidates(t)
    return candidates.length > 0 ? candidates[0].charAt(0).toUpperCase() : "?"
  }

  // Chips that appear / vanish in the left cluster (media, backup…) slide their neighbours instead of
  // jumping; the right cluster only fades new chips in (see rightSection) (upstream BarModule: 300 ms OutCubic, fade 180 ms). Off for the first second so the
  // bar does not cascade in on start or reload.
  property bool chipAnim: false
  Timer { interval: 1000; running: true; onTriggered: barWindow.chipAnim = true }
  Transition {
    id: chipMove
    enabled: barWindow.chipAnim
    NumberAnimation { properties: "x"; duration: 300; easing.type: Easing.OutCubic }
    // A chip displaced while it fades in (two appear at once, the workspaces change width) loses its `add`
    // transition: without this it stayed at opacity 0, an empty slot in the row.
    NumberAnimation { property: "opacity"; to: 1; duration: 180; easing.type: Easing.OutCubic }
  }
  Transition {
    id: chipAdd
    enabled: barWindow.chipAnim
    NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 180; easing.type: Easing.OutCubic }
  }

  Item {
    id: barContent
    anchors.fill: parent
    anchors.leftMargin: Style.barEdgeMargin
    anchors.rightMargin: Style.barEdgeMargin

  // The cutout is a hole in the layout, not a spacer between two free-floating rows:
  // each cluster is confined to its own side of it (sketchybar's `bar notch_width`).
  // Nothing can render under the camera — overflow is cut at the wall instead.
  Item {
    id: leftRegion
    anchors.left: parent.left
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    width: barWindow.notchInset > 0 ? barContent.width - barWindow.notchInset : barContent.width
    clip: true

  Row {
    id: leftSection
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    spacing: 6
    move: chipMove
    add: chipAdd

    WorkspacesBlock {
      id: wsBlock
      controller: barWindow
      edgeHover: leftEdge.containsMouse
      anchors.verticalCenter: parent.verticalCenter
      // Icons on every workspace only while the rest of the cluster, each chip in its smallest form, fits beside them.
      maxWidth: leftRegion.width - sysBlock.baseWidth - leftSection.spacing
        - (backupBlock.visible ? backupBlock.implicitWidth + leftSection.spacing : 0)
        - (mediaBlock.hasMedia ? mediaBlock.thumbWidth + leftSection.spacing : 0)
    }

    // One CPU + RAM chip: click opens SysPanel, right-click btop.
    BarComponents.SysChip {
      id: sysBlock
      barHost: barWindow
      onPressed: function(button) {
        if (button === Qt.RightButton) Quickshell.execDetached([barWindow.binDir + "/asahi-sysmon"])
        else barWindow.togglePanel("sys")
      }
    }

    // Backup progress / failure; hidden (and out of the Row) otherwise.
    BarComponents.BackupChip { id: backupBlock; barHost: barWindow }

    BarComponents.MediaPlayer {
      id: mediaBlock
      barHost: barWindow
      panelOpen: barWindow.openPanel === "media"
      onToggled: barWindow.togglePanel("media")
      // What is left of the cluster: the chip shrinks to its thumb and hides when even that would be cut.
      maxChipWidth: leftRegion.width - wsBlock.implicitWidth - sysBlock.implicitWidth
        - (backupBlock.visible ? backupBlock.implicitWidth + leftSection.spacing : 0)
        - 2 * leftSection.spacing
    }
  }
  }

  Item {
    id: rightRegion
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    width: barWindow.notchInset > 0 ? barContent.width - barWindow.notchInset : barContent.width
    clip: true

  // Bell right of the notch: pinned to the cutout's wall on the notched panel; elsewhere it leads
  // the right cluster. The clock stays rightmost; the left belongs to the media chip.
  BarComponents.Notifications {
    id: notifNotch
    visible: barWindow.notchInset > 0 && barWindow.notificationCenter !== null
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    notificationCenter: barWindow.notificationCenter
  }

  // No containers: groups (status · usage · mic + volume · Wi-Fi + Bluetooth + battery · clock) read through spacing,
  // 6 px between them, none inside (each chip keeps its 3 px pad).
  // Guard: whatever still does not fit is cut at the bell's edge instead of drawing over it.
  Item {
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    width: notifNotch.visible ? parent.width - notifNotch.width - 4 : parent.width
    clip: true

  Row {
    id: rightSection
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    spacing: 6
    // No `move` here: the Row is anchored right, so it shifts at once while `move` animated the
    // children from their old in-row x — everything right of a new chip (REC) jumped and slid back.
    add: chipAdd

    BarComponents.Notifications {
      id: notifBlock
      visible: barWindow.notchInset === 0 && barWindow.notificationCenter !== null
      notificationCenter: barWindow.notificationCenter
    }

    Row {
      spacing: 0
      BarComponents.SystemTray {
        id: trayBlock
        maxInline: barWindow.trayInline
        shown: !!barWindow.grants.tray
        barHeight: barWindow.notchFloor
        trayScreen: barWindow.barScreen
        barHost: barWindow
      }
      BarComponents.StatusIndicators {
        id: statusBlock
        updatesAvailable: barWindow.updatesAvailable
        barHost: barWindow
        showRec: !!barWindow.grants.rec
        showShare: !!barWindow.grants.share
        showTimer: !!barWindow.grants.timer
        showCup: !!(stayAwake ? barWindow.grants.awake : barWindow.grants.cup)
        showNight: !!barWindow.grants.night
        showUpdates: !!barWindow.grants.updates
      }
    }

    BarComponents.Ccu {
      id: ccuBlock
      barHost: barWindow
      compact: barWindow.ccuCompact
    }

    Row {
      id: audioGroup
      spacing: 0
      BarComponents.AudioChip { id: micBlock; input: true; barHost: barWindow }
      BarComponents.AudioChip { id: volBlock; barHost: barWindow }
    }
    Row {
      spacing: 0
      BarComponents.Network {
        id: netBlock
        barHost: barWindow
        showVpnName: !!barWindow.grants.vpnName
        showVpnAge: !!barWindow.grants.vpnAge
        showName: !!barWindow.grants.netName
      }
      BarComponents.Bluetooth { id: btBlock; barHost: barWindow; visible: !netBlock.airplane }   // the plane stands in
      BarComponents.Battery { id: battBlock; barHost: barWindow }
    }
    BarComponents.Clock {
      id: clockBlock
      barHost: barWindow
      calendarOpen: barWindow.calendarOpen
      edgeHover: rightEdge.containsMouse
      edgeDown: rightEdge.pressed
      onCalendarToggle: barWindow.calendarToggle()
    }
  }
  }
  }
  }

  // Camera housing: black only across the cutout. The rest of the plate is the painting.
  Rectangle {
    visible: barWindow.notchSpacerWidth > 0
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    width: barWindow.notchSpacerWidth
    radius: Math.floor(height / 2)
    color: "black"
    z: 2
  }

  // Fitts: the edge margins belong to the outermost chips, so a pointer thrown into a top corner still clicks
  // (nothing visible moves; the chip lights as if hovered). Left = the first workspace pill, right = the clock.
  MouseArea {
    id: leftEdge
    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
    width: Style.barEdgeMargin
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: if (wsBlock.visibleWorkspaces.length > 0) wsBlock.pick(wsBlock.visibleWorkspaces[0])
    onWheel: wheel => wsBlock.wheelStep(wheel)
  }
  MouseArea {
    id: rightEdge
    anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
    width: Style.barEdgeMargin
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: barWindow.calendarToggle()
  }

  BarComponents.SysPanel {
    barHost: barWindow
    panelOpen: barWindow.openPanel === "sys"
    anchor.item: sysBlock
  }

  BarComponents.MediaPanel {
    barHost: barWindow
    panelOpen: barWindow.openPanel === "media"
    anchor.item: mediaBlock
  }

  BarComponents.RecordPanel {
    barHost: barWindow
    panelOpen: barWindow.openPanel === "rec"
    anchor.item: statusBlock
  }
  BarComponents.NightLightPanel {
    barHost: barWindow
    panelOpen: barWindow.openPanel === "night" && statusBlock.nightLightOn
    temperature: statusBlock.nightTemp
    anchor.item: statusBlock.nightChip
  }
}
