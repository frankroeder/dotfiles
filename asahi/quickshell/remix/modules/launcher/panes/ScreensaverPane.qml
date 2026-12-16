import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import "../../menu" as Menu
import "../../../"
import "../watts_overview.js" as Watts

// Screensaver pane (idea: omarchy quattro's screensaver picker, #20822): the saver's scenes as live tiles — its own
// .qsb shaders at ~15 fps, only while the pane shows. A click takes a scene in or out of the rotation (one always
// stays), a right-click runs the saver on that scene alone, the row below sets how long each runs. Kept in ~/.local/state/asahi/screensaver.json ({"off": [names],
// "cycle": s, "clock": bool}), which the saver watches. `root` is the LauncherWindow.
Item {
  id: saverPane
  property var root
  anchors.fill: parent

  readonly property string saverDir: Quickshell.env("HOME") + "/.dotfiles/asahi/quickshell/screensaver"
  readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")
  readonly property var scenes: ["plasma", "fluid", "crt", "matrix", "hexdump", "buffer", "voronoi", "starfield",
    "hypercube", "fireflies", "life", "ascii", "sunset", "aurora", "lava"]
  readonly property var cycles: [10, 22, 60]
  property var cfg: ({ off: [], cycle: 22 })
  readonly property int onCount: saverPane.scenes.filter(s => saverPane.cfg.off.indexOf(s) < 0).length

  // The saver's palette (asahi-autotheme writes it), so a tile looks like the real thing.
  property color paper: Style.m3surfaceSolid
  property color ink: Style.m3onSurface
  property color accent: Style.m3primary
  property color seal: Style.red
  FileView {
    path: saverPane.stateHome + "/asahi-theme/screensaver-colors.toml"
    printErrors: false
    onLoaded: {
      for (const line of text().split("\n")) {
        const m = line.match(/^\s*(\w+)\s*=\s*"([^"]+)"/)
        if (!m) continue
        if (m[1] === "background") saverPane.paper = m[2]
        else if (m[1] === "foreground") saverPane.ink = m[2]
        else if (m[1] === "color1") saverPane.seal = m[2]
        else if (m[1] === "accent") saverPane.accent = m[2]
      }
    }
  }
  FileView {
    id: cfgFile
    path: saverPane.stateHome + "/asahi/screensaver.json"
    printErrors: false
    onLoaded: { try { saverPane.cfg = Object.assign({ off: [], cycle: 22 }, JSON.parse(text())) } catch (e) {} }
  }
  // When the saver starts: asahi-idle's own thresholds (`modes`: idle_ac / idle_battery = saver dim lock off in s, 0 =
  // none), read once per open. The fixed text had gone stale ("3 min", now 2.5).
  property string startsText: ""
  // Lock after on power (s): asahi-idle reads ~/.local/state/asahi/idle-lock-ac at each threshold (5 / 10 / 15 min).
  readonly property var lockSteps: [300, 600, 900]
  property int lockAc: 0
  property int lockBattery: 0
  Process {
    id: modesProc
    running: true
    command: [saverPane.root.binDir + "/asahi-idle", "modes"]
    stdout: StdioCollector {
      onStreamFinished: {
        const idle = Watts.sleepModes(text).idle   // the Battery pane's parse
        if (!idle.ac.length && !idle.battery.length) return   // no reading: the plain footer
        const at = (steps, name) => (steps.find(st => st.name === name) || {}).t || 0
        const min = sec => (sec % 60 ? (sec / 60).toFixed(1) : sec / 60) + " min"
        const ac = at(idle.ac, "saver"), bat = at(idle.battery, "saver")
        saverPane.startsText = (ac ? "Starts after " + min(ac) + " on power" : "Never on power")
          + (bat ? " · after " + min(bat) + " on battery" : " · never on battery")
        saverPane.lockAc = at(idle.ac, "lock")
        saverPane.lockBattery = at(idle.battery, "lock")
      }
    }
  }
  FileView { id: lockFile; path: saverPane.stateHome + "/asahi/idle-lock-ac"; printErrors: false; blockWrites: true }   // modes reads it next
  function setLock(sec) {
    saverPane.lockAc = sec
    lockFile.setText(sec + "\n")
    modesProc.running = true
  }
  function save(next) { saverPane.cfg = next; cfgFile.setText(JSON.stringify(next) + "\n") }
  function toggle(name) {
    const off = saverPane.cfg.off.slice()
    const i = off.indexOf(name)
    if (i >= 0) off.splice(i, 1)
    else if (saverPane.onCount > 1) off.push(name)
    saverPane.save(Object.assign({}, saverPane.cfg, { off: off }))
  }

  property real t: 0
  Timer { interval: 66; repeat: true; running: saverPane.root.shouldShow && saverPane.visible; onTriggered: saverPane.t += 0.066 }

  ColumnLayout {
    anchors.fill: parent
    spacing: 12

    RowLayout {
      Layout.fillWidth: true; spacing: 8
      Menu.MenuGlyphTile { glyph: "󱄄"; fontScale: saverPane.root.uiFontScale }
      Text {
        text: "Screensaver"
        color: Style.m3onSurface; font.pixelSize: saverPane.root.fontPx(13); font.family: saverPane.root.uiSans; font.weight: Font.DemiBold
      }
      Menu.MenuBadge { fontScale: saverPane.root.uiFontScale; text: saverPane.onCount + "/" + saverPane.scenes.length }
      Item { Layout.fillWidth: true }
      Text {
        text: "Right-click a scene to preview it"
        color: Style.m3onSurfaceVariant; font.pixelSize: saverPane.root.fontPx(9); font.family: saverPane.root.uiSans
      }
      Menu.MenuPill {
        fontScale: saverPane.root.uiFontScale; label: "Preview"
        onClicked: Quickshell.execDetached([saverPane.root.binDir + "/asahi-screensaver", "start"])
      }
    }

    GridLayout {
      Layout.fillWidth: true; Layout.fillHeight: true
      columns: 5; rowSpacing: 8; columnSpacing: 8
      Repeater {
        model: saverPane.scenes
        delegate: ClippingRectangle {
          id: tile
          required property string modelData
          readonly property bool on: saverPane.cfg.off.indexOf(modelData) < 0
          Layout.fillWidth: true; Layout.fillHeight: true
          radius: Style.menuRowRadius
          color: saverPane.paper
          border.width: tileMa.containsMouse ? 2 : 0; border.color: Style.m3primary
          Loader {
            anchors.fill: parent
            active: tile.modelData !== "life" && tile.modelData !== "ascii"
            sourceComponent: ShaderEffect {
              property real iTime: saverPane.t
              property size iResolution: Qt.size(width, height)
              property color colPaper: saverPane.paper
              property color colInk: saverPane.ink
              property color colAccent: saverPane.accent
              property color colSeal: saverPane.seal
              fragmentShader: "file://" + saverPane.saverDir + "/shaders/" + tile.modelData + ".frag.qsb"
            }
          }
          // Life needs the saver's feedback loop and the logo its text engine: a still stands in.
          Text {
            visible: tile.modelData === "life" || tile.modelData === "ascii"
            anchors.centerIn: parent
            text: tile.modelData === "ascii" ? "A U R O R A" : "▪ ▪   ▪\n  ▪ ▪ ▪\n▪   ▪"
            color: tile.modelData === "ascii" ? saverPane.ink : saverPane.accent
            font.family: Style.fontMono; font.pixelSize: saverPane.root.fontPx(11); horizontalAlignment: Text.AlignHCenter
          }
          Rectangle { anchors.fill: parent; color: Style.m3surfaceSolid; opacity: tile.on ? 0 : 0.62 }
          Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: saverPane.root.fontPx(22)
            color: Qt.alpha(Style.m3surfaceSolid, 0.78)
            RowLayout {
              anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
              Text {
                Layout.fillWidth: true
                text: tile.modelData.charAt(0).toUpperCase() + tile.modelData.slice(1)
                color: tile.on ? Style.m3onSurface : Style.m3onSurfaceVariant
                font.pixelSize: saverPane.root.fontPx(9); font.family: saverPane.root.uiSans; font.weight: Font.Medium
              }
              Text {
                text: tile.on ? "󰄬" : "Off"
                color: tile.on ? Style.m3primary : Style.m3onSurfaceVariant
                font.pixelSize: saverPane.root.fontPx(tile.on ? 11 : 8); font.family: tile.on ? Style.fontMono : saverPane.root.uiSans
              }
            }
          }
          MouseArea {
            id: tileMa
            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => {
              if (mouse.button === Qt.RightButton) Quickshell.execDetached([saverPane.root.binDir + "/asahi-screensaver", "scene", tile.modelData])
              else saverPane.toggle(tile.modelData)
            }
          }
        }
      }
    }

    RowLayout {
      Layout.fillWidth: true; spacing: 12
      Text {
        text: "Each scene"
        color: Style.m3onSurface; font.pixelSize: saverPane.root.fontPx(10); font.family: saverPane.root.uiSans; font.weight: Font.Medium
      }
      Menu.MenuSegmented {
        fontScale: saverPane.root.uiFontScale; segHeight: 24; labelPx: saverPane.root.fontPx(9)
        model: saverPane.cycles.map(s => ({ label: s < 60 ? s + " s" : s / 60 + " min" }))
        current: saverPane.cycles.indexOf(Number(saverPane.cfg.cycle) || 22)
        onActivated: index => saverPane.save(Object.assign({}, saverPane.cfg, { cycle: saverPane.cycles[index] }))
      }
      Menu.MenuPill {
        implicitHeight: 26; fontScale: saverPane.root.uiFontScale
        icon: "󰥔"; label: "Clock"; selected: !!saverPane.cfg.clock
        onClicked: saverPane.save(Object.assign({}, saverPane.cfg, { clock: !saverPane.cfg.clock }))
      }
      Item { Layout.fillWidth: true }
      Text {
        text: (saverPane.startsText ? saverPane.startsText + " · " : "") + "any input ends it"
        color: Style.m3onSurfaceVariant; font.pixelSize: saverPane.root.fontPx(9); font.family: saverPane.root.uiSans
      }
    }

    // Lock after on power (idea: omarchy #23112); battery keeps its short lock.
    RowLayout {
      visible: saverPane.lockAc > 0
      Layout.fillWidth: true; spacing: 12
      Text {
        text: "Lock after"
        color: Style.m3onSurface; font.pixelSize: saverPane.root.fontPx(10); font.family: saverPane.root.uiSans; font.weight: Font.Medium
      }
      Menu.MenuSegmented {
        fontScale: saverPane.root.uiFontScale; segHeight: 24; labelPx: saverPane.root.fontPx(9)
        model: saverPane.lockSteps.map(s => ({ label: s / 60 + " min" }))
        current: saverPane.lockSteps.indexOf(saverPane.lockAc)
        onActivated: index => saverPane.setLock(saverPane.lockSteps[index])
      }
      Item { Layout.fillWidth: true }
      Text {
        text: "On power" + (saverPane.lockBattery ? " · " + saverPane.lockBattery / 60 + " min on battery" : "") + " · the display goes dark with it"
        color: Style.m3onSurfaceVariant; font.pixelSize: saverPane.root.fontPx(9); font.family: saverPane.root.uiSans
      }
    }
  }
}
