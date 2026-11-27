import QtQuick
import Quickshell
import Quickshell.Hyprland
import "../../../"
import "../../menu" as Menu
import "../BarModel.js" as BarModel
import "../../../services" as Services

// Media chip popup: the shared MediaCard (the launcher's Media pane shows the same card). Hangs under
// the chip, left-aligned to it. Esc / click outside closes.
PopupWindow {
  id: root

  property var barHost: null
  property bool panelOpen: false
  readonly property var p: Services.Players.active

  readonly property bool isOpen: root.panelOpen && root.p !== null
  visible: root.isOpen || card.opacity > 0
  color: "transparent"
  anchor.edges: Edges.Bottom | Edges.Left
  anchor.gravity: Edges.Bottom | Edges.Right
  anchor.margins.bottom: -BarModel.popupDrop(root.barHost ? root.barHost.height : Style.barHeight, Style.barHeight)  // negative = below
  implicitWidth: 680
  // Room for the lyrics strip whenever it can show: the card grows into it (masked, clicks pass) instead of the
  // window resizing in one frame.
  implicitHeight: card.implicitHeight + (Services.Lyrics.available ? card.lyricsH * (1 - card.lyricsT) : 0)
  mask: Region { item: card }

  function close() { if (root.barHost && root.barHost.openPanel === "media") root.barHost.openPanel = "" }

  onIsOpenChanged: if (root.isOpen) { popOut.stop(); popIn.restart() } else { popIn.stop(); popOut.restart() }
  Menu.MenuPopIn { id: popIn; target: card }
  Menu.MenuPopOut { id: popOut; target: card }
  // Nothing left to show (player closed): drop the flag so the next track does not pop it open.
  onPChanged: if (!root.p) root.close()

  // Shared cava only while the ring is on screen and something plays.
  readonly property bool cavaWanted: root.visible && Services.Players.isPlaying
  onCavaWantedChanged: Services.Cava.hold(root, root.cavaWanted)
  Component.onDestruction: Services.Cava.hold(root, false)

  // Armed once the popup is mapped: armed at show time its surface was not whitelisted yet, and every
  // click inside closed it (no button in a bar popup worked).
  Timer { id: grabArm; interval: 150; running: root.isOpen }
  HyprlandFocusGrab {
    windows: [root, root.anchor.window]
    active: root.isOpen && !grabArm.running
    onCleared: root.close()
  }
  Shortcut {
    enabled: root.isOpen
    sequences: ["Escape"]
    context: Qt.ApplicationShortcut
    onActivated: root.close()
  }

  MediaCard {
    id: card
    opacity: 0   // the pop-in fades it in; `visible` holds until the exit faded it
    anchors { left: parent.left; right: parent.right; top: parent.top }
    height: implicitHeight
    live: root.visible
    cavaOn: root.cavaWanted
    border.color: Style.popupBorder
    border.width: Style.popupBorderWidth
    transformOrigin: Item.TopLeft
  }
}
