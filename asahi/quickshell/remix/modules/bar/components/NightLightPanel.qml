import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import "../../../"
import "../../menu" as Menu
import "../BarModel.js" as BarModel

// Night-light chip popup: warmth slider (1000–6000 K, warmer to the right, 250 K steps), three presets and Off.
// The slider sends one `asahi-nightlight set` 300 ms after the last move (a run per step raced, like the wheel did).
PopupWindow {
  id: root

  property var barHost: null
  property bool panelOpen: false
  property int temperature: 3000          // nightlight.json's, from the chip
  property int shown: root.temperature    // the slider's, ahead of the file while dragging
  onTemperatureChanged: if (!send.running) root.shown = root.temperature
  readonly property string binDir: Quickshell.env("HOME") + "/.dotfiles/asahi/bin"

  // Schedule (asahi-nightlight schedule): "from to" in nightlight-schedule beside the state file, none = off.
  // "from to sun": today's sunset → sunrise, the script moves them each day.
  property string schedule: ""
  readonly property bool sunMode: root.schedule.split(" ")[2] === "sun"
  // The picker's times (minutes), ahead of the file while stepping; sent 600 ms after the last step.
  property int fromMin: 21 * 60
  property int toMin: 7 * 60
  onScheduleChanged: {
    const t = root.schedule.split(" ")
    if (t.length >= 2 && !sendSchedule.running) { root.fromMin = root.minutes(t[0]); root.toMin = root.minutes(t[1]) }
  }
  function minutes(hm) { const p = hm.split(":"); return Number(p[0]) * 60 + Number(p[1]) }
  function hhmm(m) {
    m = ((m % 1440) + 1440) % 1440
    return String(Math.floor(m / 60)).padStart(2, "0") + ":" + String(m % 60).padStart(2, "0")
  }
  function stepTime(which, d) {
    if (which === "from") root.fromMin = (root.fromMin + d + 1440) % 1440
    else root.toMin = (root.toMin + d + 1440) % 1440
    if (root.fromMin === root.toMin) { root.stepTime(which, d); return }   // equal times are refused: the popup kept them
    sendSchedule.restart()
  }
  Timer {
    id: sendSchedule
    interval: 600
    onTriggered: Quickshell.execDetached([root.binDir + "/asahi-nightlight", "schedule", root.hhmm(root.fromMin), root.hhmm(root.toMin)])
  }
  // One time: ‹ 21:00 ›, 30 min a click, 15 min a wheel notch. Sun times are the script's: no steppers.
  component TimeStep: RowLayout {
    property string which
    spacing: 0
    Menu.MenuIconBtn { icon: "󰅁"; visible: !root.sunMode; onClicked: root.stepTime(parent.which, -30) }
    Text {
      text: root.hhmm(parent.which === "from" ? root.fromMin : root.toMin)
      color: Style.m3onSurface
      font.family: Style.menuSans; font.pixelSize: Style.typeLead; font.weight: Font.DemiBold; font.features: Style.fontTabular
      WheelHandler {
        enabled: !root.sunMode
        property real acc: 0
        onWheel: ev => {
          acc += ev.angleDelta.y
          while (Math.abs(acc) >= 120) { root.stepTime(parent.parent.which, acc > 0 ? 15 : -15); acc -= acc > 0 ? 120 : -120 }
        }
      }
    }
    Menu.MenuIconBtn { icon: "󰅂"; visible: !root.sunMode; onClicked: root.stepTime(parent.which, 30) }
  }
  FileView {
    path: (Quickshell.env("ASAHI_NIGHTLIGHT_STATE") || Quickshell.env("HOME") + "/.local/state/asahi/nightlight.json")
      .replace(/[^/]*$/, "nightlight-schedule")
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.schedule = text().trim()
    onLoadFailed: root.schedule = ""
  }

  function close() { if (root.barHost && root.barHost.openPanel === "night") root.barHost.openPanel = "" }
  function warmth(t) { return (6000 - t) / 5000 }
  function kelvin(v) { return Math.round((6000 - v * 5000) / 250) * 250 }
  function setTemp(t) { root.shown = t; send.restart() }
  Timer {
    id: send
    interval: 300
    onTriggered: Quickshell.execDetached([root.binDir + "/asahi-nightlight", "set", String(root.shown)])
  }

  visible: root.panelOpen || card.opacity > 0
  // Closed by the light going off (right-click on the chip, the CLI) too: clear openPanel, else it stays "night" and
  // the next light-on pops the panel by itself.
  // Closed by the light going off (openPanel still "night"): a pending slider `set` would turn it back on.
  onPanelOpenChanged: {
    if (root.panelOpen) { popOut.stop(); popIn.restart(); return }
    popIn.stop(); popOut.restart()
    if (root.barHost && root.barHost.openPanel === "night") send.stop()
    root.close()
  }
  color: "transparent"
  anchor.edges: Edges.Bottom
  anchor.margins.bottom: -BarModel.popupDrop(root.barHost ? root.barHost.height : Style.barHeight, Style.barHeight)
  implicitWidth: 300
  implicitHeight: card.implicitHeight

  Timer { id: grabArm; interval: 150; running: root.panelOpen }
  HyprlandFocusGrab {
    windows: [root, root.anchor.window]
    active: root.panelOpen && !grabArm.running
    onCleared: root.close()
  }
  Shortcut {
    enabled: root.panelOpen
    sequences: ["Escape"]
    context: Qt.ApplicationShortcut
    onActivated: root.close()
  }
  Menu.MenuPopIn { id: popIn; target: card }
  Menu.MenuPopOut { id: popOut; target: card }

  Menu.MenuPopupCard {
    id: card
    width: parent.width
    implicitHeight: col.implicitHeight + 2 * Style.popupPad
    transformOrigin: Item.Top
    enabled: root.panelOpen

    ColumnLayout {
      id: col
      anchors.fill: parent
      anchors.margins: Style.popupPad
      spacing: Style.popupGap

      RowLayout {
        Layout.fillWidth: true
        spacing: 10
        Menu.MenuGlyphTile { glyph: "󰽥"; tint: Style.orange }
        Text {
          Layout.fillWidth: true
          text: "Night light"
          color: Style.m3onSurface
          font.family: Style.menuSans; font.pixelSize: Style.typeTitle; font.weight: Font.DemiBold
        }
        Text {
          text: root.shown + " K"
          color: Style.orange
          font.family: Style.menuSans; font.pixelSize: Style.typeLead; font.weight: Font.DemiBold
          font.features: Style.fontTabular
        }
      }

      Menu.MenuSlider {
        Layout.fillWidth: true
        accent: Style.orange
        value: root.warmth(root.shown)
        onMoved: v => root.setTemp(root.kelvin(v))
      }
      RowLayout {
        Layout.fillWidth: true
        Text { text: "Neutral"; color: Style.m3onSurfaceVariant; font.family: Style.menuSans; font.pixelSize: Style.typeCaption }
        Item { Layout.fillWidth: true }
        Text { text: "Warm"; color: Style.m3onSurfaceVariant; font.family: Style.menuSans; font.pixelSize: Style.typeCaption }
      }

      RowLayout {
        Layout.fillWidth: true
        spacing: 10
        Text {
          Layout.fillWidth: true
          text: "Schedule"
          color: Style.m3onSurface; font.family: Style.menuSans; font.pixelSize: Style.typeBody; font.weight: Font.Medium
        }
        // Fixed times or sunset → sunrise (offline, from the time zone; asahi-nightlight schedule sun).
        Menu.MenuSegmented {
          visible: root.schedule !== "" || sendSchedule.running
          model: [{ label: "Times" }, { label: "Sun" }]
          current: root.sunMode ? 1 : 0
          onActivated: i => {
            if (i === 1) { sendSchedule.stop(); Quickshell.execDetached([root.binDir + "/asahi-nightlight", "schedule", "sun"]) }
            else sendSchedule.restart()
          }
        }
        Menu.MenuSwitch {
          checked: root.schedule !== ""
          onToggled: {
            if (root.schedule !== "") { sendSchedule.stop(); Quickshell.execDetached([root.binDir + "/asahi-nightlight", "schedule", "off"]) }
            else if (sendSchedule.running) sendSchedule.stop()   // on, then off again before the send
            else sendSchedule.restart()
          }
        }
      }
      RowLayout {
        visible: root.schedule !== "" || sendSchedule.running
        Layout.fillWidth: true
        Layout.minimumHeight: 30   // the steppers' height: sun mode has none, the popup keeps its size
        spacing: 4
        Text {
          text: root.sunMode ? "Sunset" : "From"
          color: Style.m3onSurfaceVariant; font.family: Style.menuSans; font.pixelSize: Style.typeCaption
        }
        TimeStep { which: "from" }
        Item { Layout.fillWidth: true }
        Text {
          text: root.sunMode ? "Sunrise" : "To"
          color: Style.m3onSurfaceVariant; font.family: Style.menuSans; font.pixelSize: Style.typeCaption
        }
        TimeStep { which: "to" }
      }

      RowLayout {
        Layout.fillWidth: true
        spacing: 6
        Repeater {
          model: [["Candle", 1500], ["Warm", 2500], ["Soft", 4000]]
          Menu.MenuPill {
            required property var modelData
            label: modelData[0]
            selected: root.shown === modelData[1]
            onClicked: root.setTemp(modelData[1])
          }
        }
        Item { Layout.fillWidth: true }
        Menu.MenuPill {
          icon: "󰐥"; label: "Off"; fg: Style.orange
          onClicked: { send.stop(); Quickshell.execDetached([root.binDir + "/asahi-nightlight", "toggle"]); root.close() }
        }
      }
    }
  }
}
