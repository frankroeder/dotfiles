import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.SystemTray
import "../../../"
import "tray_model.js" as Tray

// System tray with a capped width. Any app can add a tray icon, and on the notched
// panel a growing tray reflows the strip into the camera — so the bar shows at most
// `maxInline` icons and puts the rest behind a "+N" pill that opens TrayPanel
// downward (space beside the cutout is scarce, space under the bar is free).
// With 1-3 items there is no extra chrome at all. Pinned ids take the slots first;
// hidden ids leave; a Passive icon is not a slot and not a row. Ctrl+right-click an
// icon opens that list when nothing is overflowing yet.
Item {
  id: root

  property int maxInline: 3
  // BarHost: false when not even one icon / the "+N" pill fits beside the notch.
  property bool shown: true
  property int barHeight: Style.barHeight
  property var trayScreen: null
  property var barHost: null
  property var trayState: ({ pinned: [], hidden: [] })

  readonly property string trayStatePath: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/asahi/tray.json"
  readonly property var items: SystemTray.items.values
  readonly property var slots: Tray.inlineItems(root.items, root.trayState.pinned, root.trayState.hidden, root.maxInline, Status.Passive)
  readonly property var overflow: Tray.overflowItems(root.items, root.trayState.pinned, root.trayState.hidden, root.maxInline, Status.Passive)
  readonly property int overflowCount: root.overflow.length
  readonly property int hiddenCount: (root.trayState.hidden || []).length
  // Only the icons behind "+N": an inline icon carries its own dot.
  readonly property bool attention: root.overflow.some(i => i.status === Status.NeedsAttention)

  function saveTray(next) {
    root.trayState = next
    trayFile.setText(JSON.stringify({ pinned: next.pinned || [], hidden: next.hidden || [] }) + "\n")
  }
  function togglePin(id) { root.saveTray(Tray.togglePin(root.trayState, id)) }
  function toggleHide(id) { root.saveTray(Tray.toggleHide(root.trayState, id)) }

  FileView {
    id: trayFile
    path: root.trayStatePath
    blockLoading: true
    printErrors: false
    onLoaded: {
      try {
        const d = JSON.parse(text || "")
        if (d && (d.pinned || d.hidden)) root.trayState = { pinned: d.pinned || [], hidden: d.hidden || [] }
      } catch (e) {}
    }
  }

  implicitWidth: strip.implicitWidth
  implicitHeight: Style.barHeight
  visible: root.items.length > 0 && root.shown

  Row {
    id: strip
    anchors.verticalCenter: parent.verticalCenter
    spacing: 2

    Repeater {
      // ScriptModel keeps existing slots: a JS array rebuilt (and re-animated) every icon on any change.
      model: ScriptModel { values: root.slots }

      delegate: Item {
        id: slot
        required property var modelData
        width: Style.barIconSlot
        height: Style.barHeight

        readonly property bool needsAttention: slot.modelData.status === Status.NeedsAttention

        // Pops in place; omarchy's drawer slides the whole strip sideways instead. Not at shell start / reload (the bar's
        // first second, `chipAnim`): every icon popped in as the items registered.
        Component.onCompleted: if (!root.barHost || root.barHost.chipAnim) slotPop.start()
        ParallelAnimation {
          id: slotPop
          NumberAnimation { target: slot; property: "opacity"; from: 0; to: 1; duration: 180 }
          NumberAnimation { target: slot; property: "scale"; from: 0.5; to: 1; duration: 180; easing.type: Easing.OutBack }
        }

        HoverTint { down: iconMouse.pressed; lit: iconMouse.containsMouse }

        TrayIcon {
          id: iconImage
          anchors.centerIn: parent
          // 18 px: the bar's glyphs are ~14 px of ink; app icons fill their square.
          width: 18
          height: 18
          icon: slot.modelData.icon
          ink: root.barHost ? root.barHost.barForeground : Style.barStripText
        }

        // Here the icon is the only identifier, so a broken one falls back to an initial.
        Text {
          anchors.centerIn: parent
          visible: !iconImage.ready
          text: String(slot.modelData.title || slot.modelData.id || "?").charAt(0).toUpperCase()
          font.family: Style.fontFamily
          font.pixelSize: Style.barFontBody
          color: Style.textMuted
        }

        // SNI's NeedsAttention, which the bar used to discard. A dot, not a colour wash
        // over the app's own icon. Static: a pulse redraws the bar every frame.
        Rectangle {
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Style.barChipInset
          width: 4
          height: 4
          radius: 2
          color: Style.orange
          visible: slot.needsAttention
        }

        MouseArea {
          id: iconMouse
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
          hoverEnabled: true

          onClicked: (mouse) => {
            // The bar spans its screen: window x = screen x.
            // Ctrl+right-click opens the pin / hide list (the +N chip is absent while everything fits).
            if (mouse.button === Qt.RightButton && (mouse.modifiers & Qt.ControlModifier)) {
              if (root.barHost) root.barHost.openPanel = "tray"
              return
            }
            if (mouse.button === Qt.RightButton || slot.modelData.onlyMenu)
              trayMenu.openFor(slot.modelData, slot.mapToItem(null, slot.width / 2, 0).x, root.barHeight + 6)
            else if (mouse.button === Qt.MiddleButton)
              slot.modelData.secondaryActivate()
            else
              slot.modelData.activate()
          }
        }

        // The tray's only text: which app an icon belongs to.
        TooltipWindow {
          target: slot
          barHeight: root.barHeight
          text: String(slot.modelData.tooltipTitle || slot.modelData.title || "")
          show: iconMouse.containsMouse
        }
      }
    }

    // A count, not a chevron: it says how many are hidden, and it only exists when
    // there is something to hide.
    Rectangle {
      width: overflowText.implicitWidth + 10
      height: 22
      anchors.verticalCenter: parent.verticalCenter
      radius: Style.radiusSm
      // Stay visible while the panel is open: overflow can drop to 0 meanwhile, and this chip closes it.
      visible: root.overflowCount > 0 || root.hiddenCount > 0 || trayPanel.shouldShow
      color: (overflowMouse.containsMouse || trayPanel.shouldShow) ? Style.barStripHover : "transparent"
      border.width: 1
      border.color: root.attention ? Style.orange : Style.barBorder
      Behavior on color { ColorAnimation { duration: Style.menuStateMs } }

      Text {
        id: overflowText
        anchors.centerIn: parent
        text: root.overflowCount > 0 ? "+" + root.overflowCount : "+" + root.hiddenCount
        font.family: Style.fontFamily
        font.pixelSize: Style.barFontCaption
        color: root.attention ? Style.orange : Style.textMuted
      }

      MouseArea {
        id: overflowMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: if (root.barHost) root.barHost.togglePanel("tray")
        onContainsMouseChanged: if (root.barHost) root.barHost.chipHovered("tray", containsMouse)
      }
    }
  }

  TrayPanel {
    id: trayPanel
    barHost: root.barHost
    trayHost: root
    trayItems: Tray.manageItems(root.items, Status.Passive)
    pinnedIds: root.trayState.pinned
    hiddenIds: root.trayState.hidden
    panelScreen: root.trayScreen
    barWindow: root.QsWindow.window
    barHeight: root.barHeight
    trayMenu: trayMenu
  }
  TrayMenu {
    id: trayMenu
    screenRef: root.trayScreen
    barWindow: root.QsWindow.window
  }
}
