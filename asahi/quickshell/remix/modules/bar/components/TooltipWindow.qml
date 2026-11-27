import Quickshell
import QtQuick
import "../../../"
import "../../menu" as Menu
import "../BarModel.js" as BarModel
import "../tooltip_warm.js" as Warm

// Bar tooltip: shows after a 470 ms hover, at once while another is open or hid < 600 ms ago (moving along the tray);
// enters / leaves like every popup card (MenuPopIn / MenuPopOut from the bar). Popup text tokens.
PopupWindow {
  id: root

  property Item target: null
  property string text: ""
  property int maxWidth: 420
  property int pad: 10
  property bool show: false
  property int barHeight: Style.barHeight

  property bool shown: false
  onShowChanged: {
    if (root.show) {
      if (Warm.warm()) root.shown = true
      else delay.restart()
    } else {
      delay.stop()
      root.shown = false
    }
  }
  onShownChanged: {
    if (root.shown) { Warm.opened(); popOut.stop(); popIn.restart() } else { Warm.hid(); popIn.stop(); popOut.restart() }
  }
  Component.onDestruction: if (root.shown) Warm.hid()
  Timer { id: delay; interval: 470; onTriggered: root.shown = true }

  // Mapped (still transparent) from the hover on: a surface maps in 50–80 ms, which ate the first third of the fade.
  visible: (root.show || root.shown || tip.opacity > 0) && text.length > 0
  color: "transparent"

  anchor.item: target
  anchor.edges: Edges.Bottom
  anchor.margins.bottom: -BarModel.popupDrop(barHeight, Style.barHeight)  // negative = below

  implicitWidth: Math.min(textItem.paintedWidth + pad * 2, maxWidth)
  implicitHeight: textItem.paintedHeight + pad * 2

  Menu.MenuPopIn { id: popIn; target: tip }
  Menu.MenuPopOut { id: popOut; target: tip }
  Item {
    id: tip
    anchors.fill: parent
    transformOrigin: Item.Top
    opacity: 0   // mapped (transparent) from the hover on; the pop-in fades it in

    Menu.MenuPopupCard {
      anchors.fill: parent
      opacity: 1   // the wrapper fades
      radius: Style.menuRadiusMd   // ~36 px tall: Lg read as a pill
    }

    Text {
      id: textItem
      x: root.pad
      y: root.pad
      textFormat: Text.PlainText
      text: root.text
      font.family: Style.fontUi
      font.pixelSize: Style.typeBody
      color: Style.menuInk
      wrapMode: Text.Wrap
      width: root.maxWidth - root.pad * 2
    }
  }
}
