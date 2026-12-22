import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../menu" as Menu
import "../../../"

// Time Machine pane: restic backups on the USB drive or the SFTP host (asahi-timemachine).
// Status + "Back up now", snapshot list, browse a snapshot and restore into ~/Restored.
// `root` is the LauncherWindow (fontPx, uiFont/uiSans, launcherGeom, binDir, prettyBytes, ...).
Item {
  property var root
  id: tmRoot
  anchors.fill: parent

  readonly property string helper: root.binDir + "/asahi-timemachine"
  property var status: root.tmStatus   // the state file the launcher read on open, until `status` answers
  property var snapshots: []
  property var liveOv: null
  // Live `overview` once it answers, else the copy cached in the state file (shown at once).
  readonly property var ov: liveOv || status.overview || ({})
  readonly property var legacy: (ov.legacy || []).map(function(n) { return n.replace("fedora-home-backup-", "") }).sort().reverse()
  readonly property string destName: ov.where || (status.dest ? (status.dest.drive ? status.dest.label + " (USB)" : status.dest.host) : "")
  // Snapshot list rows: restic snapshots, then the old rsync ones (not browsable here).
  readonly property var rows: snapshots.concat(legacy.map(function(d) { return { legacy: true, id: "rsync-" + d, time: d + "T12:00:00" } }))
  property string snapError: ""
  property string snapsState: "loading"   // loading | ok | error
  property var selected: null              // snapshot object
  property string browsePath: ""
  property var entries: []
  property bool browsing: false
  property bool browseFailed: false
  property bool browseMissing: false       // folder not in this snapshot (ls exit 4)
  // Listings per "snap|path": going back or re-picking a snapshot is instant (each ls re-reads the repo).
  property var lsCache: ({})
  property string lsKey: ""                // folder shown
  property string lsRunKey: ""             // folder the running ls lists
  property string restoreMsg: ""
  property bool restoreFailed: false
  property bool restoreDone: false
  readonly property string home: Quickshell.env("HOME")

  function ago(iso) {
    if (!iso) return "never"
    const s = Math.max(0, (Date.now() - new Date(iso).getTime()) / 1000)
    if (s < 90) return "just now"
    if (s < 5400) return Math.round(s / 60) + " min ago"
    if (s < 129600) return Math.round(s / 3600) + " h ago"
    if (s < 86400 * 60) return Math.round(s / 86400) + " days ago"
    if (s < 86400 * 730) return Math.round(s / (86400 * 30.4)) + " months ago"
    return Math.round(s / (86400 * 365)) + " years ago"
  }
  function due(iso) {
    if (!iso) return "now"
    const s = (new Date(iso).getTime() - Date.now()) / 1000
    if (s <= 0) return "now"
    if (s < 5400) return "in " + Math.round(s / 60) + " min"
    if (s < 129600) return "in " + Math.round(s / 3600) + " h"
    return "in " + Math.round(s / 86400) + " days"
  }
  function dur(sec) {
    const s = Math.max(0, Math.round(sec || 0))
    return s >= 3600 ? Math.floor(s / 3600) + "h " + Math.round(s % 3600 / 60) + "m" : Math.max(1, Math.round(s / 60)) + " min"
  }
  // Last 30 days, oldest first: snapshot count per day for the timeline strip. Local midnights by
  // date (`today - i * 86400000` landed a day early across the spring DST switch).
  readonly property var days: {
    const out = []
    const today = new Date()
    for (let i = 29; i >= 0; i--) out.push({ t: new Date(today.getFullYear(), today.getMonth(), today.getDate() - i).getTime(), n: 0, l: 0 })
    for (const s of rows) {
      const d = new Date(s.time); d.setHours(0, 0, 0, 0)
      const i = Math.round((d.getTime() - out[0].t) / 86400000)
      if (i >= 0 && i < 30) { if (s.legacy) out[i].l++; else out[i].n++ }
    }
    return out
  }
  function tilde(p) { return p.indexOf(home) === 0 ? "~" + p.slice(home.length) : p }

  function listSnapshots() {
    if (snapProc.running) return
    snapsState = "loading"
    snapProc.running = true
  }
  // Thunar › "Browse backups of this" (launcher backupAt): start in that folder, once.
  function startPath() {
    const p = root.backupStartPath
    root.backupStartPath = ""
    return p || home
  }
  Connections {
    target: root
    // Only a shown pane takes it: a closed one kept alive is rebuilt by the open and the new one found it used up.
    function onBackupStartPathChanged() { if (root.backupStartPath && tmRoot.selected && root.shouldShow) tmRoot.browse(tmRoot.startPath()) }
  }
  function useSnapshots(list) {
    snapshots = list
    if (!selected && list.length > 0) {
      selected = list[0]
      browse(startPath())
    }
  }
  function browse(path) {
    if (!selected) return
    browsePath = path
    browseFailed = false
    browseMissing = false
    lsKey = selected.id + "|" + path
    if (lsCache[lsKey]) {
      entries = lsCache[lsKey]
      browsing = false
      return
    }
    browsing = true
    entries = []
    // One listing at a time: a killed run's empty output and exit code landed on the new folder.
    // lsProc's onExited lists the folder shown by then.
    if (lsProc.running) return
    lsRunKey = lsKey
    lsProc.command = [helper, "ls", selected.id, path]
    lsProc.running = true
  }
  // Launcher Esc hook (true = handled): out of a snapshot folder back to its top before the pane closes.
  function handleEscape() {
    if (!selected || browsePath === "" || browsePath === home) return false
    browse(home)
    return true
  }
  function restore(path) {
    if (restoreProc.running || !selected) return
    restoreFailed = false
    restoreDone = false
    restoreMsg = "Restoring " + tilde(path) + "…"
    // Transient unit: closing the launcher must not kill a half-done restore.
    restoreProc.command = ["systemd-run", "--user", "--wait", "--quiet", "--collect",
      helper, "restore", selected.id, path]
    restoreProc.running = true
  }

  Process {
    id: statusProc
    command: [tmRoot.helper, "status"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const raw = String(text || "").trim()
          if (!raw) return
          // Re-read snapshots once forget/prune let go of the repo, not right after the backup.
          const was = !!(tmRoot.status.running || tmRoot.status.cleaning)
          tmRoot.status = JSON.parse(raw)
          if (was && !tmRoot.status.running && !tmRoot.status.cleaning) tmRoot.listSnapshots()
          const cached = (tmRoot.status.overview || {}).snapshots
          if (tmRoot.snapshots.length === 0 && cached) tmRoot.useSnapshots(cached)
        } catch (e) {}
      }
    }
  }
  Timer {
    interval: 2000
    running: root.shouldShow
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!statusProc.running) statusProc.running = true
  }
  Process {
    id: snapProc
    command: [tmRoot.helper, "overview"]
    stdout: StdioCollector {
      onStreamFinished: {
        const raw = String(text || "").trim()
        // Offline: no output (onExited flags the error); keep the overview cached in the state file.
        if (!raw) return
        try {
          tmRoot.liveOv = JSON.parse(raw)
          tmRoot.useSnapshots(tmRoot.liveOv.snapshots || [])
          tmRoot.snapsState = "ok"
        } catch (e) { tmRoot.snapsState = "error" }
      }
    }
    stderr: StdioCollector { onStreamFinished: tmRoot.snapError = String(text || "").trim().split("\n").pop() }
    onExited: function(code) { if (code !== 0) tmRoot.snapsState = "error" }
  }
  Process {
    id: lsProc
    stdout: StdioCollector {
      // Empty stdout = failed / missing folder (onExited tells which). Only a listing for the
      // folder still shown lands on screen; a finished one is cached either way.
      onStreamFinished: {
        let list = null
        try { list = JSON.parse(String(text || "").trim()) } catch (e) {}
        if (list) tmRoot.lsCache[tmRoot.lsRunKey] = list
        if (tmRoot.lsRunKey !== tmRoot.lsKey) return
        tmRoot.entries = list || []
        tmRoot.browsing = false
      }
    }
    onExited: function(code) {
      // Another folder was picked meanwhile: list that one now.
      if (tmRoot.lsRunKey !== tmRoot.lsKey) { Qt.callLater(tmRoot.browse, tmRoot.browsePath); return }
      tmRoot.browseMissing = code === 4
      tmRoot.browseFailed = code !== 0 && code !== 4
      tmRoot.browsing = false
    }
  }
  Process {
    id: restoreProc
    // The helper records the real target (it never reuses a folder) as last_restore in the state file.
    onExited: function(code) {
      tmRoot.restoreFailed = code !== 0
      tmRoot.restoreDone = code === 0
      tmRoot.restoreMsg = code === 0 ? "Restored" : "Restore failed (exit " + code + ")"
      if (!statusProc.running) statusProc.running = true
    }
  }
  Component.onCompleted: {
    root.paneSeed("backup", tmRoot)
    if (tmRoot.ov.snapshots) tmRoot.useSnapshots(tmRoot.ov.snapshots)   // the last list at once; `overview` refreshes it
    listSnapshots()
  }
  Component.onDestruction: root.paneKeep("backup", tmRoot, ["status", "liveOv"])

  readonly property string tmState: status.running ? "running" : (status.state || (status.ready ? "idle" : "setup"))
  readonly property color stateColor: tmState === "failed" ? Style.red
    : tmState === "offline" || tmState === "interrupted" || tmState === "metered" || status.overdue ? Style.orange : Style.m3secondary

  // ---- M3 building blocks (same look as StoragePane) ----
  component Pill: Menu.MenuPill { fontScale: tmRoot.root.uiFontScale }
  component CardTitle: Text {
    color: Style.m3onSurface
    font.family: tmRoot.root.uiSans
    font.pixelSize: tmRoot.root.fontPx(13)
    font.weight: Font.DemiBold
  }
  component Secondary: Text {
    color: Style.m3onSurfaceVariant
    font.family: tmRoot.root.uiSans
    font.pixelSize: tmRoot.root.fontPx(10)
    elide: Text.ElideRight
  }

  ColumnLayout {
    anchors.fill: parent
    spacing: 12

    // Hero: progress ring, last backup, Back up now.
    Rectangle {
      Layout.fillWidth: true
      Layout.preferredHeight: Math.round(root.launcherGeom.rowHTall * 3.2)
      radius: Style.menuPaneRadius
      color: Style.m3container
      RowLayout {
        anchors.fill: parent
        anchors.margins: Style.menuHeroPad
        spacing: Style.menuHeroGap
        Menu.MenuHudDial {
          Layout.fillHeight: true
          Layout.preferredWidth: height
          // Between runs: the backup's age in the centre, the arc drains from full (just backed up) to empty (due);
          // it read "0 %" for any state but "ok". A run shows its progress.
          readonly property real ageH: tmRoot.status.last_success ? (Date.now() - new Date(tmRoot.status.last_success).getTime()) / 3600000 : -1
          value: tmRoot.status.running ? Math.round((tmRoot.status.percent || 0) * 100)
            : ageH < 0 ? 0 : Math.max(0, 100 * (1 - ageH / (tmRoot.status.min_age_h || 72)))
          readout: tmRoot.status.running || ageH < 0 ? Math.round(shown) + "%" : ageH < 48 ? Math.round(ageH) + " h" : Math.round(ageH / 24) + " d"
          accent: tmRoot.stateColor
          label: tmRoot.status.running ? "Backing up" : ageH < 0 ? tmRoot.tmState : "since backup"
          icon: "󰁯"
          fontFamily: root.uiFont
          labelFamily: root.uiSans
        }
        ColumnLayout {
          Layout.fillWidth: true
          spacing: 4
          Text {
            text: "Time Machine"
            color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(17); font.weight: Font.DemiBold
            font.variableAxes: Style.opsz(root.fontPx(17))
          }
          Text {
            Layout.fillWidth: true
            text: tmRoot.tmState === "setup" ? "Not set up — run asahi-timemachine init"
              // The ring beside it has the percent / the age.
              : tmRoot.status.running ? (tmRoot.status.eta !== null && tmRoot.status.eta !== undefined
                ? "About " + tmRoot.dur(tmRoot.status.eta) + " left" : "Scanning…")
              : tmRoot.status.last_success ? "Last backup " + Qt.formatDateTime(new Date(tmRoot.status.last_success), "ddd d MMM · HH:mm")
              : tmRoot.legacy.length ? "No restic backup yet · rsync " + tmRoot.legacy[0] : "No backup yet"
            color: Style.m3secondary; font.family: root.uiSans; font.pixelSize: root.fontPx(13); font.weight: Font.Medium; elide: Text.ElideRight
          }
          Secondary {
            Layout.fillWidth: true
            text: tmRoot.status.running
              ? root.prettyBytes(tmRoot.status.bytes_done || 0) + " / " + root.prettyBytes(tmRoot.status.bytes_total || 0)
                + " → " + tmRoot.destName
              : tmRoot.status.cleaning ? "Snapshot saved · thinning out old ones…"
              : tmRoot.tmState === "interrupted" ? "Interrupted (stopped, lid closed or network lost) — retries within the hour"
              : tmRoot.tmState === "offline" ? (tmRoot.status.overdue ? "Overdue" : "Waiting") + ": connect "
                + (tmRoot.status.dest ? tmRoot.status.dest.label : "the drive")
                + (tmRoot.status.dest && !tmRoot.status.dest.host ? "" : " or reach " + (tmRoot.status.dest ? tmRoot.status.dest.host : "the host"))
                + " — retries hourly"
              : tmRoot.tmState === "metered" ? "Waiting: metered network (phone hotspot) — no backup over it"
              : tmRoot.status.last_run && tmRoot.status.last_run.data_added !== undefined
                ? "Last run added " + root.prettyBytes(tmRoot.status.last_run.data_added)
                  + " in " + tmRoot.dur(tmRoot.status.last_run.total_duration)
                  + " · " + (tmRoot.status.last_run.files_new || 0) + " new, " + (tmRoot.status.last_run.files_changed || 0) + " changed files"
                : "restic · encrypted · deduplicated"
            color: tmRoot.tmState === "offline" && tmRoot.status.overdue ? Style.orange : Style.m3onSurfaceVariant
            font.pixelSize: root.fontPx(11)
          }
          Secondary {
            Layout.fillWidth: true
            visible: text !== ""
            text: tmRoot.status.running
              ? "Started " + Qt.formatDateTime(new Date(tmRoot.status.started), "HH:mm") + " (" + tmRoot.ago(tmRoot.status.started) + ")"
                + (tmRoot.status.files_done ? " · " + tmRoot.status.files_done + " / " + (tmRoot.status.files_total || "?") + " files" : "")
              : tmRoot.tmState === "ok" ? "Encrypted with the password in ~/.config/asahi-timemachine — keep a copy elsewhere"
              : ""
            font.pixelSize: root.fontPx(10)
          }
          // Most urgent problem only: failed run, damaged repo, overdue, schedule off, unreadable files.
          Text {
            readonly property bool bad: tmRoot.tmState === "failed" || !!tmRoot.status.check_error
            readonly property var lr: tmRoot.status.last_run || {}
            visible: text !== ""
            Layout.fillWidth: true
            text: tmRoot.tmState === "failed" && tmRoot.status.error ? tmRoot.status.error
              : tmRoot.status.check_error ? "Integrity check failed: " + tmRoot.status.check_error
              : tmRoot.status.overdue && tmRoot.tmState !== "offline" ? "Overdue — Back up now starts one"   // offline: the line above says it
              : tmRoot.status.timer && tmRoot.status.timer !== "active" ? "Hourly schedule is " + tmRoot.status.timer + " — asahi-timemachine init"
              : lr.unreadable ? lr.unreadable + " files could not be read last run — asahi-timemachine log"
              : ""
            textFormat: Text.PlainText
            color: bad ? Style.red : Style.orange; font.family: root.uiSans; font.pixelSize: root.fontPx(10); elide: Text.ElideRight
          }
          Item { Layout.fillHeight: true }
          RowLayout {
            Layout.topMargin: 6
            spacing: 8
            Pill {
              icon: tmRoot.status.running ? "󰓛" : "󰁯"
              label: tmRoot.status.running ? "Stop" : "Back up now"
              bg: Style.m3primaryContainer; fg: Style.m3primary
              onClicked: {
                if (tmRoot.status.running) Quickshell.execDetached([tmRoot.helper, "stop"])
                else if (tmRoot.tmState !== "setup" && !tmRoot.status.cleaning) Quickshell.execDetached([tmRoot.helper, "start"])
              }
            }
            Pill {
              icon: "󰉋"; label: "Restored"
              onClicked: Quickshell.execDetached([root.binDir + "/asahi-launch", "xdg-open", tmRoot.home + "/Restored"])
            }
            Pill { icon: "󰑐"; label: "Refresh"; onClicked: tmRoot.listSnapshots() }
          }
        }
      }
    }

    // Overview: stat tiles, then drive space + retention, then a 30-day strip (old rsync snapshots too).
    RowLayout {
      Layout.fillWidth: true
      Layout.fillHeight: false   // explicit: a layout inherits fillHeight from its tiles
      spacing: 12
      Repeater {
        model: [
          { icon: "󰃰", label: "Next backup",
            value: tmRoot.status.running ? "running now"
              : tmRoot.tmState === "offline" && tmRoot.due(tmRoot.status.next_due) === "now" ? "once connected" : tmRoot.due(tmRoot.status.next_due),
            sub: "every " + Math.round((tmRoot.status.min_age_h || 72) / 24) + " days" },
          { icon: "󰆼", label: "Snapshots",
            value: tmRoot.snapshots.length + " restic",
            sub: tmRoot.legacy.length ? "+" + tmRoot.legacy.length + " rsync · last " + Qt.formatDate(new Date(tmRoot.legacy[0] + "T12:00:00"), "d MMM")
              : tmRoot.snapshots.length ? "since " + Qt.formatDate(new Date(tmRoot.snapshots[tmRoot.snapshots.length - 1].time), "d MMM") : "" },
          { icon: tmRoot.ov.target === "local" || (tmRoot.status.dest && tmRoot.status.dest.drive) ? "󰕓" : "󰒍", label: "Destination",
            value: tmRoot.destName || "—",
            sub: tmRoot.tmState === "offline" ? "not reachable"
              : tmRoot.status.dest && tmRoot.status.dest.drive ? "connected"
              : "SFTP · " + (tmRoot.status.dest ? tmRoot.status.dest.label : "") }
        ]
        delegate: Rectangle {
          required property var modelData
          Layout.fillWidth: true
          Layout.preferredWidth: 1
          // One height for the row, text from the top: a tile without a sub line was shorter and sat centred.
          Layout.fillHeight: true
          implicitHeight: tileCol.implicitHeight + 20
          radius: Style.menuRadiusLg
          color: Style.m3container
          RowLayout {
            anchors.fill: parent
            anchors.margins: 10; anchors.leftMargin: 12; anchors.rightMargin: 12
            spacing: 10
            Text {
              Layout.alignment: Qt.AlignTop; Layout.topMargin: root.fontPx(7)
              text: modelData.icon; color: Style.m3secondary; font.family: root.uiFont; font.pixelSize: root.fontPx(16)
            }
            ColumnLayout {
              id: tileCol
              Layout.fillWidth: true
              Layout.alignment: Qt.AlignTop
              spacing: 1
              Secondary { text: modelData.label; font.pixelSize: root.fontPx(9) }
              Text {
                Layout.fillWidth: true
                text: modelData.value
                color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(12); font.weight: Font.DemiBold
                elide: Text.ElideRight
              }
              Secondary { Layout.fillWidth: true; visible: text !== ""; text: modelData.sub; font.pixelSize: root.fontPx(8) }
            }
          }
        }
      }
    }
    Rectangle {
      Layout.fillWidth: true
      implicitHeight: overviewCol.implicitHeight + 24
      radius: Style.menuRadiusLg
      color: Style.m3container
      ColumnLayout {
        id: overviewCol
        anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: 12; anchors.rightMargin: 12
        spacing: 8
        // Drive space on the backup disk (restic repo + old rsync snapshots share it).
        RowLayout {
          Layout.fillWidth: true
          spacing: 10
          Text { text: "󰋊"; color: Style.m3tertiary; font.family: root.uiFont; font.pixelSize: root.fontPx(14) }
          Text {
            text: (tmRoot.ov.disk ? root.prettyBytes(tmRoot.ov.disk.avail) + " free of " + root.prettyBytes(tmRoot.ov.disk.size) : "Drive space unknown")
              + (tmRoot.status.repo ? " · backups " + root.prettyBytes(tmRoot.status.repo.size) : "")
            color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(11); font.weight: Font.Medium
          }
          Menu.MenuMeter {
            Layout.fillWidth: true
            value: tmRoot.ov.disk && tmRoot.ov.disk.size > 0 ? tmRoot.ov.disk.used / tmRoot.ov.disk.size : 0
            fill: Style.m3tertiary
          }
        }
        // Own line: beside the drive text it squeezed the meter to a few px on the laptop.
        Secondary {
          Layout.fillWidth: true
          text: "keep 7 daily · 4 weekly · 12 monthly · 3 yearly · "
            + (tmRoot.status.last_check ? "verified " + tmRoot.ago(tmRoot.status.last_check) : "not verified yet")
          font.pixelSize: root.fontPx(9)
        }
        Row {
          Layout.fillWidth: true
          spacing: 3
          Repeater {
            model: tmRoot.days
            delegate: Rectangle {
              required property var modelData
              required property int index
              width: (overviewCol.width - 29 * 3) / 30
              height: 14
              radius: 3
              color: modelData.n > 0 ? Style.m3primary : modelData.l > 0 ? Style.m3tertiary : Style.m3containerHigh
              border.width: index === 29 ? 1 : 0
              border.color: Style.m3onSurfaceVariant
            }
          }
        }
        RowLayout {
          Layout.fillWidth: true
          spacing: 6
          Secondary { text: Qt.formatDate(new Date(tmRoot.days[0].t), "d MMM"); font.pixelSize: root.fontPx(8) }
          Item { Layout.fillWidth: true }
          Rectangle { implicitWidth: 8; implicitHeight: 8; radius: 2; color: Style.m3primary }
          Secondary { text: "restic"; font.pixelSize: root.fontPx(8) }
          Rectangle { visible: rsyncKey.visible; implicitWidth: 8; implicitHeight: 8; radius: 2; color: Style.m3tertiary }
          Secondary { id: rsyncKey; visible: tmRoot.days.some(d => d.l > 0 && d.n === 0); text: "rsync"; font.pixelSize: root.fontPx(8) }
          Item { Layout.fillWidth: true }
          Secondary { text: "today"; font.pixelSize: root.fontPx(8) }
        }
      }
    }

    // Snapshots (left) + browser (right).
    RowLayout {
      Layout.fillWidth: true
      Layout.fillHeight: true
      spacing: 12

      Rectangle {
        Layout.preferredWidth: Math.round(tmRoot.width * 0.34)
        Layout.fillHeight: true
        radius: Style.menuRadiusLg
        color: Style.m3container
        clip: true
        ColumnLayout {
          anchors.fill: parent
          anchors.margins: 12
          spacing: 8
          RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Menu.MenuGlyphTile { glyph: "󰃭"; fontScale: root.uiFontScale; tint: Style.m3secondary }
            CardTitle { text: "Snapshots"; Layout.fillWidth: true }
          }
          ListView {
            id: snapList
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 2
            boundsBehavior: Flickable.StopAtBounds
            model: tmRoot.rows
            ScrollBar.vertical: Menu.MenuScrollBar { id: snapScroll }
            Menu.MenuEdgeFade { parent: snapList; surface: Style.m3container; atTop: true; gutter: snapScroll.width }
            Menu.MenuEdgeFade { parent: snapList; surface: Style.m3container; gutter: snapScroll.width }
            delegate: Rectangle {
              id: snapRow
              required property var modelData
              readonly property bool sel: !!tmRoot.selected && tmRoot.selected.id === modelData.id
              width: snapList.width - (snapScroll.overflow ? snapScroll.implicitWidth + 4 : 0)
              // Two lines at the pane's type scale (44 clipped on the 1440p panel).
              height: Math.max(44, snapCol.implicitHeight + 14)
              radius: Style.menuRowRadius
              color: sel ? Style.m3secondaryContainer : (sma.containsMouse && !modelData.legacy ? Style.m3stateHover : "transparent")
              Behavior on color { ColorAnimation { duration: Style.menuStateMs } }
              ColumnLayout {
                id: snapCol
                anchors.left: parent.left; anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 10; anchors.rightMargin: 10
                spacing: 2
                Text {
                  Layout.fillWidth: true
                  text: Qt.formatDateTime(new Date(snapRow.modelData.time), snapRow.modelData.legacy ? "ddd d MMM yyyy" : "ddd d MMM · HH:mm")
                  color: snapRow.modelData.legacy ? Style.m3onSurfaceVariant : Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(11); font.weight: Font.Medium
                  elide: Text.ElideRight
                }
                Secondary {
                  Layout.fillWidth: true
                  text: snapRow.modelData.legacy ? "rsync copy · read-only"
                    : tmRoot.ago(snapRow.modelData.time)
                      + (snapRow.modelData.added !== null && snapRow.modelData.added !== undefined ? " · +" + root.prettyBytes(snapRow.modelData.added) : "")
                  font.pixelSize: root.fontPx(9)
                }
              }
              MouseArea {
                id: sma
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: snapRow.modelData.legacy ? Qt.ArrowCursor : Qt.PointingHandCursor
                onClicked: if (!snapRow.modelData.legacy) { tmRoot.selected = snapRow.modelData; tmRoot.browse(tmRoot.browsePath || tmRoot.home) }
              }
            }
          }
        }
        Menu.MenuEmptyState {
          anchors.centerIn: parent
          anchors.verticalCenterOffset: Math.round(root.fontPx(12))
          visible: tmRoot.rows.length === 0
          fontScale: root.uiFontScale
          maxWidth: parent.width - 32
          glyph: tmRoot.snapsState === "error" ? "󰅛" : tmRoot.status.running ? "󰁯" : tmRoot.snapsState === "loading" ? "󰔟" : "󰃭"
          tint: tmRoot.snapsState === "error" ? Style.red : Style.m3secondary
          title: tmRoot.snapsState === "error" ? "Could not list snapshots"
            : tmRoot.status.running ? "First backup running"
            : tmRoot.snapsState === "loading" ? "Reading snapshots…" : "No snapshots yet"
          detail: tmRoot.snapsState === "error" ? tmRoot.snapError
            : tmRoot.status.running ? "The first snapshot appears when the running backup finishes." : ""
        }
      }

      Rectangle {
        Layout.fillWidth: true
        Layout.fillHeight: true
        radius: Style.menuRadiusLg
        color: Style.m3container
        clip: true
        ColumnLayout {
          anchors.fill: parent
          anchors.margins: 12
          spacing: 8
          RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Menu.MenuIconBtn {
              visible: tmRoot.browsePath !== "" && tmRoot.browsePath !== tmRoot.home
              implicitWidth: 26; implicitHeight: 26; fontScale: root.uiFontScale
              icon: "󰁍"; tone: Style.m3onSurface
              onClicked: tmRoot.browse(tmRoot.browsePath.replace(/\/[^\/]+$/, "") || "/")
            }
            Menu.MenuGlyphTile { glyph: "󰉋"; fontScale: root.uiFontScale; tint: Style.m3tertiary }
            CardTitle {
              Layout.fillWidth: true
              text: tmRoot.browsePath ? tmRoot.tilde(tmRoot.browsePath) : "Browse"
              textFormat: Text.PlainText
              elide: Text.ElideMiddle
            }
            Pill {
              visible: tmRoot.browsePath.length > tmRoot.home.length && !tmRoot.browseMissing && !tmRoot.browseFailed
              icon: "󰦛"; label: "Restore folder"
              bg: Style.m3tertiaryContainer
              onClicked: tmRoot.restore(tmRoot.browsePath)
            }
          }
          RowLayout {
            visible: tmRoot.restoreMsg !== ""
            Layout.fillWidth: true
            spacing: 8
            Secondary {
              Layout.fillWidth: true
              text: tmRoot.restoreDone && tmRoot.status.last_restore ? "Restored → " + tmRoot.tilde(tmRoot.status.last_restore) : tmRoot.restoreMsg
              textFormat: Text.PlainText
              color: tmRoot.restoreFailed ? Style.red : Style.m3primary
              elide: Text.ElideMiddle
            }
            // Open the folder holding the restored copy.
            Pill {
              visible: tmRoot.restoreDone && !!tmRoot.status.last_restore
              icon: "󰉋"; label: "Open"
              onClicked: Quickshell.execDetached([root.binDir + "/asahi-launch", "xdg-open",
                tmRoot.status.last_restore.replace(/\/[^\/]+$/, "")])
            }
          }
          ListView {
            id: entryList
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 2
            boundsBehavior: Flickable.StopAtBounds
            model: tmRoot.entries
            ScrollBar.vertical: Menu.MenuScrollBar { id: entryScroll }
            Menu.MenuEdgeFade { parent: entryList; surface: Style.m3container; atTop: true; gutter: entryScroll.width }
            Menu.MenuEdgeFade { parent: entryList; surface: Style.m3container; gutter: entryScroll.width }
            delegate: Rectangle {
              id: entryRow
              required property var modelData
              readonly property bool isDir: modelData.type === "dir"
              width: entryList.width - (entryScroll.overflow ? entryScroll.implicitWidth + 4 : 0)
              height: Math.max(36, root.fontPx(11) + 18)
              radius: Style.menuRowRadius
              color: entryHover.hovered ? Style.m3stateHover : "transparent"
              Behavior on color { ColorAnimation { duration: Style.menuStateMs } }
              // Row HoverHandler: the restore button's MouseArea would steal a row MouseArea's hover.
              HoverHandler { id: entryHover }
              MouseArea {
                anchors.fill: parent
                cursorShape: entryRow.isDir ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: if (entryRow.isDir) tmRoot.browse(entryRow.modelData.path)
              }
              RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 8; anchors.rightMargin: 6
                spacing: 10
                Text {
                  Layout.preferredWidth: 20
                  text: entryRow.isDir ? "󰉋" : entryRow.modelData.type === "symlink" ? "󰌷" : "󰈔"
                  color: entryRow.isDir ? Style.m3tertiary : Style.m3onSurfaceVariant
                  font.family: root.uiFont; font.pixelSize: root.fontPx(13)
                  horizontalAlignment: Text.AlignHCenter
                }
                Text {
                  Layout.fillWidth: true
                  text: entryRow.modelData.name
                  textFormat: Text.PlainText
                  color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(11); elide: Text.ElideMiddle
                }
                Secondary {
                  visible: !entryRow.isDir
                  text: root.prettyBytes(entryRow.modelData.size)
                  font.pixelSize: root.fontPx(9)
                }
                // Restore just this entry.
                Menu.MenuIconBtn {
                  implicitWidth: 26; implicitHeight: 26; iconPx: 12; fontScale: root.uiFontScale
                  icon: "󰦛"; tone: Style.m3onSurface
                  opacity: entryHover.hovered ? 1 : 0
                  onClicked: tmRoot.restore(entryRow.modelData.path)
                }
              }
            }
          }
        }
        // Listing / empty / unreachable: one centred state instead of a stray line top-left.
        Menu.MenuEmptyState {
          anchors.centerIn: parent
          anchors.verticalCenterOffset: Math.round(root.fontPx(12))
          visible: tmRoot.browsing || tmRoot.entries.length === 0
          fontScale: root.uiFontScale
          iconFamily: root.uiFont
          fontFamily: root.uiSans
          maxWidth: parent.width - 48
          glyph: tmRoot.browsing ? "󰔟" : tmRoot.browseFailed ? "󰅛" : tmRoot.browseMissing ? "󰉗" : tmRoot.selected ? "󰉖" : "󰃭"
          tint: tmRoot.browseFailed ? Style.red : Style.m3tertiary
          title: tmRoot.browsing ? "Listing…"
            : tmRoot.browseFailed ? "Backup not reachable"
            : tmRoot.browseMissing ? "Not in this snapshot"
            : tmRoot.selected ? "Empty folder"
            : tmRoot.snapshots.length === 0 ? "No snapshot yet" : "Pick a snapshot"
          detail: tmRoot.browsing ? ""
            : tmRoot.browseFailed ? "Could not list this folder — is the backup drive or host online?"
            : tmRoot.browseMissing ? "This folder did not exist yet (or was excluded) when this snapshot was taken."
            : tmRoot.selected ? ""
            : "Browse its files here. Restores land in ~/Restored, never over your files."
          actionIcon: tmRoot.browseMissing ? "󰋜" : "󰑐"
          actionLabel: tmRoot.browseFailed ? "Retry" : tmRoot.browseMissing ? "Home" : ""
          onAction: tmRoot.browse(tmRoot.browseMissing ? tmRoot.home : (tmRoot.browsePath || tmRoot.home))
        }
      }
    }
  }
}
