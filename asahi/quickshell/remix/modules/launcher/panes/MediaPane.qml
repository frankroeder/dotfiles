import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import "../../menu" as Menu
import "../../bar/components" as BarComponents
import "../../../"
import "../../../services" as Services
import "../quick_models.js" as QuickModels

// Media pane: now playing (the bar popup's MediaCard, cava bars around its disc), sink/source pickers with volume, stream mixer.
// `root` is the LauncherWindow (fontPx, uiFont/uiSans, launcherGeom, quickMode, quickPaneKey, binDir, ...).
Item {
  property var root
  id: quickMediaRoot
  anchors.fill: parent
  // Shared cava (Services.Cava), held only while the launcher shows this pane and something plays.
  readonly property bool cavaWanted: root.shouldShow && Services.Players.isPlaying
  onCavaWantedChanged: Services.Cava.hold(quickMediaRoot, quickMediaRoot.cavaWanted)
  // Native Pipewire mixer (omarchy.audio port): live nodes instead of the
  // old 3s `wpctl status` poll — sliders track and write volumes directly.
  readonly property var pwNodes: Pipewire.nodes ? Pipewire.nodes.values : []
  readonly property var pwSink: Pipewire.defaultAudioSink
  readonly property var pwSource: Pipewire.defaultAudioSource
  readonly property var candidateSinks: {
    const list = []
    const nodes = quickMediaRoot.pwNodes || []
    for (let i = 0; i < nodes.length; i++) {
      const n = nodes[i]
      if (n && n.isSink && !n.isStream) list.push(n)
    }
    return list
  }
  readonly property var candidateSources: {
    const list = []
    const nodes = quickMediaRoot.pwNodes || []
    for (let i = 0; i < nodes.length; i++) {
      const n = nodes[i]
      if (!n || n.isSink || n.isStream || !QuickModels.isAudioSource(n)) continue
      if ((n.name || "") === "quickshell" || QuickModels.isRawMicArray(n)) continue
      list.push(n)
    }
    return list
  }
  readonly property var candidateStreams: {
    const list = []
    const nodes = quickMediaRoot.pwNodes || []
    for (let i = 0; i < nodes.length; i++) {
      const n = nodes[i]
      if (n && n.isStream && QuickModels.isPlaybackStream(n) && !QuickModels.isDspStream(n)) list.push(n)
    }
    return list
  }
  // Repeaters feed from panel-local snapshots, not the live PipeWire model:
  // PipeWire can remove nodes while quickshell dispatches the removal
  // signal, and rebuilding a Repeater from that signal path has crashed
  // quickshell's PipeWire service (omarchy's snapshot-timer pattern).
  property var displaySinks: []
  property var displaySources: []
  property var displayStreams: []
  // MPRIS players as plain rows for QuickModels.streamInfo (names a Chromium stream, e.g. Apple Music).
  readonly property var streamPlayers: (Services.Players.list || []).map(pl => ({ name: Services.Players.name(pl), identity: pl.identity || "",
    title: [Services.Players.line(pl.trackTitle), Services.Players.line(pl.trackArtist)].filter(x => x).join(" — "), playing: !!pl.isPlaying }))
  function refreshAudioModels() {
    quickMediaRoot.displaySinks = QuickModels.adoptAudioNodes(quickMediaRoot.displaySinks, quickMediaRoot.candidateSinks)
    quickMediaRoot.displaySources = QuickModels.adoptAudioNodes(quickMediaRoot.displaySources, quickMediaRoot.candidateSources)
    quickMediaRoot.displayStreams = QuickModels.adoptAudioNodes(quickMediaRoot.displayStreams, quickMediaRoot.candidateStreams)
  }
  onCandidateSinksChanged: audioModelRefresh.restart()
  onCandidateSourcesChanged: audioModelRefresh.restart()
  onCandidateStreamsChanged: audioModelRefresh.restart()
  Timer { id: audioModelRefresh; interval: 75; onTriggered: quickMediaRoot.refreshAudioModels() }
  // Default sink/source objects go null for a frame on PW republish;
  // hold the last live node so the master cards do not flash empty.
  property var heldSink: null
  property var heldSource: null
  onPwSinkChanged: if (quickMediaRoot.pwSink) quickMediaRoot.heldSink = quickMediaRoot.pwSink
  onPwSourceChanged: if (quickMediaRoot.pwSource) quickMediaRoot.heldSource = quickMediaRoot.pwSource
  property string defaultSinkName: ""
  property string defaultSourceName: ""
  readonly property var shownSink: QuickModels.resolveDefaultNode(
    quickMediaRoot.pwSink, quickMediaRoot.heldSink, quickMediaRoot.displaySinks, quickMediaRoot.defaultSinkName)
  readonly property var shownSource: QuickModels.resolveDefaultNode(
    quickMediaRoot.pwSource, quickMediaRoot.heldSource, quickMediaRoot.displaySources, quickMediaRoot.defaultSourceName)

  readonly property real outVol: quickMediaRoot.shownSink && quickMediaRoot.shownSink.audio ? quickMediaRoot.shownSink.audio.volume : 0
  readonly property bool outMuted: quickMediaRoot.shownSink && quickMediaRoot.shownSink.audio ? quickMediaRoot.shownSink.audio.muted : false
  readonly property real inVol: quickMediaRoot.shownSource && quickMediaRoot.shownSource.audio ? quickMediaRoot.shownSource.audio.volume : 0
  readonly property bool inMuted: quickMediaRoot.shownSource && quickMediaRoot.shownSource.audio ? quickMediaRoot.shownSource.audio.muted : false

  // Moving the output slider unmutes (like the volume keys); the input slider leaves mic mute alone.
  function setOutVol(v) {
    const s = quickMediaRoot.shownSink
    if (!s || !s.audio) return
    s.audio.volume = Math.max(0, Math.min(1, v))
    if (s.audio.muted) s.audio.muted = false  // only a real unmute: writing it every move clicked
  }
  function setInVol(v) {
    const s = quickMediaRoot.shownSource
    if (s && s.audio) s.audio.volume = Math.max(0, Math.min(1, v))
  }
  function toggleOutMute() {
    const s = quickMediaRoot.shownSink
    if (s && s.audio) s.audio.muted = !s.audio.muted
  }
  function toggleInMute() {
    const s = quickMediaRoot.shownSource
    if (s && s.audio) s.audio.muted = !s.audio.muted
  }
  // Default switches are PERSISTED by WirePlumber (default-nodes state), so
  // a stray tap can silently break audio for every future stream — no-op on
  // the already-active device.
  function setDefaultSink(node) {
    if (!node) return
    const key = QuickModels.audioNodeKey(node)
    if (key && key === QuickModels.audioNodeKey(quickMediaRoot.shownSink)) return
    Pipewire.preferredDefaultAudioSink = node
  }
  function setDefaultSource(node) {
    if (!node) return
    const key = QuickModels.audioNodeKey(node)
    if (key && key === QuickModels.audioNodeKey(quickMediaRoot.shownSource)) return
    Pipewire.preferredDefaultAudioSource = node
  }
  // Binds the candidate nodes so .audio/.properties/.description are live.
  PwObjectTracker { objects: [quickMediaRoot.pwSink, quickMediaRoot.pwSource] }
  PwObjectTracker { objects: quickMediaRoot.displaySinks }
  PwObjectTracker { objects: quickMediaRoot.displaySources }
  PwObjectTracker { objects: quickMediaRoot.displayStreams }

  Process {
    id: defaultSinkProc
    command: ["pactl", "get-default-sink"]
    stdout: StdioCollector {
      onStreamFinished: quickMediaRoot.defaultSinkName = (text || "").trim()
    }
  }
  Process {
    id: defaultSourceProc
    command: ["pactl", "get-default-source"]
    stdout: StdioCollector {
      onStreamFinished: quickMediaRoot.defaultSourceName = (text || "").trim()
    }
  }
  Timer {
    interval: 700
    running: root.shouldShow && root.quickMode && root.quickPaneKey === "media"
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      if (!defaultSinkProc.running) defaultSinkProc.running = true
      if (!defaultSourceProc.running) defaultSourceProc.running = true
    }
  }

  Component.onCompleted: {
    if (quickMediaRoot.pwSink) quickMediaRoot.heldSink = quickMediaRoot.pwSink
    if (quickMediaRoot.pwSource) quickMediaRoot.heldSource = quickMediaRoot.pwSource
    quickMediaRoot.refreshAudioModels()
    Services.Cava.hold(quickMediaRoot, quickMediaRoot.cavaWanted)
  }
  Component.onDestruction: Services.Cava.hold(quickMediaRoot, false)

  function pct(v) { return isFinite(v) ? Math.round(v * 100) + "%" : "" }

  // M3 widgets shared by the cards below (caelestia look, same as RecordPanel).
  component IconBtn: Menu.MenuIconBtn { fontScale: root.uiFontScale }
  component CardTitle: Row {
    property string icon
    property string label
    spacing: 8
    Menu.MenuGlyphTile { glyph: parent.icon; fontScale: root.uiFontScale; anchors.verticalCenter: parent.verticalCenter }
    Text {
      text: parent.label; color: Style.m3onSurface; font.family: root.uiSans; font.pixelSize: root.fontPx(13)
      font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter
    }
  }

  // Row heights follow the type scale so the cards never clip on the larger panel.
  readonly property int devRowH: Math.max(30, root.fontPx(11) + 12)
  readonly property int streamRowH: Math.max(36, root.fontPx(11) + 18)

  ColumnLayout {
    anchors.fill: parent
    spacing: 12

    // Now playing: the bar media popup's card (BarComponents.MediaCard).
    BarComponents.MediaCard {
      Layout.fillWidth: true
      Layout.minimumHeight: implicitHeight
      live: root.shouldShow && root.quickMode && root.quickPaneKey === "media"
      fontScale: root.uiFontScale
      cavaOn: quickMediaRoot.cavaWanted
      radius: Style.menuPaneRadius
    }

    // Output / input: header with mute + big percent, master slider, M3 radio device list.
    // Sized to the content, every device shown (no scrolling). fillHeight stays false
    // explicitly: layouts inherit it from the cards' row-filling.
    RowLayout {
      Layout.fillWidth: true
      Layout.fillHeight: false
      spacing: 10
      Repeater {
        model: [
          { title: "Output", icon: "󰕾", empty: "No output devices", out: true },
          { title: "Input", icon: "󰍬", empty: "No input devices", out: false }
        ]
        delegate: Rectangle {
          id: devCard
          required property var modelData
          readonly property bool isOut: modelData.out
          readonly property var devItems: isOut ? (quickMediaRoot.displaySinks || []) : (quickMediaRoot.displaySources || [])
          readonly property var activeNode: isOut ? quickMediaRoot.shownSink : quickMediaRoot.shownSource
          readonly property bool muted: isOut ? quickMediaRoot.outMuted : quickMediaRoot.inMuted
          readonly property real vol: isOut ? quickMediaRoot.outVol : quickMediaRoot.inVol
          Layout.fillWidth: true
          Layout.fillHeight: true
          implicitHeight: devInner.implicitHeight + 24
          radius: Style.menuRadiusLg
          color: Style.m3container
          ColumnLayout {
            id: devInner
            anchors.fill: parent
            anchors.margins: 12
            spacing: 6
            RowLayout {
              Layout.fillWidth: true
              spacing: 8
              Text {
                text: devCard.isOut
                  ? (devCard.muted ? "󰖁" : QuickModels.sinkGlyph(devCard.activeNode))
                  : (devCard.muted ? "󰍭" : QuickModels.sourceGlyph(devCard.activeNode))
                color: devCard.muted ? Style.red : Style.m3primary; font.family: root.uiFont; font.pixelSize: root.fontPx(14)
              }
              ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                  text: devCard.modelData.title; color: Style.m3onSurface
                  font.family: root.uiSans; font.pixelSize: root.fontPx(12); font.weight: Font.DemiBold
                }
                Text {
                  Layout.fillWidth: true
                  text: devCard.activeNode ? QuickModels.nodeLabel(devCard.activeNode) : devCard.modelData.empty
                  textFormat: Text.PlainText
                  color: Style.m3onSurfaceVariant; font.family: root.uiSans; font.pixelSize: root.fontPx(10); elide: Text.ElideRight
                }
              }
              Text {
                id: devPct
                text: !devCard.activeNode ? "–" : devCard.muted ? "Muted" : quickMediaRoot.pct(devCard.vol)
                color: devCard.muted ? Style.red : Style.m3primary
                font.family: root.uiSans; font.pixelSize: root.fontPx(18); font.weight: Font.DemiBold
                // Steady while the volume ticks: the device name and the mute button no longer shift.
                font.features: Style.fontTabular; horizontalAlignment: Text.AlignRight
                Layout.minimumWidth: hundred.advanceWidth
                TextMetrics { id: hundred; font: devPct.font; text: "100%" }
                font.variableAxes: Style.opsz(root.fontPx(18))
              }
              IconBtn {
                icon: devCard.isOut ? (devCard.muted ? "󰖁" : "󰕾") : (devCard.muted ? "󰍭" : "󰍬")
                tone: devCard.muted ? Style.red : Style.m3onSurfaceVariant
                onClicked: devCard.isOut ? quickMediaRoot.toggleOutMute() : quickMediaRoot.toggleInMute()
              }
            }
            Menu.MenuSlider {
              Layout.fillWidth: true
              fontScale: root.uiFontScale; detents: true
              value: devCard.vol
              dimmed: devCard.muted
              onMoved: function(v) { devCard.isOut ? quickMediaRoot.setOutVol(v) : quickMediaRoot.setInVol(v) }
            }
            Menu.MenuDivider { Layout.fillWidth: true; visible: devList.visible }
            // Every device listed (the card grows to fit; no scrolling), once there is another one than the header's.
            Column {
              id: devList
              visible: devCard.devItems.some(n => QuickModels.audioNodeKey(n) !== QuickModels.audioNodeKey(devCard.activeNode))
              Layout.fillWidth: true
              spacing: 0
              Repeater {
                model: devCard.devItems
                delegate: Rectangle {
                  id: devRow
                  required property var modelData
                  readonly property bool active: QuickModels.audioNodeKey(devCard.activeNode) === QuickModels.audioNodeKey(modelData)
                    && QuickModels.audioNodeKey(modelData) !== ""
                  width: parent.width
                  height: quickMediaRoot.devRowH
                  radius: Style.menuRowRadius
                  color: devMa.containsMouse ? Style.m3stateHover : "transparent"
                  Behavior on color { ColorAnimation { duration: Style.menuStateMs } }
                  RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 10
                    Rectangle {
                      Layout.preferredWidth: root.fontPx(12); Layout.preferredHeight: root.fontPx(12); radius: width / 2
                      color: "transparent"
                      border.width: 2
                      border.color: devRow.active ? Style.m3primary : Style.m3outline
                      Behavior on border.color { ColorAnimation { duration: Style.menuStateMs } }
                      Rectangle {
                        anchors.centerIn: parent; width: parent.width / 2; height: width; radius: width / 2
                        color: Style.m3primary; visible: devRow.active
                      }
                    }
                    Text {
                      text: devCard.isOut ? QuickModels.sinkGlyph(devRow.modelData) : QuickModels.sourceGlyph(devRow.modelData)
                      color: devRow.active ? Style.m3primary : Style.m3onSurfaceVariant; font.family: root.uiFont; font.pixelSize: root.fontPx(11)
                      Layout.preferredWidth: root.listSlot; horizontalAlignment: Text.AlignHCenter
                    }
                    Text {
                      Layout.fillWidth: true
                      text: QuickModels.nodeLabel(devRow.modelData)
                      textFormat: Text.PlainText
                      color: devRow.active ? Style.m3onSurface : Style.m3onSurfaceVariant
                      font.family: root.uiSans; font.pixelSize: root.fontPx(11); elide: Text.ElideRight
                      font.weight: devRow.active ? Font.Medium : Font.Normal
                    }
                    Text {
                      // The one in use: the big percent above.
                      text: !devRow.active && devRow.modelData && devRow.modelData.audio ? quickMediaRoot.pct(devRow.modelData.audio.volume) : ""
                      color: Style.m3onSurfaceVariant; font.family: root.uiSans; font.pixelSize: root.fontPx(10)
                      Layout.minimumWidth: root.fontPx(28); horizontalAlignment: Text.AlignRight; font.features: Style.fontTabular
                    }
                  }
                  MouseArea {
                    id: devMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: devCard.isOut ? quickMediaRoot.setDefaultSink(devRow.modelData) : quickMediaRoot.setDefaultSource(devRow.modelData)
                  }
                }
              }
            }
            // Pack from the top: the card with fewer devices spread its rows, its header and slider sat lower than
            // the neighbour's.
            Item { Layout.fillHeight: true }
          }
        }
      }
    }

    // Stream mixer: one slider row per playback stream. Sized to its rows (up to 4,
    // then it scrolls).
    Rectangle {
      Layout.fillWidth: true
      Layout.preferredHeight: mixInner.implicitHeight + 24
      radius: Style.menuRadiusLg
      color: Style.m3container
      ColumnLayout {
        id: mixInner
        anchors.fill: parent
        anchors.margins: 12
        spacing: 6
        RowLayout {
          Layout.fillWidth: true
          spacing: 10
          CardTitle { icon: "󰝚"; label: "Stream mixer" }
          Text {
            visible: (quickMediaRoot.displayStreams || []).length > 0   // none: the empty line below
            text: (quickMediaRoot.displayStreams || []).length + " active"
            color: Style.m3onSurfaceVariant; font.family: root.uiSans; font.pixelSize: root.fontPx(10)
          }
          Item { Layout.fillWidth: true }
          // Tonal pill: the full mixer (profiles, ports) lives in pavucontrol. Shown only once it is
          // installed (asahi/dnf.sh): a missing one made it a dead button.
          Menu.MenuPill {
            visible: DesktopEntries.byId("org.pulseaudio.pavucontrol") !== null
            icon: "󰕾"; label: "pavucontrol"; bg: Style.m3secondaryContainer; fontScale: root.uiFontScale
            onClicked: root.execAndClose(["pavucontrol"])
          }
        }
        Item {
          Layout.fillWidth: true
          Layout.preferredHeight: quickMediaRoot.streamRowH
          visible: (quickMediaRoot.displayStreams || []).length === 0
          Menu.MenuEmptyState { anchors.centerIn: parent; quiet: true; fontScale: root.uiFontScale; glyph: "󰝚"; title: "No active streams" }
        }
        Flickable {
          Layout.fillWidth: true
          Layout.preferredHeight: Math.min(streamCol.implicitHeight, 4 * (quickMediaRoot.streamRowH + 2))
          visible: (quickMediaRoot.displayStreams || []).length > 0
          clip: true
          contentHeight: streamCol.implicitHeight
          boundsBehavior: Flickable.StopAtBounds
          ScrollBar.vertical: Menu.MenuScrollBar { id: streamScroll; autoHide: false }
          Column {
            id: streamCol
            width: parent.width - (streamScroll.overflow ? streamScroll.implicitWidth + 4 : 0)
            spacing: 2
            Repeater {
              model: quickMediaRoot.displayStreams || []
              delegate: Rectangle {
                id: streamRow
                required property var modelData
                readonly property var audio: modelData ? modelData.audio : null
                readonly property bool muted: streamRow.audio ? streamRow.audio.muted : false
                readonly property real vol: streamRow.audio ? streamRow.audio.volume : 0
                width: parent.width
                height: quickMediaRoot.streamRowH
                radius: Style.menuRowRadius
                color: streamMa.containsMouse ? Style.m3stateHover : "transparent"
                Behavior on color { ColorAnimation { duration: Style.menuStateMs } }
                MouseArea { id: streamMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                RowLayout {
                  anchors.fill: parent
                  anchors.leftMargin: 8
                  anchors.rightMargin: 6
                  spacing: 12
                  // The app's own icon (PipeWire's application.icon-name, else its desktop entry by binary / name), the
                  // note disc when none resolves. Muted: grey at 40 % under a slashed speaker; a click mutes / unmutes.
                  Item {
                    Layout.preferredWidth: root.fontPx(21); Layout.preferredHeight: root.fontPx(21)
                    readonly property var props: QuickModels.nodeProps(streamRow.modelData)
                    readonly property string bin: String(props["application.process.binary"] || "")
                    readonly property string app: String(props["application.name"] || "")
                    // An icon name only (the app sets it: a URL or path would be fetched / opened).
                    readonly property string iconName: /^[\w.+-]+$/.test(props["application.icon-name"] || "") ? props["application.icon-name"] : ""
                    // deApps: re-run the lookup once a rescan finished. heuristicLookup("") returns some entry: ask only
                    // with a name.
                    readonly property var entry: root.deApps
                      && ((bin && DesktopEntries.heuristicLookup(bin)) || (app && DesktopEntries.heuristicLookup(app)) || null)
                    Rectangle {
                      anchors.fill: parent; radius: width / 2
                      visible: appIcon.status !== Image.Ready
                      color: streamRow.muted ? Style.m3containerHigh : Style.m3secondaryContainer
                      Text {
                        anchors.centerIn: parent; text: "󰝚"; color: streamRow.muted ? Style.m3outline : Style.m3secondary
                        font.family: root.uiFont; font.pixelSize: root.fontPx(12)
                      }
                    }
                    Image {
                      id: appIcon
                      anchors.fill: parent
                      source: root.resolveIconUrl(parent.iconName || (parent.entry && parent.entry.icon) || "")
                      sourceSize: Qt.size(width * 2, height * 2)
                      visible: status === Image.Ready
                      opacity: streamRow.muted ? 0.4 : 1
                      Behavior on opacity { NumberAnimation { duration: Style.menuStateMs } }
                      layer.enabled: streamRow.muted
                      layer.effect: MultiEffect { saturation: -1 }
                    }
                    Text {
                      visible: streamRow.muted && appIcon.visible
                      anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: -2
                      text: "󰖁"; color: Style.red
                      font.family: root.uiFont; font.pixelSize: root.fontPx(10)
                    }
                    MouseArea {
                      anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                      onClicked: if (streamRow.audio) streamRow.audio.muted = !streamRow.audio.muted
                    }
                  }
                  // App, and under it what it plays (the tab title, else the track of its one playing player).
                  ColumnLayout {
                    readonly property var info: QuickModels.streamInfo(streamRow.modelData, quickMediaRoot.streamPlayers)
                    Layout.preferredWidth: Math.round(parent.width * 0.32)
                    Layout.maximumWidth: Layout.preferredWidth
                    spacing: 0
                    Text {
                      Layout.fillWidth: true
                      textFormat: Text.PlainText
                      text: parent.info.name
                      color: streamRow.muted ? Style.m3onSurfaceVariant : Style.m3onSurface
                      font.family: root.uiSans; font.pixelSize: root.fontPx(11); font.weight: Font.Medium; elide: Text.ElideRight
                    }
                    Text {
                      Layout.fillWidth: true
                      visible: parent.info.detail !== ""
                      textFormat: Text.PlainText   // tab titles come from web pages
                      text: parent.info.detail
                      color: Style.m3onSurfaceVariant
                      font.family: root.uiSans; font.pixelSize: root.fontPx(9); elide: Text.ElideRight
                    }
                  }
                  Menu.MenuSlider {
                    Layout.fillWidth: true
                    fontScale: root.uiFontScale; detents: true; wheelSteps: false
                    value: streamRow.vol
                    dimmed: streamRow.muted
                    onMoved: function(v) { if (streamRow.audio) streamRow.audio.volume = v }
                  }
                  Text {
                    Layout.preferredWidth: root.fontPx(34)
                    horizontalAlignment: Text.AlignRight
                    text: streamRow.muted ? "Muted" : quickMediaRoot.pct(streamRow.vol)
                    color: streamRow.muted ? Style.red : Style.m3onSurface
                    font.family: root.uiSans; font.pixelSize: root.fontPx(11); font.weight: Font.DemiBold; font.features: Style.fontTabular
                  }
                  IconBtn {
                    icon: streamRow.muted ? "󰖁" : "󰕾"
                    tone: streamRow.muted ? Style.red : Style.m3onSurfaceVariant
                    onClicked: if (streamRow.audio) streamRow.audio.muted = !streamRow.audio.muted
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
