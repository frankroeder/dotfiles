import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import "../../../"
import "../../menu" as Menu

// An app's tray menu in the shell's own look (idea: caelestia's TrayMenu) instead of the GTK-styled QMenu that
// item.display() / QsMenuAnchor showed: rows on the popup surface, hairline separators, a check mark column, the app's
// icons, submenus opened in place with a Back row (Esc goes back, then closes; three levels deep). One per bar (SystemTray): the inline
// icons and TrayPanel's menu button open it. Its own focus grab whitelists the bar and the panel beneath.
PanelWindow {
  id: root

  property var screenRef: null
  property var barWindow: null
  property var extraWindow: null   // TrayPanel while it stays open beneath
  property real menuX: 0           // screen x the menu centres on
  property real menuY: 0           // screen y of its top edge
  property bool shown: false
  // The item's menu, then each submenu opened in place (Back pops one). One opener per level keeps every parent
  // referenced: re-pointing a single opener released the parent menu, and with it the submenu entry (empty list).
  property var levels: []
  signal menuClosed()
  signal manageRequested()   // the last row, from a bar icon: SystemTray opens the pin / hide list

  function openFor(item, x, y, extra) {
    if (!item || !item.menu) return
    root.extraWindow = extra || null
    root.levels = [item.menu]
    root.tallest = 0
    root.menuX = x
    root.menuY = y
    root.shown = true
    popOut.stop(); popIn.restart()
  }
  function close() {
    if (!root.shown) return
    root.shown = false
    popIn.stop(); popOut.restart()   // its rows stay for the exit; dropped once it ran
    root.menuClosed()
  }
  // A level change glides the card's height (end-4), the new rows fade in. The window keeps the tallest level of this
  // open and never shrinks while shown: its late shrink (after the glide) drew one stretched frame and a grey blur
  // band under the card for ~130 ms. Input reaches the card only (mask).
  property real tallest: 0
  function glideStart() {
    root.tallest = Math.max(root.tallest, card.height)
    if (root.shown && !Style.reduceMotion) levelIn.restart()
  }
  function back() { root.glideStart(); root.levels = root.levels.slice(0, -1) }
  function activate(entry) {
    if (!entry || entry.isSeparator || !entry.enabled) return
    if (entry.hasChildren) { if (root.levels.length < 3) { root.glideStart(); root.levels = root.levels.concat([entry]) } return }
    entry.triggered()
    root.close()
  }
  // DBusMenu mnemonics: "_Quit" → "Quit", "__" → "_".
  function label(t) { return String(t || "").replace(/__/g, "\u0001").replace(/_/g, "").replace(/\u0001/g, "_") }

  QsMenuOpener { id: o0; menu: root.levels[0] || null }
  QsMenuOpener { id: o1; menu: root.levels[1] || null }
  QsMenuOpener { id: o2; menu: root.levels[2] || null }
  readonly property var current: root.levels.length > 0 ? [o0, o1, o2][root.levels.length - 1] : null
  // Any entry of this level with an icon: every label starts past the icon slot (they stood 24 px apart).
  readonly property bool iconSlot: !!root.current && (root.current.children.values || []).some(e => !!e && !!e.icon)
  // The app quit (its menu went with it): no empty card holding the grab.
  Connections {
    target: o0
    function onMenuChanged() { if (root.shown && !o0.menu) root.close() }
  }

  // Mapped until the exit has faded the card (`|| popOut.running` unmapped it for a frame: Hyprland's fade ghosted it).
  visible: root.shown || card.opacity > 0
  screen: root.screenRef
  color: "transparent"
  focusable: true
  exclusionMode: ExclusionMode.Ignore
  anchors { top: true; left: true }
  margins {
    top: Math.round(root.menuY)
    left: Math.round(Math.max(8, Math.min((root.screenRef ? root.screenRef.width : 1920) - root.implicitWidth - 8,
      root.menuX - root.implicitWidth / 2)))
  }
  implicitWidth: 260
  implicitHeight: Math.max(root.tallest, card.implicitHeight)
  mask: Region { item: card }
  WlrLayershell.namespace: "quickshell-tray-menu"
  WlrLayershell.layer: WlrLayer.Overlay

  HyprlandFocusGrab {
    windows: root.extraWindow ? [root, root.barWindow, root.extraWindow] : [root, root.barWindow]
    active: root.shown
    onCleared: root.close()
  }
  Shortcut {
    enabled: root.shown
    sequences: ["Escape"]
    context: Qt.ApplicationShortcut
    onActivated: root.levels.length > 1 ? root.back() : root.close()
  }
  Menu.MenuPopIn { id: popIn; target: card }
  Menu.MenuPopOut { id: popOut; target: card; onStopped: if (!root.shown) root.levels = [] }

  Menu.MenuPopupCard {
    id: card
    width: parent.width
    implicitHeight: col.implicitHeight + 12
    height: implicitHeight
    // Only a level change glides (levelIn runs from glideStart): rows arriving after the open, or a live menu update, snap.
    Behavior on height { enabled: levelIn.running || glide.running; Menu.MenuAnim { id: glide; effects: true } }
    clip: true
    transformOrigin: Item.Top
    NumberAnimation { id: levelIn; target: col; property: "opacity"; from: 0; to: 1; duration: Style.menuAnimMs }

    Column {
      id: col
      x: 6; y: 6
      width: parent.width - 12

      component EntryRow: Item {
        id: row
        property string mark: ""
        property string icon: ""
        property string text: ""
        property bool active: true
        property bool sub: false
        signal clicked()
        width: col.width
        height: 30
        Rectangle {
          anchors.fill: parent
          radius: Style.radiusSm
          color: ma.containsMouse && row.active ? Style.m3stateHover : "transparent"
        }
        Text {
          id: markText
          x: 8; width: 16
          anchors.verticalCenter: parent.verticalCenter
          text: row.mark
          color: Style.m3primary
          font.family: Style.fontMono; font.pixelSize: Style.typeBody
        }
        Image {
          id: iconImg
          x: 28; width: 16; height: 16
          anchors.verticalCenter: parent.verticalCenter
          visible: row.icon !== "" && status === Image.Ready
          source: row.icon
          sourceSize: Qt.size(32, 32)
          fillMode: Image.PreserveAspectFit
        }
        Text {
          anchors.left: root.iconSlot ? iconImg.right : markText.right
          anchors.leftMargin: root.iconSlot ? 8 : 4
          anchors.right: chevron.left
          anchors.verticalCenter: parent.verticalCenter
          text: row.text
          textFormat: Text.PlainText   // app strings
          elide: Text.ElideRight
          color: row.active ? Style.m3onSurface : Style.m3onSurfaceVariant
          opacity: row.active ? 1 : 0.6
          font.family: Style.fontUi; font.pixelSize: Style.typeLead
        }
        Text {
          id: chevron
          anchors.right: parent.right; anchors.rightMargin: 8
          anchors.verticalCenter: parent.verticalCenter
          text: row.sub ? "󰅂" : ""
          color: Style.m3onSurfaceVariant
          font.family: Style.fontMono; font.pixelSize: Style.typeBody
        }
        MouseArea {
          id: ma
          anchors.fill: parent
          hoverEnabled: true
          enabled: row.active
          cursorShape: Qt.PointingHandCursor
          onClicked: row.clicked()
        }
      }

      EntryRow { visible: root.levels.length > 1; mark: "󰁍"; text: "Back"; onClicked: root.back() }

      Repeater {
        model: root.current ? root.current.children : []
        delegate: Item {
          id: entry
          required property var modelData
          width: col.width
          height: entry.modelData.isSeparator ? 9 : entryRow.height
          Rectangle {
            visible: entry.modelData.isSeparator
            anchors.verticalCenter: parent.verticalCenter
            x: 8; width: parent.width - 16; height: 1
            color: Style.menuHairline
          }
          EntryRow {
            id: entryRow
            visible: !entry.modelData.isSeparator
            mark: entry.modelData.checkState === Qt.Checked ? "󰄬" : ""
            icon: entry.modelData.icon || ""
            text: root.label(entry.modelData.text)
            active: entry.modelData.enabled
            sub: entry.modelData.hasChildren
            onClicked: root.activate(entry.modelData)
          }
        }
      }

      // Not from TrayPanel (it is that list) and not in a submenu. Ctrl+right-click never got here: the bar has no
      // keyboard focus, so Hyprland sends it no modifiers.
      Item {
        visible: manageRow.visible
        width: col.width; height: 9
        Rectangle { anchors.verticalCenter: parent.verticalCenter; x: 8; width: parent.width - 16; height: 1; color: Style.menuHairline }
      }
      EntryRow {
        id: manageRow
        visible: !root.extraWindow && root.levels.length === 1
        text: "Pin or hide icons…"
        onClicked: { root.close(); root.manageRequested() }
      }
    }
  }
}
