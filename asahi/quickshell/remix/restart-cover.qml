import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// A still of each screen while asahi-restart-quickshell swaps the shell.
// Clicks pass through (empty input mask). The script writes the socket once
// the new shell is launched; the still fades. 4 s after the stills are up,
// or 2 s if a screen never captures, it fades anyway so a restart cannot
// leave the desktop frozen.
ShellRoot {
  id: root

  property real coverOpacity: 1
  property bool leaving: false

  function go() {
    if (root.leaving) return
    root.leaving = true
    reveal.start()
  }

  NumberAnimation {
    id: reveal
    target: root
    property: "coverOpacity"
    to: 0
    duration: 420
    easing.type: Easing.OutCubic
    onFinished: Qt.quit()
  }

  Variants {
    id: covers
    model: Quickshell.screens

    PanelWindow {
      required property var modelData
      readonly property bool captured: still.hasContent

      screen: modelData
      color: "transparent"
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      mask: Region {}
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      WlrLayershell.namespace: "asahi-restart-cover"

      ScreencopyView {
        id: still
        anchors.fill: parent
        captureSource: modelData
        paintCursor: false
        opacity: root.coverOpacity
      }
    }
  }

  SocketServer {
    id: held
    active: covers.instances.length > 0 && covers.instances.every(cover => cover.captured)
    path: Quickshell.env("XDG_RUNTIME_DIR") + "/asahi-restart-cover.sock"
    onActiveChanged: if (active) { giveUp.stop(); failsafe.start() }
    handler: Socket {
      parser: SplitParser { onRead: root.go() }
    }
  }

  Timer { id: giveUp; interval: 2000; running: true; onTriggered: if (!held.active) Qt.quit() }
  Timer { id: failsafe; interval: 4000; onTriggered: root.go() }
}
