import QtQuick
import "../BarModel.js" as BarModel
import "../../../"

// A tray app's icon. Mono icons (grey / white panel icons made for a dark panel) take `ink`, so they read on a light bar
// too; colourful ones keep their colours (shaders/tray_mono.frag decides per icon). No layer: the Image is the texture.
Item {
  id: root
  property string icon: ""
  property color ink: Style.barStripText
  readonly property bool ready: img.status === Image.Ready

  Image {
    id: img
    anchors.fill: parent
    source: BarModel.trayIcon(root.icon)
    fillMode: Image.PreserveAspectFit
    smooth: true
    visible: false
  }
  ShaderEffect {
    anchors.centerIn: parent
    width: img.paintedWidth
    height: img.paintedHeight
    visible: root.ready
    property variant source: img
    property color ink: root.ink
    fragmentShader: Qt.resolvedUrl("shaders/tray_mono.frag.qsb")
  }
}
