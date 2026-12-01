import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import "../../"

// Reboot / power-off cover (idea: omarchy ShutdownCover): once asahi-session has closed the windows, every screen fades
// to black with the Aurora logo where Plymouth draws it next (256 device px on the Retina panel, 128 on externals,
// centred on the whole output), so the desktop never flashes back before the boot splash. `lift` = the power-off was
// refused (its card must show); 15 s failsafe, the desktop is never left covered.
Scope {
  id: root

  property bool active: false
  property real cover: 0

  function lift() {
    fadeIn.stop()
    failsafe.stop()
    root.active = false
    root.cover = 0
  }
  IpcHandler {
    target: "shutdown"
    function fade(): void {
      root.active = true
      fadeIn.restart()
      failsafe.restart()
    }
    function lift(): void { root.lift() }
  }
  NumberAnimation {
    id: fadeIn
    target: root; property: "cover"; from: 0; to: 1
    duration: Math.round((Style.reduceMotion ? 100 : 400) * Style.motionScale)
    easing.type: Easing.OutCubic
  }
  Timer { id: failsafe; interval: 15000; onTriggered: root.lift() }

  Variants {
    model: root.active ? Quickshell.screens : []
    PanelWindow {
      required property var modelData
      screen: modelData
      color: "transparent"   // the black fades in, the surface itself never flashes
      exclusionMode: ExclusionMode.Ignore
      anchors { top: true; bottom: true; left: true; right: true }
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.namespace: "asahi-shutdown"

      Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: root.cover
        // Plymouth's PNG is an opaque black square: shown once the black is (else a dark box crosses the desktop).
        Image {
          readonly property int px: String(modelData.name).startsWith("eDP") ? 256 : 128
          visible: root.cover >= 1
          anchors.centerIn: parent
          width: px / Screen.devicePixelRatio
          height: width
          source: "file:///usr/share/plymouth/themes/aurora/aurora-logo-" + px + ".png"
        }
      }
      MouseArea { anchors.fill: parent; acceptedButtons: Qt.NoButton; cursorShape: Qt.BlankCursor }
    }
  }
}
