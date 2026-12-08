import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import "../../"
import "../menu" as Menu
import "../../services" as Services

// Short now-playing card (idea: mel-edo Island showMediaPopup): cover, title and artist for 4 s, in the toast
// corner on the focused screen. Not a notification: nothing is written to the history. A toast already up
// pushes it down. The volume and brightness OSD stay at the bottom. Two triggers, one card, one switch:
// - a track change: Apple Music only (his call: browsers / video players do not announce tracks), once per track, only
//   while playing, not in the first 5 s after start, not over a fullscreen window;
// - a media key (asahi-media-control → `ipc call nowplaying key <action>`, idea: omarchy quattro #19556): any player.
//   next / previous wait ≤ 3 s for the new title (Chromium blanks MPRIS 200–400 ms between tracks), play-pause shows
//   the new state; a change that landed < 1 s before the IPC counts.
// Never while the launcher is open (its Media pane shows it). Click hides it.
// Off / on: Launcher › Actions › "Now-playing card" (~/.local/state/asahi/now-playing-card, "off" = off).
Scope {
  id: root

  property bool suppressed: false   // shell: the launcher is open
  property var notices: null        // NotificationCenter: corner, toast stack, history sheet. Read only.
  property bool enabled: true
  property bool shown: false
  property var cardScreen: null
  property string lastKey: ""
  property string kicker: "Now playing"
  property bool settled: false
  Timer { interval: 5000; running: true; onTriggered: { root.settled = true; root.lastKey = Services.Players.trackKey } }

  FileView {
    path: Quickshell.env("HOME") + "/.local/state/asahi/now-playing-card"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.enabled = text().trim() !== "off"
    onLoadFailed: root.enabled = true
  }

  // Metadata lands in pieces (title, then artist and art): wait for it to settle.
  // Inside onTrackKeyChanged read the player's own title: the sibling Players.title binding has not caught up there.
  Connections {
    target: Services.Players
    function onTrackKeyChanged() {
      settle.restart()
      if (!(Services.Players.active?.trackTitle)) return
      root.trackAt = Date.now()
      if (keyWait.running && root.keyAction !== "play-pause" && Services.Players.trackKey !== root.keyWas) Qt.callLater(root.keyCard)
    }
    function onIsPlayingChanged() {
      root.playAt = Date.now()
      if (keyWait.running && root.keyAction === "play-pause") Qt.callLater(root.keyCard)
    }
  }

  // Media keys.
  property string keyAction: ""
  property string keyWas: ""
  property double trackAt: 0
  property double playAt: 0
  Timer { id: keyWait; interval: 3000 }
  function keyed(action) {
    if (!root.enabled || root.suppressed) return
    root.keyAction = action
    root.keyWas = Services.Players.trackKey
    if (Date.now() - (action === "play-pause" ? root.playAt : root.trackAt) < 1000) Qt.callLater(root.keyCard)
    else keyWait.restart()
  }
  function keyCard() {
    keyWait.stop()
    if (!Services.Players.title) return
    root.lastKey = Services.Players.trackKey   // the track-change path must not show it a second time
    root.kicker = root.keyAction !== "play-pause" ? "Now playing" : Services.Players.isPlaying ? "Playing" : "Paused"
    root.present()
  }
  IpcHandler {
    target: "nowplaying"
    function key(action: string): void { root.keyed(action) }
  }
  Timer { id: settle; interval: 700; onTriggered: root.maybeShow() }

  function fullscreenFocused() {
    const c = (Services.BarData.hyprClients || []).find(w => w.focusHistoryID === 0)
    return !!c && (c.fullscreen || 0) > 0
  }
  function maybeShow() {
    const k = Services.Players.trackKey
    if (!root.settled || !k || k === root.lastKey) return
    root.lastKey = k
    const p = Services.Players.active
    if (!p || !Services.Players.appleMusic[p.dbusName]) return
    if (!root.enabled || root.suppressed || !Services.Players.isPlaying || !Services.Players.title || root.fullscreenFocused()) return
    root.kicker = "Now playing"
    root.present()
  }
  function present() {
    const mon = Hyprland.focusedMonitor
    root.cardScreen = (mon && Quickshell.screens.find(s => s.name === mon.name)) || Quickshell.screens[0]
    root.shown = true
    hide.restart()
  }
  Timer { id: hide; interval: 4000; onTriggered: root.shown = false }
  onSuppressedChanged: if (root.suppressed) root.shown = false
  // Same corner as the toasts. A right-hand bar popup sends that column to the left.
  readonly property string hangSide: {
    const n = root.notices
    const name = root.cardScreen ? root.cardScreen.name : ""
    return (n && name && n.popupSides && n.popupSides[name]) || ""
  }
  // Under a live deck. The history sheet owns this corner, so the card waits it out.
  readonly property int toastDrop: {
    const n = root.notices
    if (!n || n.historyVisible || n.toastScreen !== root.cardScreen || !(n.shownToasts && n.shownToasts.length)) return 6
    return 6 + (n.deckLayout ? n.deckLayout.height : 0) + 8
  }
  // Entry / exit follow `shown` (like the bar popups): restarted from the window's own onVisibleChanged, the pop-in
  // re-entered its visible binding and the card stayed up for good.
  onShownChanged: if (root.shown) { popOut.stop(); popIn.restart() } else { popIn.stop(); popOut.restart() }

  PanelWindow {
    visible: (root.shown || card.opacity > 0) && !(root.notices && root.notices.historyVisible) && !Services.BarData.saverUp
    screen: root.cardScreen
    color: "transparent"
    focusable: false
    // Same slot as the toast column: below the bar, not over the bottom OSD.
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: 0
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-nowplaying"
    anchors {
      top: true
      right: root.hangSide !== "right"
      left: root.hangSide === "right"
    }
    margins {
      top: root.toastDrop
      left: Style.barEdgeMargin
      right: Style.barEdgeMargin
    }
    implicitWidth: 380
    implicitHeight: 84
    Menu.MenuPopIn { id: popIn; target: card }
    Menu.MenuPopOut { id: popOut; target: card }

    Menu.MenuPopupCard {
      id: card
      anchors.fill: parent
      transformOrigin: root.hangSide === "right" ? Item.TopLeft : Item.TopRight
      MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.shown = false }

      RowLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 12
        ClippingRectangle {
          Layout.preferredWidth: 58; Layout.preferredHeight: 58
          radius: Style.menuRadiusMd
          color: Style.m3containerHigh
          Image {
            anchors.fill: parent
            source: Services.Players.artUrl
            visible: status === Image.Ready
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(128, 128)
            asynchronous: true
          }
          Menu.MenuGlyph {
            anchors.centerIn: parent
            visible: Services.Players.artUrl === ""
            text: "󰝚"; color: Style.m3primary; size: parent.width * Style.glyphRatio
          }
        }
        ColumnLayout {
          Layout.fillWidth: true
          spacing: 2
          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: root.kicker + " · " + Services.Players.name(Services.Players.active)
            color: Style.m3primary
            font.family: Style.menuSans; font.pixelSize: Style.typeCaption; font.weight: Font.DemiBold
            elide: Text.ElideRight
          }
          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: Services.Players.title
            color: Style.m3onSurface
            font.family: Style.menuSans; font.pixelSize: Style.typeTitle; font.weight: Font.DemiBold
            elide: Text.ElideRight
          }
          Text {
            Layout.fillWidth: true
            visible: text !== ""
            textFormat: Text.PlainText
            text: Services.Players.artist
            color: Style.m3onSurfaceVariant
            font.family: Style.menuSans; font.pixelSize: Style.typeBody
            elide: Text.ElideRight
          }
        }
      }
    }
  }
}
