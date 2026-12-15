import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../menu" as Menu
import "../../../"
import "../quick_models.js" as QuickModels

// Storage pane: root volume hero, then devices / filesystems / home folders as full-width rows in one scroll.
// `root` is the LauncherWindow (fontPx, uiFont/uiSans, launcherGeom, quickMode, quickPaneKey, binDir, ...).
Item {
  property var root
  id: quickStorageRoot
  anchors.fill: parent
  property real diskRead: 0
  property real diskWrite: 0
  property int diskBusy: 0   // % of the last sample with I/O in flight (asahi-metrics io_ticks)

  Process {
    id: ioProc
    command: [root.binDir + "/asahi-metrics"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const data = JSON.parse(String(text || "").trim() || "{}")
          quickStorageRoot.diskRead = (data.disk && data.disk.read_bps) || 0
          quickStorageRoot.diskWrite = (data.disk && data.disk.write_bps) || 0
          quickStorageRoot.diskBusy = (data.disk && data.disk.busy_pct) || 0
        } catch (e) {}
      }
    }
  }
  Timer {
    interval: 2000
    running: root.shouldShow && root.quickMode && root.quickPaneKey === "storage"
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!ioProc.running) ioProc.running = true
  }

  function mountColor(pct) {
    if (pct >= 90) return Style.red
    if (pct >= 75) return Style.orange
    return Style.m3secondary
  }
  // "fedora · btrfs zstd:1"
  function fsDetails(m) { return [m.label, m.fstype + (m.compress ? " " + m.compress : "")].filter(function(x) { return x }).join(" · ") }

  // Hero: the filesystem holding "/" (on btrfs also /home), the rest go to the list.
  readonly property var rootMount: root.storageMounts.find(m => m.mounts.indexOf("/") >= 0) || null
  readonly property var otherMounts: root.storageMounts.filter(m => m !== quickStorageRoot.rootMount)
  // du counts uncompressed bytes: on a compressed volume Home can exceed the volume's used space.
  readonly property bool homeCompressed: {
    const m = root.storageMounts.find(fs => fs.mounts.indexOf(root.homeDir) >= 0 || fs.mounts.indexOf("/home") >= 0) || rootMount
    return !!(m && m.compress)
  }

  Component.onCompleted: { root.paneSeed("storage", quickStorageRoot); Qt.callLater(root.scanStorage); listUsb(); diskProc.running = true }
  Component.onDestruction: root.paneKeep("storage", quickStorageRoot, ["diskStrip"])   // the hero keeps its strip's room

  // The internal disk as one strip in the hero (DMS PartitionStrip): macOS | system partitions | Linux, read per open.
  property var diskStrip: null
  readonly property int stripH: diskStrip ? root.fontPx(18) + 8 : 0
  Process {
    id: diskProc
    command: ["lsblk", "-b", "-J", "-o", "NAME,SIZE,FSTYPE,MOUNTPOINTS"]
    stdout: StdioCollector {
      onStreamFinished: { try { quickStorageRoot.diskStrip = QuickModels.diskStrip(JSON.parse(text)) } catch (e) {} }
    }
  }

  // External disks (USB / hotplug): listed on open, then on udev block events while the launcher shows.
  property var usbDisks: []
  property string usbError: ""
  property string usbBusy: ""  // running action as "<verb> <device>" (a whole-disk filesystem shares the disk's path)
  property bool devOpen: true
  property bool fsOpen: true
  property bool homeOpen: true
  function listUsb() { if (!usbListProc.running) usbListProc.running = true }
  // `secret`: an unlock passphrase, written to the script's stdin (argv is ps-visible).
  function usbAction(args, secret) {
    if (usbActionProc.running) return
    quickStorageRoot.usbError = ""
    quickStorageRoot.usbBusy = args.join(" ")
    usbActionProc.pending = secret || ""
    usbActionProc.stdinEnabled = true
    usbActionProc.command = [root.binDir + "/asahi-usb-storage"].concat(args)
    usbActionProc.running = true
  }
  function usbSpeed(mbps) {
    if (mbps >= 1000) return (mbps / 1000) + " Gb/s"
    return mbps > 0 ? mbps + " Mb/s" : ""
  }
  Process {
    id: usbListProc
    command: [root.binDir + "/asahi-usb-storage", "list"]
    stdout: StdioCollector {
      onStreamFinished: {
        // Only on change: a reassigned list rebuilds every row (and closed an open passphrase field after a wrong one).
        try {
          const disks = JSON.parse(String(text || "").trim() || "[]")
          if (JSON.stringify(disks) !== JSON.stringify(quickStorageRoot.usbDisks)) quickStorageRoot.usbDisks = disks
        } catch (e) {}
      }
    }
  }
  Process {
    // pdeathsig: udevadm dies with qs.
    command: ["setpriv", "--pdeathsig", "TERM", "udevadm", "monitor", "--udev", "--subsystem-match=block"]
    running: root.shouldShow
    stdout: SplitParser { onRead: usbDebounce.restart() }
  }
  Timer { id: usbDebounce; interval: 600; onTriggered: quickStorageRoot.listUsb() }
  Process {
    id: usbActionProc
    property string pending: ""
    stdinEnabled: true
    // Closing stdin ends udisksctl's --key-file read.
    onStarted: { write(pending); pending = ""; stdinEnabled = false }
    stderr: StdioCollector { onStreamFinished: quickStorageRoot.usbError = String(text || "").trim() }
    onExited: { quickStorageRoot.usbBusy = ""; quickStorageRoot.listUsb() }
  }

  // ---- M3 building blocks (caelestia look) ----
  component Pill: Menu.MenuPill { fontScale: quickStorageRoot.root.uiFontScale }
  component Chip: Menu.MenuChip { fontScale: quickStorageRoot.root.uiFontScale }

  component CardTitle: Text {
    color: Style.m3onSurface
    font.family: quickStorageRoot.root.uiSans
    font.pixelSize: quickStorageRoot.root.fontPx(13)
    font.weight: Font.DemiBold
  }
  component Secondary: Text {
    color: Style.m3onSurfaceVariant
    font.family: quickStorageRoot.root.uiSans
    font.pixelSize: quickStorageRoot.root.fontPx(10)
    elide: Text.ElideRight
  }
  component Glyph: Text {
    color: Style.m3onSurfaceVariant
    font.family: quickStorageRoot.root.uiFont
    font.pixelSize: quickStorageRoot.root.fontPx(12)
    horizontalAlignment: Text.AlignHCenter
    Layout.preferredWidth: quickStorageRoot.root.listSlot
  }
  // Fixed-width, right-aligned table cell (bars and numbers line up row to row).
  component Cell: Secondary {
    property real w: 60
    Layout.preferredWidth: quickStorageRoot.root.fontPx(w)
    horizontalAlignment: Text.AlignRight
  }
  // Click toggles the section below it.
  component SectionHeader: Rectangle {
    id: sectionHead
    property string icon: ""
    property color tint: Style.m3secondary
    property string title: ""
    property string count: ""
    property bool open: true
    signal toggled()
    Layout.fillWidth: true
    implicitHeight: quickStorageRoot.root.fontPx(26)
    radius: Style.menuRowRadius
    color: headMa.containsMouse ? Style.m3stateHover : "transparent"
    Behavior on color { ColorAnimation { duration: Style.menuStateMs } }
    MouseArea { id: headMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sectionHead.toggled() }
    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: 6; anchors.rightMargin: 8
      spacing: 8
      // The card-header tile every other pane uses (a bare glyph here was the odd one out).
      Menu.MenuGlyphTile { glyph: sectionHead.icon; tint: sectionHead.tint; fontScale: quickStorageRoot.root.uiFontScale }
      CardTitle { text: sectionHead.title; Layout.fillWidth: true }
      Secondary { text: sectionHead.count }
      Glyph { text: sectionHead.open ? "󰅀" : "󰅂"; font.pixelSize: quickStorageRoot.root.fontPx(11) }
    }
  }

  ColumnLayout {
    anchors.fill: parent
    spacing: 12

    // Hero: root volume ring, used / total / free, volume details, Refresh + I/O.
    Rectangle {
      Layout.fillWidth: true
      Layout.preferredHeight: Math.round(root.launcherGeom.rowHTall * 2) + quickStorageRoot.stripH
      radius: Style.menuPaneRadius
      color: Style.m3container
      Menu.MenuRunner {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: parent.radius; rightMargin: parent.radius }
        busy: root.storageStatus === "scanning"
      }
      RowLayout {
        anchors.fill: parent
        anchors.margins: Style.menuHeroPad
        anchors.bottomMargin: Style.menuHeroPad + quickStorageRoot.stripH
        spacing: Style.menuHeroGap
        Menu.MenuHudDial {
          Layout.fillHeight: true
          Layout.preferredWidth: height
          value: quickStorageRoot.rootMount ? quickStorageRoot.rootMount.pct : 0
          accent: quickStorageRoot.mountColor(quickStorageRoot.rootMount ? quickStorageRoot.rootMount.pct : 0)
          label: "Used"
          icon: "󰋊"
          fontFamily: root.uiFont
          labelFamily: root.uiSans
        }
        ColumnLayout {
          Layout.fillWidth: true
          Layout.alignment: Qt.AlignVCenter
          spacing: 2
          RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Text {
              Layout.fillWidth: true
              text: "Storage"
              color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(17); font.weight: Font.DemiBold
              font.variableAxes: Style.opsz(root.fontPx(17))
            }
            // Mounted read-only (btrfs / vfat remount ro after errors).
            Text {
              visible: !!(quickStorageRoot.rootMount && quickStorageRoot.rootMount.ro)
              text: "read-only"
              color: Style.red; font.family: root.uiSans; font.pixelSize: root.fontPx(10); font.weight: Font.DemiBold
            }
            Pill { icon: "󰑐"; label: "Refresh"; bg: Style.m3primaryContainer; fg: Style.m3primary; onClicked: root.scanStorage(true) }
            Chip {
              icon: root.storageStatus === "scanning" ? "󰔟" : "󰥔"
              label: root.storageStatus === "scanning" ? "scanning…" : (root.storageUpdated ? "updated " + root.storageUpdated : "idle")
              bg: Style.m3tertiaryContainer
            }
          }
          RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Text {
              Layout.fillWidth: true
              text: quickStorageRoot.rootMount
                ? root.prettyBytes(quickStorageRoot.rootMount.used) + " / " + root.prettyBytes(quickStorageRoot.rootMount.total)
                  + " · " + root.prettyBytes(quickStorageRoot.rootMount.avail) + " free"
                : "Reading mount points…"
              color: Style.m3secondary; font.family: root.uiSans; font.pixelSize: root.fontPx(13); font.weight: Font.Medium; elide: Text.ElideRight
            }
            Text {
              text: "R " + QuickModels.formatRate(quickStorageRoot.diskRead) + "   W " + QuickModels.formatRate(quickStorageRoot.diskWrite)
                + "   " + quickStorageRoot.diskBusy + "% busy"
              color: Style.m3onSurfaceVariant
              font.family: root.uiSans; font.features: Style.fontTabular; font.pixelSize: root.fontPx(11); font.weight: Font.Medium
            }
          }
          // "/ + /home · fedora · btrfs zstd:1 · APPLE SSD AP1024Z", or the scan error.
          Secondary {
            Layout.fillWidth: true
            text: root.storageError || (quickStorageRoot.rootMount
              ? [quickStorageRoot.rootMount.mounts.join(" + "), quickStorageRoot.fsDetails(quickStorageRoot.rootMount),
                quickStorageRoot.rootMount.model].filter(function(x) { return x }).join(" · ")
              : "")
            textFormat: Text.PlainText
            color: root.storageError ? Style.red : Style.m3onSurfaceVariant
            font.pixelSize: root.fontPx(10)
          }
        }
      }
      // macOS (APFS: no used share readable) · the small system partitions, unlabeled · Linux with its used share.
      Row {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Style.menuHeroPad }
        visible: !!quickStorageRoot.diskStrip
        spacing: 4
        Repeater {
          model: quickStorageRoot.diskStrip || []
          Rectangle {
            id: seg
            required property var modelData
            readonly property real total: quickStorageRoot.diskStrip.reduce((s, x) => s + x.size, 0)
            width: Math.max(4, (parent.width - 8) * modelData.size / total)
            height: root.fontPx(18)
            radius: Style.menuRadiusSm
            color: Style.m3containerHigh
            clip: true
            Rectangle {
              visible: seg.modelData.kind === "linux" && !!quickStorageRoot.rootMount
              width: parent.width * (quickStorageRoot.rootMount ? quickStorageRoot.rootMount.pct / 100 : 0)
              height: parent.height
              radius: parent.radius
              color: Qt.alpha(Style.m3primary, 0.28)
            }
            // "macOS 88 GiB", or the name alone where the segment is too narrow for the size.
            readonly property string name: ({ macos: "macOS", linux: "Linux" })[modelData.kind] || ""
            readonly property string full: name ? name + " " + root.prettyBytes(modelData.size) : ""
            TextMetrics { id: fullM; font: segText.font; text: seg.full }
            Text {
              id: segText
              anchors.fill: parent
              anchors.leftMargin: 6
              anchors.rightMargin: 6
              verticalAlignment: Text.AlignVCenter
              text: fullM.advanceWidth <= width ? seg.full : seg.name
              elide: Text.ElideRight
              color: Style.m3onSurfaceVariant
              font.family: root.uiSans; font.pixelSize: root.fontPx(10); font.weight: Font.Medium
            }
          }
        }
      }
    }

    // Devices, filesystems, home folders: one line per item, one scroll.
    Rectangle {
      Layout.fillWidth: true
      Layout.fillHeight: true
      radius: Style.menuRadiusLg
      color: Style.m3container
      clip: true
      Flickable {
        id: listFlick
        anchors.fill: parent
        anchors.margins: 12
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        contentHeight: listCol.implicitHeight
        ScrollBar.vertical: Menu.MenuScrollBar { id: listScroll }
        Menu.MenuEdgeFade { parent: listFlick; surface: Style.m3container; atTop: true; gutter: listScroll.width }
        Menu.MenuEdgeFade { parent: listFlick; surface: Style.m3container; gutter: listScroll.width }
        ColumnLayout {
          id: listCol
          // Gutter so the scrollbar never sits on the size column.
          width: listFlick.width - (listScroll.overflow ? listScroll.implicitWidth + 4 : 0)
          spacing: 2

          // ---- Devices: connected external disks, only while one is plugged in ----
          SectionHeader {
            visible: quickStorageRoot.usbDisks.length > 0
            icon: "󰕓"
            title: "Devices"
            count: quickStorageRoot.usbDisks.length + (quickStorageRoot.usbDisks.length === 1 ? " disk" : " disks")
            open: quickStorageRoot.devOpen
            onToggled: quickStorageRoot.devOpen = !quickStorageRoot.devOpen
          }
          Repeater {
            model: quickStorageRoot.usbDisks
            delegate: Rectangle {
              id: usbRowRoot
              required property var modelData
              visible: quickStorageRoot.devOpen
              Layout.fillWidth: true
              Layout.bottomMargin: 4
              implicitHeight: usbCol.implicitHeight + 16
              radius: Style.menuRadiusMd
              color: Style.m3containerHigh
              ColumnLayout {
                id: usbCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 8
                anchors.leftMargin: 12
                spacing: 6
                // Name, node · size · link speed, Eject.
                RowLayout {
                  Layout.fillWidth: true
                  spacing: 10
                  Text {
                    Layout.maximumWidth: usbCol.width * 0.5
                    text: usbRowRoot.modelData.name || usbRowRoot.modelData.path
                    textFormat: Text.PlainText
                    color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(11)
                    font.weight: Font.Medium; elide: Text.ElideRight
                  }
                  Secondary {
                    Layout.fillWidth: true
                    // Size 0 = card reader slot without a card.
                    text: [usbRowRoot.modelData.path.replace("/dev/", ""),
                      usbRowRoot.modelData.size > 0 ? root.prettyBytes(usbRowRoot.modelData.size) : "no media",
                      quickStorageRoot.usbSpeed(usbRowRoot.modelData.speed)].filter(function(x) { return x }).join(" · ")
                  }
                  Pill {
                    icon: "󰇪"
                    label: quickStorageRoot.usbBusy === "eject " + usbRowRoot.modelData.path ? "Ejecting…" : "Eject"
                    bg: Style.m3container
                    onClicked: quickStorageRoot.usbAction(["eject", usbRowRoot.modelData.path])
                  }
                }
                // One line per partition: Mount, or mount point + usage + Unmount (click opens). LUKS: Unlock opens a
                // passphrase field in the row, unlocked ones mount at once and offer Lock.
                Repeater {
                  model: usbRowRoot.modelData.partitions
                  delegate: Rectangle {
                    id: partRoot
                    required property var modelData
                    readonly property bool mounted: !!modelData.mount
                    readonly property bool locked: !!modelData.crypt && !modelData.clear
                    property bool asking: false  // passphrase field open; stays open (cleared) after a wrong one
                    readonly property string verb: locked ? "unlock" : mounted ? (modelData.crypt ? "lock" : "unmount") : "mount"
                    readonly property bool busy: quickStorageRoot.usbBusy === verb + " " + modelData.path
                    function submit() {
                      if (!passInput.text || usbActionProc.running) return   // busy: usbAction refuses it, the passphrase stays
                      quickStorageRoot.usbAction(["unlock", modelData.path], passInput.text)
                      passInput.text = ""
                    }
                    Layout.fillWidth: true
                    implicitHeight: partCol.implicitHeight + 12
                    radius: Style.menuRowRadius
                    color: partMa.containsMouse ? Style.m3stateHover : Style.m3container
                    Behavior on color { ColorAnimation { duration: Style.menuStateMs } }
                    MouseArea {
                      id: partMa
                      anchors.fill: parent
                      enabled: partRoot.mounted
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: Quickshell.execDetached([root.binDir + "/asahi-launch", "xdg-open", partRoot.modelData.mount])
                    }
                    ColumnLayout {
                      id: partCol
                      anchors.left: parent.left
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      anchors.leftMargin: 10
                      anchors.rightMargin: 6
                      spacing: 4
                      RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Glyph { text: partRoot.locked ? "󰌾" : partRoot.mounted ? "󰉋" : "󰋊"; font.pixelSize: root.fontPx(11) }
                        Text {
                          Layout.preferredWidth: root.fontPx(110)
                          // Node only for real partitions (a whole-disk filesystem repeats the disk line).
                          text: [partRoot.modelData.label,
                            partRoot.modelData.path !== usbRowRoot.modelData.path ? partRoot.modelData.path.replace("/dev/", "") : "",
                            partRoot.locked ? "Encrypted" : partRoot.modelData.fstype].filter(function(x) { return x }).join(" · ")
                          textFormat: Text.PlainText
                          color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(10)
                          elide: Text.ElideRight
                        }
                        Secondary {
                          visible: !(partRoot.asking && partRoot.locked)
                          Layout.fillWidth: true
                          text: partRoot.modelData.mount
                          textFormat: Text.PlainText
                          elide: Text.ElideLeft  // keep the mount point's own name
                        }
                        Rectangle {
                          visible: partRoot.asking && partRoot.locked
                          // Hidden (Esc, Cancel) or gone (unlocked: the row rebuilds): keys go back to the launcher.
                          onVisibleChanged: if (!visible && passInput.activeFocus) root.focusLauncherInput()
                          Layout.fillWidth: true
                          Layout.preferredHeight: root.fieldHSm
                          radius: Style.menuRadiusFull
                          color: Style.m3containerHigh
                          border.width: passInput.activeFocus ? Style.focusRingWidth : 0
                          border.color: Style.focusRing
                          TextInput {
                            id: passInput
                            anchors.fill: parent
                            anchors.leftMargin: 12; anchors.rightMargin: 12
                            color: Style.m3onSurface
                            font.family: root.uiSans
                            font.pixelSize: root.fontPx(11)
                            echoMode: TextInput.Password
                            verticalAlignment: TextInput.AlignVCenter
                            Component.onDestruction: if (activeFocus) root.focusLauncherInput()
                            Text {
                              visible: !passInput.text
                              anchors.verticalCenter: parent.verticalCenter
                              text: "Passphrase"
                              color: Style.m3onSurfaceVariant; font: passInput.font
                            }
                            // Keys stay in the field (as the Wi-Fi passphrase): Tab / arrows / Return would reach the launcher.
                            Keys.onPressed: event => {
                              if (event.key === Qt.Key_Escape) partRoot.asking = false
                              else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) partRoot.submit()
                              else if (!(event.key === Qt.Key_Up || event.key === Qt.Key_Down || event.key === Qt.Key_Tab
                                         || event.key === Qt.Key_Backtab)) return
                              event.accepted = true
                            }
                          }
                        }
                        Pill {
                          visible: partRoot.asking && partRoot.locked
                          label: "Cancel"; bg: "transparent"; fg: Style.m3onSurfaceVariant
                          onClicked: partRoot.asking = false
                        }
                        Cell {
                          visible: partRoot.mounted
                          w: 100
                          text: root.prettyBytes(partRoot.modelData.used) + " / " + root.prettyBytes(partRoot.modelData.size)
                        }
                        Cell {
                          visible: partRoot.mounted
                          w: 70
                          text: root.prettyBytes(partRoot.modelData.avail) + " free"
                        }
                        Pill {
                          icon: ({ unlock: "󰿆", lock: "󰌾", unmount: "󰅖", mount: "󰋊" })[partRoot.verb]
                          label: ({ unlock: ["Unlock", "Unlocking…"], lock: ["Lock", "Locking…"], unmount: ["Unmount", "Unmounting…"],
                            mount: ["Mount", "Mounting…"] })[partRoot.verb][partRoot.busy ? 1 : 0]
                          bg: partRoot.mounted ? Style.m3containerHigh : Style.m3primaryContainer
                          fg: partRoot.mounted ? Style.m3onSurface : Style.m3primary
                          onClicked: {
                            if (partRoot.locked && !partRoot.asking) { partRoot.asking = true; passInput.forceActiveFocus() }
                            else if (partRoot.locked) partRoot.submit()
                            else quickStorageRoot.usbAction([partRoot.verb, partRoot.modelData.path])
                          }
                        }
                      }
                      Menu.MenuMeter {
                        visible: partRoot.mounted
                        Layout.fillWidth: true
                        value: partRoot.modelData.size > 0 ? partRoot.modelData.used / partRoot.modelData.size : 0
                        fill: quickStorageRoot.mountColor(partRoot.modelData.size > 0 ? 100 * partRoot.modelData.used / partRoot.modelData.size : 0)
                      }
                    }
                  }
                }
              }
            }
          }
          Text {
            visible: quickStorageRoot.usbError !== ""
            Layout.fillWidth: true
            Layout.leftMargin: 6
            text: quickStorageRoot.usbError
            textFormat: Text.PlainText
            color: Style.red; font.family: root.uiSans; font.pixelSize: root.fontPx(9)
            wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
          }

          // ---- Filesystems: everything but the hero's volume ----
          SectionHeader {
            Layout.topMargin: quickStorageRoot.usbDisks.length > 0 ? 8 : 0
            icon: "󰋊"
            title: "Filesystems"
            count: quickStorageRoot.otherMounts.length + (quickStorageRoot.otherMounts.length === 1 ? " mount" : " mounts")
            open: quickStorageRoot.fsOpen
            onToggled: quickStorageRoot.fsOpen = !quickStorageRoot.fsOpen
          }
          Menu.MenuEmptyState {
            visible: quickStorageRoot.fsOpen && quickStorageRoot.otherMounts.length === 0
            Layout.leftMargin: 4
            quiet: true; fontScale: root.uiFontScale
            glyph: "󰋊"
            title: root.storageStatus === "scanning" ? "Reading mount points…" : "No other mounts"
          }
          Repeater {
            model: quickStorageRoot.otherMounts
            delegate: Rectangle {
              id: mountRowRoot
              required property var modelData
              visible: quickStorageRoot.fsOpen
              Layout.fillWidth: true
              implicitHeight: root.fontPx(28)
              radius: Style.menuRowRadius
              color: mma.containsMouse ? Style.m3stateHover : "transparent"
              Behavior on color { ColorAnimation { duration: Style.menuStateMs } }
              MouseArea {
                id: mma
                anchors.fill: parent
                // root-only /boot/efi: the file manager could not list it (a cache from before the flag has none)
                enabled: mountRowRoot.modelData.readable !== false
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Quickshell.execDetached([root.binDir + "/asahi-launch", "xdg-open", mountRowRoot.modelData.mounts[0]])
              }
              RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10; anchors.rightMargin: 8
                spacing: 10
                Glyph { text: "󰋊" }
                Text {
                  Layout.preferredWidth: root.fontPx(80)
                  text: mountRowRoot.modelData.mounts.join(" + ")
                  textFormat: Text.PlainText
                  color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(11)
                  font.weight: Font.Medium; elide: Text.ElideMiddle
                }
                Secondary {
                  Layout.fillWidth: true
                  text: quickStorageRoot.fsDetails(mountRowRoot.modelData)
                  textFormat: Text.PlainText
                }
                Menu.MenuMeter {
                  Layout.preferredWidth: root.fontPx(96)
                  value: mountRowRoot.modelData.pct / 100
                  fill: quickStorageRoot.mountColor(mountRowRoot.modelData.pct)
                }
                Cell { w: 100; text: root.prettyBytes(mountRowRoot.modelData.used) + " / " + root.prettyBytes(mountRowRoot.modelData.total) }
                // Read-only (remounted after errors): free space is moot, flag it there.
                Cell {
                  w: 70
                  text: mountRowRoot.modelData.ro ? "read-only" : root.prettyBytes(mountRowRoot.modelData.avail) + " free"
                  color: mountRowRoot.modelData.ro ? Style.red : Style.m3onSurfaceVariant
                  font.weight: mountRowRoot.modelData.ro ? Font.DemiBold : Font.Normal
                }
                Cell {
                  w: 32
                  text: mountRowRoot.modelData.pct + "%"
                  color: quickStorageRoot.mountColor(mountRowRoot.modelData.pct)
                  font.pixelSize: root.fontPx(11); font.weight: Font.DemiBold
                }
              }
            }
          }

          // ---- Home: depth-1 folders, largest first ----
          SectionHeader {
            Layout.topMargin: 8
            icon: "󰋜"
            tint: Style.m3tertiary
            title: "Home"
            count: root.storageHomeTotal > 0 ? root.prettyBytes(root.storageHomeTotal) + (quickStorageRoot.homeCompressed ? " uncompressed" : "") : ""
            open: quickStorageRoot.homeOpen
            onToggled: quickStorageRoot.homeOpen = !quickStorageRoot.homeOpen
          }
          Menu.MenuEmptyState {
            visible: quickStorageRoot.homeOpen && (root.storageHomeDirs || []).length === 0
            Layout.leftMargin: 4
            quiet: true; fontScale: root.uiFontScale
            glyph: "󰉋"
            title: root.storageStatus === "scanning" ? "Sizing folders…" : "No folders"
          }
          Repeater {
            model: root.storageHomeDirs || []
            delegate: Rectangle {
              id: dirRowRoot
              required property var modelData
              visible: quickStorageRoot.homeOpen
              Layout.fillWidth: true
              implicitHeight: root.fontPx(26)
              radius: Style.menuRowRadius
              color: dma.containsMouse ? Style.m3stateHover : "transparent"
              Behavior on color { ColorAnimation { duration: Style.menuStateMs } }
              MouseArea {
                id: dma
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Quickshell.execDetached([root.binDir + "/asahi-launch", "xdg-open", dirRowRoot.modelData.path])
              }
              RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10; anchors.rightMargin: 8
                spacing: 10
                Glyph {
                  text: dirRowRoot.modelData.name.indexOf("~/.") === 0 ? "󰉖" : "󰉋"
                  color: Style.m3tertiary
                }
                Text {
                  Layout.preferredWidth: root.fontPx(130)
                  text: dirRowRoot.modelData.name
                  textFormat: Text.PlainText
                  color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(11)
                  font.weight: Font.Medium; elide: Text.ElideMiddle
                }
                Menu.MenuMeter { Layout.fillWidth: true; value: dirRowRoot.modelData.bar || 0; fill: Style.m3tertiary }
                Cell { w: 32; text: dirRowRoot.modelData.pct + "%" }
                Cell {
                  w: 62
                  text: root.prettyBytes(dirRowRoot.modelData.bytes)
                  color: Style.m3onSurface; font.pixelSize: root.fontPx(11); font.weight: Font.DemiBold
                }
              }
            }
          }
        }
      }
    }
  }
}
