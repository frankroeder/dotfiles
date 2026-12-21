import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import "wallpaper_thumbs.js" as WallThumbs
import "../launcher/launcher_layout.js" as LauncherGeom
import "../menu" as Menu
import "../../"

// Wallpaper picker (Super+Shift+W): a skewed window carousel over the (blurred)
// wallpaper, which hides the windows; live preview on the centre window; "All" expands the filter and the full grid.
Scope {
  id: root

  property string searchText: ""
  property bool showAll: false
  readonly property int gridColumns: 4
  property string previewPath: ""
  property var pickerScreen: null
  readonly property string uiFont: Style.menuMono
  // One slanted cut when a wallpaper arrives (omarchy's reveal). The picker plays it full-screen.
  readonly property int cutMs: 840
  property bool holdForCut: false
  // setWallpaper() points currentWallpaper at the new file immediately. This stays on the
  // previous still, or the slant reveals the same picture over itself.
  property string settledWall: ""
  // A blur layer on the backdrop would composite over the mask, so the sweep stays sharp.
  readonly property bool backdropSharp: WallpaperService.liveMode || root.holdForCut || wallCut.running
  Component.onCompleted: root.settledWall = WallpaperService.currentWallpaper
  onHoldForCutChanged: {
    WallpaperService.introHold = root.holdForCut && root.pickerScreen ? root.pickerScreen.name : ""
    if (!root.holdForCut) root.settledWall = WallpaperService.currentWallpaper
  }
  Connections {
    target: WallpaperService
    function onCurrentWallpaperChanged() {
      if (!root.holdForCut && !wallCut.busy) root.settledWall = WallpaperService.currentWallpaper
    }
  }
  // Card scale: 0.8× the launcher's type scale for this screen (laid out at 1×, then
  // scaled), so it grows with the panel but stays secondary to the previews.
  readonly property real k: 0.8 * Style.uiScale
    * LauncherGeom.fontScaleFor(LauncherGeom.uiScale(wallpaperPanel.width || 1920, wallpaperPanel.height || 1080))

  IpcHandler {
    target: "wallpaper"
    function toggle(): void {
      if (!wallpaperPanel.visible) {
        // Open on the focused monitor, like the launcher.
        const mon = Hyprland.focusedMonitor
        root.pickerScreen = (mon && Quickshell.screens.find(s => s.name === mon.name)) || Quickshell.screens[0] || null
      }
      wallpaperPanel.visible = !wallpaperPanel.visible
      if (wallpaperPanel.visible) {
        root.searchText = ""
        root.previewPath = ""
        root.showAll = false
        if (WallpaperService.wallpapers.length === 0) WallpaperService.rescan()
        // Drop the last browse so the picker opens on the applied wallpaper,
        // including when a tone filter is already on (and Shift previews that one, not the old browse).
        wallCarousel.selectedPath = ""
        WallpaperService.browsePath = WallpaperService.currentWallpaper
        wallCarousel.placed = false
        Qt.callLater(wallCarousel.place)
        wallBox.forceActiveFocus()
      } else {
        root.close()
      }
    }
    function random(): void {
      const p = WallpaperService.randomWallpaper()
      if (p) WallpaperService.setWallpaper(p)
    }
    function next(): void {
      const p = WallpaperService.nextWallpaper()
      if (p) WallpaperService.setWallpaper(p)
    }
  }

  property var filteredWallpapers: WallpaperService.arranged(root.searchText)

  function close() {
    root.holdForCut = false
    holdFailsafe.stop()
    WallpaperService.stopPreview()
    wallpaperPanel.visible = false
  }
  // Enter used to close in the same call, so the only sweep left was under the windows.
  function applyPick(path) {
    if (!path) return
    root.previewPath = ""
    root.holdForCut = true
    holdFailsafe.restart()
    WallpaperService.setWallpaper(path)
  }
  function finishHold() {
    if (!root.holdForCut) return
    root.close()
  }
  Timer {
    id: holdFailsafe
    interval: root.cutMs + 600
    onTriggered: root.finishHold()
  }

  // One still, masked. The carousel slices use this same shape: a hidden item with a layer,
  // and the effect on the wrapper rather than on the Image.
  component CutSlot: Item {
    id: slot
    property bool onTop: false
    property string picture: ""
    property var host
    property var mask
    anchors.fill: parent
    z: onTop ? 1 : 0
    visible: picture !== ""
    // Hidden until the mask texture exists, or the new still flashes in whole.
    opacity: !host || !onTop || host.maskReady || host.reveal >= 1 || host.leaving ? 1 : 0
    layer.enabled: host && onTop && host.maskReady && host.reveal < 1 && picture !== ""
    layer.smooth: true
    layer.effect: MultiEffect {
      maskEnabled: true
      maskSource: slot.mask
      maskThresholdMin: 0.5
      maskSpreadAtMin: 0.02
    }
    Image {
      id: frame
      anchors.fill: parent
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      cache: true
      retainWhileLoading: true
      smooth: true
      sourceSize.width: slot.host ? slot.host.decodeW : 0
      sourceSize.height: slot.host ? slot.host.decodeH : 0
      source: slot.picture ? "file://" + slot.picture : ""
      onStatusChanged: if (slot.host) slot.host.tryArrive()
    }
    property alias status: frame.status
  }

  // Two slots swap, so the picture already up is not decoded again.
  component SlantCut: Item {
    id: cut
    property bool follow: true
    property int decodeW: Math.max(1, width)
    property int decodeH: Math.max(1, height)
    property string pathA: ""
    property string pathB: ""
    property int shown: 0          // 1 = A is fully up, 2 = B, 0 = whatever is behind
    property bool topA: true
    property real reveal: 0
    property bool leaving: false
    property bool finishThenDrop: false
    property bool leavePending: false
    property bool maskReady: false
    signal arrived()
    readonly property bool busy: pathA !== "" || pathB !== ""
    readonly property bool running: arriveAnim.running || leaveAnim.running
    readonly property int cutDur: Style.reduceMotion ? 0 : Math.round(root.cutMs * Style.motionScale)
    readonly property string livePath: reveal < 1 || leaving
      ? (topA ? pathA : pathB) : (shown === 1 ? pathA : shown === 2 ? pathB : "")

    function arrive(path) {
      if (!follow || !path) return
      const up = shown === 1 ? pathA : shown === 2 ? pathB : ""
      if (!leaving && path === up && reveal >= 1) { Qt.callLater(arrived); return }
      // The same picture again mid-sweep (Enter on a live preview, a queued apply): go on, not back to zero.
      if (!leaving && reveal < 1 && path === livePath) { finishThenDrop = false; Qt.callLater(tryArrive); return }
      leaveAnim.stop()
      arriveAnim.stop()
      // Another picture past the middle of a sweep (browsing live): it cuts over this one, not back over the first.
      if (!leaving && reveal >= 0.5 && reveal < 1) shown = topA ? 1 : 2
      leaving = false
      finishThenDrop = false
      maskReady = false
      if (shown === 1) { pathB = path; topA = false }
      else { pathA = path; topA = true }
      reveal = 0
      Qt.callLater(tryArrive)
    }
    function tryArrive() {
      if (!follow || leaving) return
      const slot = topA ? slotA : slotB
      const path = topA ? pathA : pathB
      if (!path || reveal >= 1 || arriveAnim.running) return
      if (slot.status === Image.Error) { drop(); arrived(); return }
      if (slot.status !== Image.Ready) return
      // One frame with the mask layer up before the band starts to move.
      if (!maskReady) { maskReady = true; Qt.callLater(tryArrive); return }
      arriveAnim.restart()
    }
    function leave() {
      if (!follow) return
      arriveAnim.stop()
      leaving = true
      finishThenDrop = false
      maskReady = true
      if (shown === 1) { topA = true; pathB = "" }
      else if (shown === 2) { topA = false; pathA = "" }
      if (reveal >= 1) reveal = 0.999
      leaveAnim.restart()
    }
    function drop() {
      arriveAnim.stop()
      leaveAnim.stop()
      leaving = false
      finishThenDrop = false
      maskReady = false
      reveal = 0
      shown = 0
      pathA = ""
      pathB = ""
    }
    function settleHidden() {
      if (!leavePending || WallpaperService.fadeShown) return
      leavePending = false
      const picture = livePath
      const slot = topA ? slotA : slotB
      if (picture && picture !== WallpaperService.currentWallpaper) leave()
      else if (reveal < 1 && picture && slot.status !== Image.Error) finishThenDrop = true
      else drop()
    }

    onFollowChanged: {
      if (follow) {
        if (WallpaperService.fadeShown && WallpaperService.fadePath) arrive(WallpaperService.fadePath)
      } else drop()
    }
    Connections {
      target: WallpaperService
      enabled: cut.follow
      function onFadePathChanged() {
        if (WallpaperService.fadeShown && WallpaperService.fadePath) cut.arrive(WallpaperService.fadePath)
      }
      function onFadeShownChanged() {
        if (WallpaperService.fadeShown) {
          cut.leavePending = false
          if (WallpaperService.fadePath) cut.arrive(WallpaperService.fadePath)
          return
        }
        cut.leavePending = true
        Qt.callLater(cut.settleHidden)
      }
    }
    NumberAnimation {
      id: arriveAnim
      target: cut
      property: "reveal"
      to: 1
      duration: cut.cutDur
      easing.type: Easing.OutCubic
      onFinished: {
        cut.shown = cut.topA ? 1 : 2
        cut.reveal = 1
        cut.leaving = false
        if (cut.finishThenDrop) cut.drop()
        cut.arrived()
      }
    }
    NumberAnimation {
      id: leaveAnim
      target: cut
      property: "reveal"
      to: 0
      duration: cut.cutDur
      easing.type: Easing.OutCubic
      onFinished: cut.drop()
    }

    CutSlot { id: slotA; onTop: cut.topA; picture: cut.pathA; host: cut; mask: revealMask }
    CutSlot { id: slotB; onTop: !cut.topA; picture: cut.pathB; host: cut; mask: revealMask }
    Item {
      id: revealMask
      anchors.fill: parent
      visible: false
      layer.enabled: cut.busy && cut.reveal < 1
      layer.smooth: true
      readonly property real slant: -0.18
      readonly property real centerTop: width / 2 - slant * height / 2
      readonly property real centerBottom: width / 2 + slant * height / 2
      readonly property real reach: width / 2 + Math.abs(slant) * height / 2 + 4
      readonly property real spread: reach * cut.reveal
      Shape {
        anchors.fill: parent
        antialiasing: true
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
          fillColor: "white"
          strokeColor: "transparent"
          startX: revealMask.centerTop - revealMask.spread
          startY: 0
          PathLine { x: revealMask.centerTop + revealMask.spread; y: 0 }
          PathLine { x: revealMask.centerBottom + revealMask.spread; y: revealMask.height }
          PathLine { x: revealMask.centerBottom - revealMask.spread; y: revealMask.height }
          PathLine { x: revealMask.centerTop - revealMask.spread; y: 0 }
        }
      }
    }
  }

  // Above hyprpaper, below windows. The picker covers this while it is open.
  Variants {
    model: Quickshell.screens
    PanelWindow {
      id: deskWin
      required property var modelData
      screen: modelData
      color: "transparent"
      exclusionMode: ExclusionMode.Ignore
      exclusiveZone: 0
      focusable: false
      mask: Region {}
      WlrLayershell.layer: WlrLayer.Bottom
      WlrLayershell.namespace: "asahi-wall-preview"
      anchors { left: true; right: true; top: true; bottom: true }
      visible: desk.busy || WallpaperService.fadeShown
      SlantCut {
        id: desk
        anchors.fill: parent
        decodeW: Math.max(1, modelData.width)
        decodeH: Math.max(1, modelData.height)
      }
    }
  }
  function setShowAll(on) {
    root.showAll = on
    if (on) {
      wallSearchInput.forceActiveFocus()
      Qt.callLater(() => wallpaperGrid.positionViewAtIndex(wallCarousel.shownIndex, GridView.Contain))
    } else { root.searchText = ""; wallSearchInput.text = ""; wallBox.forceActiveFocus() }
  }
  // Shared by the card and the search field: Shift arms live preview (never disarms: as a toggle it
  // flickered off and on for Shift+→; Esc / the Live chip turn it off), ←/→ or Ctrl+h/j/k/l browse,
  // Home/End and PageUp/PageDown jump, ↑/↓ move a row in the All grid, ⏎ applies, Esc unwinds.
  // `typing` is the search field, where Shift is just a modifier for capitals —
  // only the Shift+arrow form arms live preview there.
  function handleKey(event, typing) {
    if (root.holdForCut) {
      if (event.key === Qt.Key_Escape) root.close()
      return true
    }
    const ctrl = !!(event.modifiers & Qt.ControlModifier)
    const shift = !!(event.modifiers & Qt.ShiftModifier)
    const left = event.key === Qt.Key_Left || (ctrl && (event.key === Qt.Key_H || event.key === Qt.Key_K))
    const right = event.key === Qt.Key_Right || (ctrl && (event.key === Qt.Key_L || event.key === Qt.Key_J))
    if (event.key === Qt.Key_Shift) {
      if (typing || event.isAutoRepeat) return false
      WallpaperService.setLive(true)
      return true
    }
    if (shift && (left || right)) WallpaperService.setLive(true)
    if (event.key === Qt.Key_Escape) {
      if (root.previewPath !== "") root.previewPath = ""
      else if (WallpaperService.liveMode) WallpaperService.setLive(false)
      else if (root.showAll) root.setShowAll(false)
      else root.close()
      return true
    }
    if (left) { wallCarousel.step(-1); return true }
    if (right) { wallCarousel.step(1); return true }
    if (!typing && event.key === Qt.Key_Home) { wallCarousel.go(0); return true }
    if (!typing && event.key === Qt.Key_End) { wallCarousel.go(root.filteredWallpapers.length - 1); return true }
    if (event.key === Qt.Key_PageUp) { wallCarousel.step(-10); return true }
    if (event.key === Qt.Key_PageDown) { wallCarousel.step(10); return true }
    if (root.showAll && event.key === Qt.Key_Up) { wallCarousel.step(-root.gridColumns); return true }
    if (root.showAll && event.key === Qt.Key_Down) { wallCarousel.step(root.gridColumns); return true }
    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { wallCarousel.activate(); return true }
    return false
  }

  PanelWindow {
    id: wallpaperPanel
    visible: false
    focusable: true
    color: "transparent"

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "quickshell-wallpaper"
    exclusionMode: ExclusionMode.Ignore
    screen: root.pickerScreen

    anchors { top: true; bottom: true; left: true; right: true }

    // Hide the windows. Blur is the item's own layer, and it stays off while a cut runs:
    // a parent layer would flatten the slant mask into one texture.
    Item {
      id: wallBackdrop
      anchors.fill: parent
      visible: wallpaperPanel.visible
      layer.enabled: visible && !root.backdropSharp
      layer.smooth: true
      layer.effect: MultiEffect {
        autoPaddingEnabled: false
        blurEnabled: true
        blurMax: 48
        blur: 0.7
      }
      Rectangle { anchors.fill: parent; color: Style.crust }
      Image {
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        sourceSize.width: Math.max(1, wallpaperPanel.width)
        sourceSize.height: Math.max(1, wallpaperPanel.height)
        source: wallpaperPanel.visible && root.settledWall ? "file://" + root.settledWall : ""
      }
      SlantCut {
        id: wallCut
        anchors.fill: parent
        follow: wallpaperPanel.visible
        decodeW: Math.max(1, wallpaperPanel.width)
        decodeH: Math.max(1, wallpaperPanel.height)
        onArrived: if (root.holdForCut) root.finishHold()
        // A wallpaper set while a cut was up (Super+B over a live preview).
        onBusyChanged: if (!busy && !root.holdForCut) root.settledWall = WallpaperService.currentWallpaper
      }
    }

    Menu.MenuBackdrop { reveal: wallpaperPanel.visible && !root.holdForCut ? 1 : 0 }

    MouseArea {
      anchors.fill: parent
      onClicked: root.close()
    }

    Item {
      visible: !root.holdForCut
      anchors.horizontalCenter: parent.horizontalCenter
      width: Math.min(Math.max(0, parent.width - 48), 2400)
      height: wallCarousel.height + (wallCarousel.height > 0 ? 16 : 0) + wallBoxSlot.height
      y: Math.max(36, Math.round((parent.height - height) / 2))

      WallpaperCarousel {
        id: wallCarousel
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        paths: root.filteredWallpapers
        playing: wallpaperPanel.visible && !root.showAll   // a hidden picker kept decoding its looping clip (~50 % of a core)
        viewW: parent.width
        // Centre window as large as the height above the card allows (16:9); 112 = the
        // 36px top/bottom stage margins + 16px gap + 24px air.
        maxExpandedW: Math.max(480, Math.round((wallpaperPanel.height - 112 - wallBoxSlot.height) * 16 / 9))
        // "All" swaps the fan for the grid (both did not fit the laptop screen); the
        // fan's selection is then shown in the grid, so ←/→, ⏎, Shuffle and Apply still match.
        visible: !root.showAll
        height: visible ? implicitHeight : 0
        onCurrentPathChanged: if (root.showAll) wallpaperGrid.positionViewAtIndex(shownIndex, GridView.Contain)
        anchorPath: WallpaperService.currentWallpaper
        live: wallpaperPanel.visible
        fontFamily: Style.menuSans
        iconFamily: root.uiFont
        onActivated: function(p) { root.applyPick(p) }
      }

      // Up to 1040 type-scaled px wide.
      Item {
        id: wallBoxSlot
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: wallCarousel.bottom
        anchors.topMargin: wallCarousel.height > 0 ? 16 : 0
        width: Math.min(Math.round(1040 * root.k), parent.width)
        height: Math.round(wallBox.height * root.k)

        Menu.MenuCard {
          id: wallBox
          transformOrigin: Item.TopLeft
          scale: root.k
          width: parent.width / root.k
          height: wallCol.implicitHeight + 34
          cardMargin: 17
          focus: true
          Behavior on height { Menu.MenuAnim {} }
          Keys.onPressed: event => { if (root.handleKey(event)) event.accepted = true }

          ColumnLayout {
            id: wallCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            spacing: 12

            RowLayout {
              Layout.fillWidth: true
              spacing: 8
              // MenuHeader sizes itself from its parent; give it a fixed slot so the
              // RowLayout does not rearrange recursively.
              Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                Menu.MenuHeader {
                  anchors.fill: parent
                  title: "Wallpapers"
                  subtitle: (root.filteredWallpapers || []).length === WallpaperService.wallpapers.length
                    ? WallpaperService.wallpapers.length + " images"
                    : (root.filteredWallpapers || []).length + " of " + WallpaperService.wallpapers.length + " images"
                }
              }
              WallpaperChip {
                glyph: "󰐊"
                label: "Live"
                on: WallpaperService.liveMode
                fontFamily: Style.menuSans
                iconFamily: root.uiFont
                onClicked: WallpaperService.setLive(!WallpaperService.liveMode)
              }
              WallpaperChip {
                glyph: root.showAll ? "󰅃" : "󰅀"
                label: "All"
                on: root.showAll
                fontFamily: Style.menuSans
                iconFamily: root.uiFont
                onClicked: root.setShowAll(!root.showAll)
              }
              Rectangle {
                width: 28; height: 28; radius: 14
                color: refreshMa.containsMouse ? Style.m3containerHigh : Style.m3container
                Text { anchors.centerIn: parent; text: "󰑐"; color: Style.m3onSurfaceVariant; font.pixelSize: 14; font.family: root.uiFont }
                MouseArea { id: refreshMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: WallpaperService.rescan() }
              }
            }

            Menu.MenuDivider { Layout.fillWidth: true }

            RowLayout {
              Layout.fillWidth: true
              spacing: 8
              Text {
                text: (wallCarousel.shownIndex + 1) + " / " + root.filteredWallpapers.length
                color: Style.m3onSurfaceVariant; font.family: root.uiFont; font.pixelSize: 12
              }
              Text {
                Layout.fillWidth: true
                text: (wallCarousel.currentPath || "").split("/").pop() || "—"
                color: Style.m3onSurface; font.family: Style.menuSans; font.pixelSize: 12; font.weight: Font.Medium; elide: Text.ElideMiddle
              }
              Rectangle {
                implicitWidth: shuffleRow.implicitWidth + 22; implicitHeight: 30; radius: Style.menuRadiusFull
                color: shuffleMa.containsMouse ? Style.m3containerHigh : Style.m3container
                Row {
                  id: shuffleRow; anchors.centerIn: parent; spacing: 6
                  Text { text: "󰒝"; color: Style.m3primary; font.family: root.uiFont; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
                  Text { text: "Shuffle"; color: Style.m3onSurface; font.family: Style.menuSans; font.pixelSize: 12; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter }
                }
                MouseArea {
                  id: shuffleMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                  onClicked: wallCarousel.jumpTo(WallpaperService.randomWallpaper(root.filteredWallpapers))   // honours the filters
                }
              }
              Rectangle {
                implicitWidth: applyRow.implicitWidth + 22; implicitHeight: 30; radius: Style.menuRadiusFull
                color: applyMa.containsMouse ? Qt.tint(Style.m3primary, Style.m3stateHover) : Style.m3primary
                Row {
                  id: applyRow; anchors.centerIn: parent; spacing: 6
                  Text { text: "󰄬"; color: Style.m3onPrimary; font.family: root.uiFont; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
                  Text { text: "Apply"; color: Style.m3onPrimary; font.family: Style.menuSans; font.pixelSize: 12; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                }
                MouseArea { id: applyMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: wallCarousel.activate() }
              }
            }

            WallpaperFilterBar {
              Layout.fillWidth: true
              query: root.searchText
              fontFamily: Style.menuSans
              iconFamily: root.uiFont
            }

            WallpaperPalette {
              Layout.fillWidth: true
              path: wallCarousel.currentPath
              fontFamily: Style.menuSans
              iconFamily: root.uiFont
            }

            Menu.MenuDivider { Layout.fillWidth: true }

            WallpaperFlavors {
              Layout.fillWidth: true
              fontFamily: Style.menuSans
              iconFamily: root.uiFont
            }

            // Expanded: filter + full grid (click applies, right-click previews full size).
            ColumnLayout {
              visible: root.showAll
              Layout.fillWidth: true
              spacing: 12

              Menu.MenuDivider { Layout.fillWidth: true }

              Rectangle {
                Layout.fillWidth: true
                implicitHeight: 34
                radius: 17
                color: Style.m3container
                Text {
                  id: wallSearchGlyph
                  anchors.left: parent.left; anchors.leftMargin: 14
                  anchors.verticalCenter: parent.verticalCenter
                  text: "󰍉"; color: Style.m3onSurfaceVariant; font.family: root.uiFont; font.pixelSize: 14
                }
                TextInput {
                  id: wallSearchInput
                  anchors.left: wallSearchGlyph.right; anchors.leftMargin: 10
                  anchors.right: parent.right; anchors.rightMargin: 14
                  anchors.verticalCenter: parent.verticalCenter
                  color: Style.m3onSurface
                  font.family: Style.menuSans
                  font.pixelSize: 13
                  clip: true
                  selectByMouse: true
                  onTextChanged: root.searchText = text
                  Keys.onPressed: event => { if (root.handleKey(event, true)) event.accepted = true }
                  Text {
                    anchors.fill: parent
                    text: "Filter wallpapers"
                    color: Style.m3onSurfaceVariant
                    font: parent.font
                    visible: !parent.text && !parent.activeFocus
                    verticalAlignment: Text.AlignVCenter
                  }
                }
              }

              Item {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.round(Math.min(380, wallpaperPanel.height * 0.36) / root.k)
                clip: true

                GridView {
                  id: wallpaperGrid
                  anchors.fill: parent
                  cellWidth: Math.max(1, Math.floor((Math.max(0, width - rightMargin)) / root.gridColumns))
                  cellHeight: cellWidth * 0.62 + 8
                  clip: true
                  boundsBehavior: Flickable.StopAtBounds
                  model: root.filteredWallpapers
                  reuseItems: true
                  cacheBuffer: Math.max(800, cellHeight * 5)
                  rightMargin: 12
                  ScrollBar.vertical: Menu.MenuScrollBar { autoHide: false }
                  WheelHandler {
                    target: null
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: function(ev) {
                      const step = WallThumbs.wheelStep(ev.pixelDelta.y, ev.angleDelta.y, wallpaperGrid.cellHeight)
                      wallpaperGrid.contentY = WallThumbs.clampedContentY(
                        wallpaperGrid.contentY, step, wallpaperGrid.contentHeight, wallpaperGrid.height)
                      ev.accepted = true
                    }
                  }

                  delegate: Item {
                    required property string modelData
                    width: wallpaperGrid.cellWidth
                    height: wallpaperGrid.cellHeight

                    Rectangle {
                      anchors.fill: parent
                      anchors.margins: 4
                      radius: Style.menuRadiusMd
                      clip: true
                      color: wallMa.containsMouse ? Style.m3containerHigh : Style.m3container
                      border.color: Style.m3primary
                      border.width: wallCarousel.currentPath === modelData ? 2 : 0

                      Image {
                        anchors.fill: parent
                        anchors.margins: 1
                        source: WallpaperService.previewSource(modelData)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                        sourceSize.width: 320
                        sourceSize.height: 192
                        Rectangle {
                          anchors.fill: parent
                          color: Style.m3container
                          visible: parent.status !== Image.Ready
                          Text { anchors.centerIn: parent; text: "󰋩"; color: Style.m3outline; font.pixelSize: 22; font.family: root.uiFont }
                        }
                      }

                      Rectangle {
                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                        height: 20
                        color: Qt.rgba(0, 0, 0, 0.6)
                        Text {
                          anchors.centerIn: parent
                          text: modelData.split("/").pop()
                          color: Style.menuOverlayLight
                          font.pixelSize: 10
                          font.family: Style.menuSans
                          elide: Text.ElideMiddle
                          width: parent.width - 8
                          horizontalAlignment: Text.AlignHCenter
                        }
                      }

                      MouseArea {
                        id: wallMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: mouse => {
                          if (mouse.button === Qt.RightButton) root.previewPath = modelData
                          else root.applyPick(modelData)
                        }
                      }
                    }
                  }

                  Text {
                    anchors.centerIn: parent
                    visible: wallpaperGrid.count === 0
                    text: "No wallpapers found"
                    color: Style.m3outline
                    font.family: Style.menuSans
                    font.pixelSize: 12
                  }
                }
              }
            }

            Menu.MenuHintRow {
              Layout.fillWidth: true
              Layout.preferredHeight: implicitHeight
              fontFamily: Style.menuSans
              keys: [
                { key: "←→", label: "browse" },
                { key: "⏎", label: "apply" },
                { key: "⇧", label: "live preview" },
                { key: "esc", label: "close" }
              ]
              hints: "click a window to select"
            }
          }
        }
      }
    }

    Rectangle {
      anchors.fill: parent
      color: Style.menuDim
      visible: root.previewPath !== ""
      z: 30
      MouseArea { anchors.fill: parent; onClicked: root.previewPath = "" }
      Image {
        anchors.centerIn: parent
        width: parent.width * 0.86
        height: parent.height * 0.82
        source: root.previewPath !== "" ? "file://" + root.previewPath : ""
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        sourceSize.width: wallpaperPanel.width
        sourceSize.height: wallpaperPanel.height
      }
      Rectangle {
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottomMargin: 36
        width: applyLbl.width + 32
        height: 38
        radius: Style.menuRadiusFull
        color: applyPreviewMa.containsMouse ? Qt.tint(Style.m3primary, Style.m3stateHover) : Style.m3primary
        Row {
          id: applyLbl
          anchors.centerIn: parent
          spacing: 8
          Text { text: "󰄬"; color: Style.m3onPrimary; font.pixelSize: 14; font.family: root.uiFont }
          Text { text: "Apply wallpaper"; color: Style.m3onPrimary; font.pixelSize: 12; font.family: Style.menuSans; font.weight: Font.DemiBold }
        }
        MouseArea {
          id: applyPreviewMa
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.applyPick(root.previewPath)
        }
      }
    }
  }
}
