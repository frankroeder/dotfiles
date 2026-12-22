import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Hyprland
import QtQuick
import QtQuick.Layouts
import "../menu" as Menu
import "../../"
import "../../services" as Services
import "region_geom.js" as Geom

// Region picker: slurp's job in the shell's look (pass-5 F13 mock). `asahi-region-pick` (asahi-capture-region's first
// try; slurp stays the fallback) calls IPC `region pick <mode> <fifo>`: an Overlay layer per screen while picking —
// none otherwise, nothing runs hidden —, the outside dimmed (crust 0.35, no blur), the window under the pointer outlined
// with its own rounding + name, click takes it, a drag draws a region (W × H under the corner) taken on release, Space =
// the display, Enter = what is outlined, Esc / right click = cancel; Tab or another chip's key (its keycaps) = that chip. The geometry ("X,Y WxH",
// global px; empty = cancelled) goes to <fifo> once the layer is gone (grim must not see it). A chip other than the
// caller's answers empty and runs that capture itself with ASAHI_SHOT_GEOMETRY (asahi-region-pick passes it on).
Scope {
  id: root

  property string binDir: Quickshell.env("HOME") + "/.dotfiles/asahi/bin"   // a harness points it at a copy
  property bool active: false
  property string caller: "shot"     // the capture that asked
  property string mode: "shot"       // the chip shown (Tab)
  property string fifo: ""
  property var pointerWin: null      // the screen under the pointer (Space, Enter, the toolbar)
  property int rounding: 10          // Hyprland decoration:rounding, general:border_size (read at the first pick)
  property int border: 2
  property bool hyprRead: false
  property string answer: ""
  property string chosen: ""

  readonly property var modes: [
    { key: "shot", label: "Shot", keys: ["F11"], hint: "Save + copy", cmd: ["asahi-cmd-screenshot", "smart"] },
    { key: "clip", label: "Clip", keys: ["Ctrl", "Shift", "F11"], hint: "Copy only", cmd: ["asahi-cmd-screenshot", "smart", "--clip"] },
    { key: "ocr", label: "OCR", keys: ["Shift", "F11"], hint: "Copy the text", cmd: ["asahi-cmd-ocr"] },
    { key: "qr", label: "QR", keys: ["Ctrl", "F11"], hint: "Read the code", cmd: ["asahi-cmd-qr"] },
    { key: "record", label: "Record", keys: ["Alt", "F11"], hint: "Record it", cmd: ["asahi-cmd-record", "region"] }
  ].filter(m => m.key !== "record" || !Services.Recorder.running)   // asahi-cmd-record toggles: it would stop the take
  readonly property var current: root.modes.find(m => m.key === root.mode) || root.modes[0]

  function pick(mode, fifo) {
    if (root.active) {   // the key again = cancel (slurp: a second run); another chip's key = that chip (Tab's path)
      if (mode !== root.mode && root.modes.some(m => m.key === mode)) root.mode = mode
      else root.finish("")
      return "cancelled"
    }
    if (answerLater.running) return "cancelled"                  // the last answer is still pending
    root.caller = root.modes.some(m => m.key === mode) ? mode : "shot"
    root.mode = root.caller
    root.fifo = fifo
    root.pointerWin = null
    Hyprland.refreshToplevels()
    if (!root.hyprRead) hyprOpts.running = true
    root.active = true
    return "ok"
  }
  // Unmap first, answer 50 ms later: the caller's grim runs on the answer.
  function finish(geo) {
    if (!root.active) return
    root.answer = geo
    root.chosen = root.current.key   // Record may have left the chips mid-pick (a take started)
    root.active = false
    answerLater.restart()
  }
  Timer {
    id: answerLater
    interval: 50
    onTriggered: {
      const other = root.answer !== "" && (root.chosen !== root.caller || !root.fifo)
      if (root.fifo) {
        reply.command = ["timeout", "2", "sh", "-c", "[ -p \"$2\" ] && printf '%s\\n' \"$1\" > \"$2\"", "sh", other ? "" : root.answer, root.fifo]
        reply.running = true
      }
      if (other) {
        const cmd = root.modes.find(m => m.key === root.chosen).cmd
        Quickshell.execDetached(["env", "ASAHI_SHOT_GEOMETRY=" + root.answer, root.binDir + "/" + cmd[0]].concat(cmd.slice(1)))
      }
    }
  }
  Process { id: reply }
  Process {
    id: hyprOpts
    command: ["sh", "-c", "hyprctl getoption decoration:rounding -j; hyprctl getoption general:border_size -j"]
    stdout: StdioCollector {
      onStreamFinished: {
        const v = (text.match(/"int":\s*-?\d+/g) || []).map(s => parseInt(s.split(":")[1]))
        if (v.length === 2) { root.rounding = v[0]; root.border = v[1]; root.hyprRead = true }
      }
    }
  }

  // asahi-region-pick; by hand: qs -c remix ipc --any-display call region pick ocr ""   (no fifo = run the chip's capture)
  IpcHandler {
    target: "region"
    function pick(mode: string, fifo: string): string { return root.pick(mode, fifo) }
    // fifo: that pick only (a stale asahi-region-pick after a qs restart must not close a newer one); "" = any.
    function cancel(fifo: string): string {
      if (!root.active || fifo !== "" && fifo !== root.fifo) return ""
      root.finish("")
      return "cancelled"
    }
  }

  // Capture chip: label + its key after Super (bindings.lua), filled while it is the mode.
  component Chip: Rectangle {
    id: chip
    required property var modelData
    readonly property bool on: root.mode === chip.modelData.key
    implicitWidth: chipRow.implicitWidth + 16
    implicitHeight: 30
    radius: Style.menuRadiusSm
    color: chip.on ? Style.m3primaryContainer : chipMouse.containsMouse ? Style.m3stateHover : "transparent"
    border.width: chip.on ? 1 : 0
    border.color: Style.m3primary
    RowLayout {
      id: chipRow
      anchors.centerIn: parent
      spacing: 4
      Text {
        Layout.rightMargin: 4
        text: chip.modelData.label
        color: chip.on ? Style.m3primary : Style.menuInk
        font.family: Style.fontUi; font.pixelSize: Style.typeBody; font.weight: chip.on ? Font.DemiBold : Font.Normal
      }
      Repeater {
        model: chip.modelData.keys
        Menu.MenuKeycap { required property string modelData; key: modelData; fontScale: 0.9 }
      }
    }
    MouseArea { id: chipMouse; anchors.fill: parent; hoverEnabled: true; onClicked: root.mode = chip.modelData.key }
  }
  component Hint: RowLayout {
    id: hint
    property string cap: ""
    property string label: ""
    spacing: 5
    Menu.MenuKeycap { visible: hint.cap !== ""; key: hint.cap; fontScale: 0.85 }
    Text {
      text: hint.label
      color: Style.menuInkMuted
      font.family: Style.fontUi; font.pixelSize: Style.typeCaption + 1
    }
  }

  Variants {
    model: root.active ? Quickshell.screens : []

    PanelWindow {
      id: win
      required property var modelData
      screen: modelData
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      color: "transparent"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.namespace: "asahi-region"   // rules.lua: no_anim (a fade would reach grim), no blur
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

      readonly property int sw: win.modelData.width
      readonly property int sh: win.modelData.height
      readonly property var mon: Hyprland.monitorFor(win.modelData)
      readonly property var rects: {
        const ws = win.mon && win.mon.activeWorkspace ? win.mon.activeWorkspace.id : -1
        const clients = (Hyprland.toplevels.values || []).map(t => {
          const o = t.lastIpcObject || {}
          const de = o.class ? DesktopEntries.heuristicLookup(o.class) : null
          return Object.assign({}, o, { name: de ? de.name : o.class })
        })
        return Geom.windowRects(clients, ws, win.modelData.x, win.modelData.y, win.sw, win.sh)
      }
      property real px: -1
      property real py: -1
      property real pressX: 0
      property real pressY: 0
      property bool down: false
      readonly property bool dragging: win.down && !Geom.isClick(win.pressX, win.pressY, win.px, win.py)
      // Only under the pointer: a screen it left keeps its last px / py.
      readonly property var hovered: win.dragging || root.pointerWin !== win ? null : Geom.windowAt(win.rects, win.px, win.py)
      readonly property var sel: win.dragging ? Geom.dragRect(win.pressX, win.pressY, win.px, win.py, win.sw, win.sh) : win.hovered
      // The undimmed hole: a window keeps its border in the light.
      readonly property var hole: !win.sel ? ({ x: 0, y: 0, w: 0, h: 0 })
        : win.dragging ? win.sel
        : ({ x: win.sel.x - root.border, y: win.sel.y - root.border, w: win.sel.w + 2 * root.border, h: win.sel.h + 2 * root.border })
      readonly property bool showBar: root.pointerWin === win
        || (!root.pointerWin && win.mon === Hyprland.focusedMonitor)

      function take(r) { if (r && r.w > 0 && r.h > 0) root.finish(Geom.slurp(r, win.modelData.x, win.modelData.y)) }
      function display() { return { x: 0, y: 0, w: win.sw, h: win.sh } }

      Item {
        id: keys
        anchors.fill: parent
        focus: true
        Keys.onPressed: e => {
          const w = root.pointerWin || win
          if (e.key === Qt.Key_Escape) root.finish("")
          else if (e.key === Qt.Key_Space) w.take(w.display())
          else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) w.take(w.sel || w.display())
          else if (e.key === Qt.Key_Tab) root.mode = Geom.cycle(root.modes.map(m => m.key), root.mode, 1)
          else if (e.key === Qt.Key_Backtab) root.mode = Geom.cycle(root.modes.map(m => m.key), root.mode, -1)
          else return
          e.accepted = true
        }

        // Four shades round the hole.
        readonly property color shade: Qt.alpha(Style.crust, 0.35)
        Rectangle { color: keys.shade; x: 0; y: 0; width: win.sw; height: win.hole.y }
        Rectangle { color: keys.shade; x: 0; y: win.hole.y + win.hole.h; width: win.sw; height: win.sh - y }
        Rectangle { color: keys.shade; x: 0; y: win.hole.y; width: win.hole.x; height: win.hole.h }
        Rectangle { color: keys.shade; x: win.hole.x + win.hole.w; y: win.hole.y; width: win.sw - x; height: win.hole.h }

        // Window: an accent ring over its own border, its corners; drag: an accent hairline.
        Rectangle {
          visible: !!win.sel
          x: win.hole.x; y: win.hole.y; width: win.hole.w; height: win.hole.h
          color: "transparent"
          radius: win.dragging ? 0 : root.rounding + root.border
          border.width: win.dragging ? 1 : root.border
          border.color: Style.accent
        }

        // Name over a window's top-left corner, W × H under a drag's bottom-right one.
        Rectangle {
          id: tag
          visible: !!win.sel
          readonly property var spot: win.sel ? Geom.tagPos(win.hole, tag.width, tag.height, win.sw, win.sh, 6, win.dragging,
            win.showBar && !win.dragging ? ({ x: bar.x, y: bar.y, w: bar.width, h: bar.height }) : null) : ({ x: 0, y: 0 })
          x: tag.spot.x; y: tag.spot.y
          width: tagRow.implicitWidth + 14
          height: tagRow.implicitHeight + 8
          radius: Style.menuRadiusXs
          color: Style.accent
          RowLayout {
            id: tagRow
            anchors.centerIn: parent
            spacing: 8
            Text {
              visible: !win.dragging
              text: win.sel ? (win.sel.name || win.sel.title || "Window") : ""
              textFormat: Text.PlainText
              color: Style.m3onPrimary
              font.family: Style.fontUi; font.pixelSize: Style.typeBody; font.weight: Font.DemiBold
            }
            Text {
              text: win.sel ? win.sel.w + " × " + win.sel.h : ""
              color: Style.m3onPrimary
              opacity: win.dragging ? 1 : 0.75
              font.family: Style.fontData; font.pixelSize: Style.typeBody; font.features: Style.fontTabular
            }
          }
        }

        MouseArea {
          anchors.fill: parent
          hoverEnabled: true
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          cursorShape: Qt.CrossCursor
          onPositionChanged: m => { win.px = m.x; win.py = m.y; root.pointerWin = win }
          onEntered: { root.pointerWin = win; win.px = mouseX; win.py = mouseY }   // outlined before the first move
          onPressed: m => {
            if (m.button === Qt.RightButton) return root.finish("")
            win.pressX = win.px = m.x; win.pressY = win.py = m.y; win.down = true
          }
          onReleased: m => {
            if (m.button !== Qt.LeftButton) return
            const r = win.dragging ? win.sel : (Geom.windowAt(win.rects, m.x, m.y) || win.display())
            win.down = false
            win.take(r)
          }
        }

        // Toolbar: the capture keys (Super + …), Tab steps the chips; out of the way while dragging.
        Item {
          anchors.fill: parent
          visible: win.showBar
          opacity: win.dragging ? 0 : 1
          Behavior on opacity { enabled: !Style.reduceMotion; NumberAnimation { duration: 120 } }
          Menu.MenuPopupCard {
            id: bar
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 32
            width: barCol.implicitWidth + 2 * Style.popupPad
            height: barCol.implicitHeight + 2 * Style.popupPad
            transformOrigin: Item.Bottom
            Component.onCompleted: popIn.restart()
            Menu.MenuPopIn { id: popIn; target: bar }
            MouseArea { anchors.fill: parent; hoverEnabled: true }   // no drag starts on the card
            ColumnLayout {
              id: barCol
              anchors.centerIn: parent
              spacing: 10
              RowLayout {
                spacing: 6
                Menu.MenuKeycap { key: "Super"; fontScale: 0.9 }
                Text { text: "+"; color: Style.menuInkMuted; font.family: Style.fontUi; font.pixelSize: Style.typeBody }
                Repeater { model: root.modes; Chip {} }
                Rectangle {
                  Layout.preferredWidth: 1; Layout.preferredHeight: 20; Layout.leftMargin: 4; Layout.rightMargin: 4
                  color: Style.menuHairline
                }
                Hint { cap: "Tab"; label: "mode" }
              }
              RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 14
                Text {
                  text: root.current.hint
                  color: Style.m3primary
                  font.family: Style.fontUi; font.pixelSize: Style.typeCaption + 1; font.weight: Font.DemiBold
                }
                Hint { label: "drag  region" }
                Hint { label: "click  window" }
                Hint { cap: "Space"; label: "display" }
                Hint { cap: "Enter"; label: "take" }
                Hint { cap: "Esc"; label: "cancel" }
              }
            }
          }
        }
      }
    }
  }
}
