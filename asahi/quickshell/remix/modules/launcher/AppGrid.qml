import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import "../../"
import "../menu" as Menu
import "Data.js" as Data

// Launchpad-style app grid (Super+Alt+Space; omarchy's shell/plugins/dock/AppGrid.qml): every app on one grid, A–Z.
// Typing filters (name start, then word start, then anywhere), arrows + Enter or a click launch, Esc clears the filter,
// then closes; a click on the scrim closes. Apps, hidden ids (launcher.hides), icons and launching (workspace,
// uwsm-app, usage count) are the launcher's.
Scope {
  id: root

  property var launcher: null
  property bool shown: false
  property var screen: null
  property string query: ""
  property Item hoverCell: null   // the cell under the pointer: lifts, and its windows show below it
  // Hover selects only after a real pointer move (the launcher's rule): Qt also sends enter / position events to a
  // cell rebuilt under a resting cursor, and Enter then launched that cell instead of the top match.
  property point lastPointer: Qt.point(NaN, NaN)
  // Arrow keys own the selection. Scrolling the grid under a resting cursor emits position
  // events a pixel or two off, which used to steal currentIndex onto the cell under the pointer.
  property bool keysOwn: false
  property point keysPointer: Qt.point(NaN, NaN)
  function armKeys() {
    root.keysOwn = true
    root.keysPointer = root.lastPointer
  }
  function pointerMoved(g) {
    if (root.keysOwn) {
      const ax = isNaN(root.keysPointer.x) ? g.x : root.keysPointer.x
      const ay = isNaN(root.keysPointer.y) ? g.y : root.keysPointer.y
      if (isNaN(root.keysPointer.x)) root.keysPointer = g
      if (Math.abs(g.x - ax) < 8 && Math.abs(g.y - ay) < 8) {
        root.lastPointer = g
        return false
      }
      root.keysOwn = false
    }
    const seen = !isNaN(root.lastPointer.x)
    const moved = seen && (Math.abs(g.x - root.lastPointer.x) > 1 || Math.abs(g.y - root.lastPointer.y) > 1)
    if (!seen || moved) root.lastPointer = g
    return moved
  }

  function toggle() {
    if (root.shown) { root.shown = false; return }
    root.lastPointer = Qt.point(NaN, NaN)
    root.keysOwn = false
    const l = root.launcher
    if (l && l.shouldShow) l.closeLauncher()
    if (l) l.launcherWorkspaceId = Hyprland.focusedWorkspace?.id ?? 1
    const mon = Hyprland.focusedMonitor
    root.screen = (mon && Quickshell.screens.find(s => s.name === mon.name)) || Quickshell.screens[0]
    root.query = ""
    root.openedAt = Date.now()
    root.shown = true
  }
  // Open ripple (Launchpad): the cells pop in from the centre outwards, delayed by their distance; cells rebuilt by
  // typing (later than 300 ms after the open) just appear. Off under reduced motion.
  property double openedAt: 0
  function launch(entry) {
    if (!entry || !root.launcher) return
    root.shown = false
    root.launcher.launchDesktopEntry(entry)
  }

  readonly property var apps: {
    const l = root.launcher
    if (!root.shown || !l) return []
    const _ = l.hiddenVersion + l.pinnedApps.length
    const q = Data.fold(root.query).trim()   // accents off on both sides, like the launcher
    const rank = d => {
      const n = Data.fold(d.name)
      if (!q) return 1
      if (n.startsWith(q)) return 1
      if (n.split(/[\s\-_.]+/).some(w => w.startsWith(q))) return 2
      if (n.includes(q) || Data.fold(d.genericName).includes(q)) return 3
      return 0
    }
    return (l.deApps || [])   // the last finished scan (the launcher's rule): no re-sort per remove / insert
      .filter(d => !d.noDisplay && !l.isHiddenApp(d))
      .map(d => ({ d: d, r: rank(d) }))
      .filter(x => x.r > 0)
      // Pinned apps lead, in pin order (without a query; with one they lead their match tier).
      .sort((a, b) => a.r - b.r || l.pinRank(a.d) - l.pinRank(b.d) || String(a.d.name).localeCompare(String(b.d.name)))
      .map(x => x.d)
  }
  // The grid's model is the ids, not the entries: Quickshell rescans DesktopEntries on any create / rename in a data
  // dir or one of its parents (~ included) and swaps the object of every id two data dirs share (flatpak links in
  // ~/.local/share/applications, nvim.desktop), one remove + insert each. A new entry array reset the grid to the
  // first app mid-arrows. Ids through a ScriptModel, taken once the rescan's signals are through (callLater), keep the
  // cells, the selection and the scroll. Cells look their entry up by id (the swapped-out object is deleted).
  property var appIds: []
  onAppsChanged: Qt.callLater(root.syncIds)
  // A new query starts at the first app, after the ids moved: reset at the keystroke, the model's diff moved the
  // selection along with the old first app (Enter launched it, not the top match). A rescan keeps the selection.
  property string syncedQuery: ""
  function syncIds() {
    grid.glide = !Style.reduceMotion && Date.now() - root.openedAt > 300   // the open ripple owns the first fill
    root.appIds = root.apps.map(d => d.id)
    if (root.query === root.syncedQuery) return
    root.syncedQuery = root.query
    grid.currentIndex = 0
    scrollAnim.stop()   // a key's glide still running would carry the view back
    grid.positionViewAtBeginning()
  }

  PanelWindow {
    id: win
    visible: root.shown
    screen: root.screen
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-appgrid"
    WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors { left: true; right: true; top: true; bottom: true }
    onVisibleChanged: if (visible) { search.text = ""; grid.currentIndex = 0; grid.positionViewAtBeginning(); root.hoverCell = null; search.forceActiveFocus(); popIn.restart() }
    // The launcher's entry: scrim fades, card grows from the centre (no exit: the layer unmaps at once).
    ParallelAnimation {
      id: popIn
      Menu.MenuAnim { target: scrim; property: "opacity"; from: 0; to: 1; effects: true }
      Menu.MenuPopIn { target: card }
    }

    Rectangle {
      id: scrim
      anchors.fill: parent
      color: Style.menuDim
      MouseArea { anchors.fill: parent; onClicked: root.shown = false }
    }

    Rectangle {
      id: card
      readonly property int cols: Math.max(3, Math.min(7, Math.floor((win.width - 160) / grid.cellWidth)))
      width: cols * grid.cellWidth + 40
      height: Math.min(win.height - 160, 92 + 4 * grid.cellHeight)
      anchors.centerIn: parent
      radius: Style.menuPanelRadius
      color: Style.m3surface
      border.color: Style.popupBorder
      border.width: Style.popupBorderWidth
      MouseArea { anchors.fill: parent }   // a click on the card is no click on the scrim

      Text {
        id: glyph
        x: 24; y: 22
        text: "󰍉"
        font.family: Style.menuMono
        font.pixelSize: 20
        color: Style.m3onSurfaceVariant
      }
      TextInput {
        id: search
        anchors { left: glyph.right; leftMargin: 10; right: parent.right; rightMargin: 24; verticalCenter: glyph.verticalCenter }
        font.family: Style.menuSans
        font.pixelSize: 18
        color: Style.m3onSurface
        selectionColor: Style.m3primaryContainer
        clip: true
        onTextChanged: root.query = text
        Keys.onPressed: (event) => {
          if (event.key === Qt.Key_Escape) {
            if (search.text) search.text = ""
            else root.shown = false
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.syncIds()   // a key + Enter in one batch (paste, wtype): the ids follow `apps` one callLater late
            root.launch(DesktopEntries.byId(root.appIds[grid.currentIndex]))
          } else if (event.key === Qt.Key_Left) { root.armKeys(); grid.moveCurrentIndexLeft() }
          else if (event.key === Qt.Key_Right) { root.armKeys(); grid.moveCurrentIndexRight() }
          else if (event.key === Qt.Key_Up) { root.armKeys(); grid.moveCurrentIndexUp() }
          else if (event.key === Qt.Key_Down) { root.armKeys(); grid.moveCurrentIndexDown() }
          else if (event.key === Qt.Key_PageDown) { root.armKeys(); grid.currentIndex = Math.min(grid.count - 1, grid.currentIndex + grid.pageStep) }
          else if (event.key === Qt.Key_PageUp) { root.armKeys(); grid.currentIndex = Math.max(0, grid.currentIndex - grid.pageStep) }
          else return
          event.accepted = true
        }
        Text {
          visible: !search.text
          text: "Search " + root.apps.length + " apps"
          font: search.font
          color: Style.m3onSurfaceVariant
        }
      }

      Menu.MenuEmptyState {
        anchors.centerIn: grid
        visible: root.apps.length === 0 && search.text !== ""
        glyph: "󰍉"
        tint: Style.m3primary
        title: "No app matches"
        detail: "Try another name."
      }

      GridView {
        id: grid
        anchors { fill: parent; topMargin: 64; leftMargin: 20; rightMargin: 20; bottomMargin: 16 }
        cellWidth: 132
        cellHeight: 124
        clip: true
        model: ScriptModel { values: root.appIds }
        boundsBehavior: Flickable.StopAtBounds
        // Typing: the model's id diff moves the cells that stay, so they glide to their new slot (the launcher rows' curve);
        // new cells fade in, dropped ones fade out (idea: vroomies' AppGrid).
        property bool glide: false
        // A cell moved while it still fades in loses its `add` transition: both take enterT to 1 (it froze half faded).
        displaced: Transition {
          enabled: grid.glide
          Menu.MenuAnim { properties: "x,y"; effects: true }
          Menu.MenuAnim { property: "enterT"; to: 1; effects: true }
        }
        move: Transition {
          enabled: grid.glide
          Menu.MenuAnim { properties: "x,y"; effects: true }
          Menu.MenuAnim { property: "enterT"; to: 1; effects: true }
        }
        add: Transition { enabled: grid.glide; Menu.MenuAnim { property: "enterT"; from: 0; to: 1; effects: true } }
        remove: Transition { enabled: grid.glide; Menu.MenuAnim { property: "enterT"; to: 0; exit: true } }
        // Keys scroll only as far as the selected row needs, with half a row of the next one showing,
        // and glide there on the highlight's own spring (positionViewAtIndex jumped while the highlight sprang).
        // Keys only: hover keeps Qt's own scroll, and at open the card has no size yet.
        readonly property int cols: Math.max(1, Math.floor(width / cellWidth))
        readonly property int pageStep: cols * Math.max(1, Math.floor(height / cellHeight))
        onCurrentIndexChanged: if (currentIndex >= 0 && root.keysOwn) Qt.callLater(grid.follow)
        function follow() {
          const top = Math.floor(currentIndex / cols) * cellHeight + originY
          const peek = cellHeight / 2
          const lo = originY, hi = Math.max(lo, originY + contentHeight - height)
          let y = scrollAnim.running ? scrollAnim.to : contentY
          if (top - peek < y) y = top - peek
          else if (top + cellHeight + peek > y + height) y = top + cellHeight + peek - height
          y = Math.max(lo, Math.min(hi, y))
          if (y === contentY) { scrollAnim.stop(); return }
          scrollAnim.to = y
          scrollAnim.restart()
        }
        Menu.MenuAnim { id: scrollAnim; target: grid; property: "contentY" }
        Menu.MenuEdgeFade { parent: grid; surface: Style.m3surface; atTop: true }
        Menu.MenuEdgeFade { parent: grid; surface: Style.m3surface }
        // The launcher's selection: accent tint + hairline, moved on the shared spring.
        highlightFollowsCurrentItem: false
        highlight: Rectangle {
          x: grid.currentItem ? grid.currentItem.x : 0
          y: grid.currentItem ? grid.currentItem.y : 0
          width: grid.cellWidth
          height: grid.cellHeight
          radius: Style.menuRadiusLg
          color: Style.menuSelFill
          border.color: Style.menuSelBorder
          border.width: 1
          // Not while the grid opens (currentIndex resets to 0 after the map: it sprang from the last cell).
          Behavior on x { enabled: !popIn.running; Menu.MenuAnim {} }
          Behavior on y { enabled: !popIn.running; Menu.MenuAnim {} }
        }

        delegate: Item {
          id: cell
          required property string modelData
          required property int index
          // Null for a moment mid-rescan: the swapped-out object is gone before the scan ends and `apps` moves on (hence the ?.).
          readonly property var entry: { root.apps; return DesktopEntries.byId(modelData) }
          width: grid.cellWidth
          height: grid.cellHeight
          readonly property bool hovered: root.hoverCell === cell && !root.keysOwn   // keys moved on: no second lifted cell
          property real enterT: 1
          opacity: Math.min(1, enterT)
          scale: 0.85 + 0.15 * enterT
          Component.onCompleted: {
            if (Style.reduceMotion || Date.now() - root.openedAt > 300) return
            const cols = Math.max(1, Math.floor(grid.width / grid.cellWidth))
            const rows = Math.max(1, Math.min(4, Math.ceil(root.apps.length / cols)))
            const dx = cell.index % cols - (cols - 1) / 2
            const dy = Math.floor(cell.index / cols) - (rows - 1) / 2
            ripple.delay = Math.round(Math.sqrt(dx * dx + dy * dy) * 25)
            cell.enterT = 0
            ripple.start()
          }
          SequentialAnimation {
            id: ripple
            property int delay: 0
            PauseAnimation { duration: ripple.delay }
            NumberAnimation { target: cell; property: "enterT"; to: 1; duration: Style.menuAnimMs; easing.type: Easing.OutCubic }
          }

          Image {
            id: icon
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 12 }
            // Hover lift: up 3 px, 1.06× (effects curve; runs once per enter / leave).
            transform: Translate { y: cell.hovered ? -3 : 0; Behavior on y { Menu.MenuAnim { effects: true } } }
            scale: cell.hovered ? 1.06 : 1
            Behavior on scale { Menu.MenuAnim { effects: true } }
            width: 56; height: 56
            sourceSize: Qt.size(112, 112)
            source: root.launcher ? root.launcher.resolveIconUrl(cell.entry?.icon) : ""
            asynchronous: true
            fillMode: Image.PreserveAspectFit
          }
          Rectangle {   // no icon: the name's first letter
            visible: icon.status !== Image.Ready
            anchors.fill: icon
            radius: Style.menuRadiusMd
            color: Style.m3container
            Text {
              anchors.centerIn: parent
              text: String(cell.entry?.name || "?").charAt(0).toUpperCase()
              font.family: Style.menuSans
              font.pixelSize: 26
              color: Style.m3onSurface
            }
          }
          Rectangle {   // pinned: a small pin badge on the icon's corner (right-click toggles)
            visible: !!root.launcher && root.launcher.pinnedApps.length >= 0 && root.launcher.isPinned(cell.entry)
            anchors { right: icon.right; top: icon.top; rightMargin: -6; topMargin: -6 }
            width: 22; height: 22; radius: 11
            color: Style.m3primary
            border.width: 2; border.color: Style.m3surfaceSolid
            Text { anchors.centerIn: parent; text: "󰐃"; color: Style.m3onPrimary; font.family: Style.menuMono; font.pixelSize: 12 }
          }
          Menu.MenuRunDots {   // a dot per open window; the focused app's first one an accent pill
            anchors { horizontalCenter: icon.horizontalCenter; top: icon.bottom; topMargin: 3 }
            count: root.launcher ? root.launcher.windowCount(cell.entry) : 0
            active: !!root.launcher && root.launcher.isActive(cell.entry)
          }
          Text {
            anchors { top: icon.bottom; topMargin: 8; horizontalCenter: parent.horizontalCenter }
            width: grid.cellWidth - 16
            text: cell.entry?.name || ""
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            font.family: Style.menuSans
            font.pixelSize: 13
            color: Style.m3onSurface
          }
          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            onContainsMouseChanged: if (containsMouse) root.hoverCell = cell; else if (root.hoverCell === cell) root.hoverCell = null
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onPositionChanged: (mouse) => { if (root.pointerMoved(mapToGlobal(mouse.x, mouse.y))) grid.currentIndex = cell.index }
            onClicked: mouse => {
              if (mouse.button === Qt.RightButton) { if (root.launcher) root.launcher.togglePin(cell.entry) }
              else root.launch(cell.entry)
            }
          }
        }
      }

      // The hovered app's open windows (≤ 3): title · workspace, under its cell (outside the grid's clip).
      Rectangle {
        id: winTip
        readonly property var wins: root.hoverCell && !root.keysOwn && root.launcher ? root.launcher.windowsOf(root.hoverCell.entry, 3) : []
        readonly property point at: {
          grid.contentY   // re-map when the grid scrolls under a resting pointer
          return root.hoverCell ? root.hoverCell.mapToItem(card, root.hoverCell.width / 2, root.hoverCell.height - 10) : Qt.point(0, 0)
        }
        visible: wins.length > 0
        width: Math.min(280, tipCol.implicitWidth + 20)
        height: tipCol.implicitHeight + 12
        x: Math.max(8, Math.min(card.width - width - 8, at.x - width / 2))
        y: Math.min(card.height - height - 8, at.y)
        radius: Style.menuRadiusMd
        color: Style.m3containerHigh
        border.color: Style.menuHairline
        border.width: 1
        Column {
          id: tipCol
          x: 10; y: 6
          spacing: 2
          Repeater {
            model: winTip.wins
            Row {
              required property var modelData
              spacing: 8
              Text {
                width: Math.min(implicitWidth, 200)
                text: modelData.title
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.family: Style.fontUi; font.pixelSize: Style.typeBody
                color: Style.m3onSurface
              }
              Text {
                text: modelData.ws ? "ws " + modelData.ws : ""
                font.family: Style.fontUi; font.pixelSize: Style.typeCaption; font.features: Style.fontTabular
                color: Style.m3onSurfaceVariant
                anchors.verticalCenter: parent.verticalCenter
              }
            }
          }
        }
      }
    }
  }
}
