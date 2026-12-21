import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Services.Mpris
import Quickshell.Widgets
import "../../../"
// Qualified sibling import: the launcher pane loads this file through a Loader, where qs never
// scanned this directory and a bare `WavySeekBar` is "not a type".
import "." as Components
import "../cava_bars.js" as CavaBars
import "../../../services" as Services
import "../../menu" as Menu

// Now-playing card (serpantinum's compact music card), shared by the bar's MediaPanel and the
// launcher's Media pane so both look alike: blurred art backdrop, vinyl disc, source pill, title /
// artist / album, wavy seek bar (+ times when the length is known), transport, in one row: disc (cava bars
// radiating from its rim) | text + seek bar | transport.
Rectangle {
  id: card

  // The owning window is shown: gates the position tick, the spinning disc and the wave.
  property bool live: true
  // Cava ring around the disc (the owner holds the shared cava).
  property bool cavaOn: false
  property real fontScale: Style.uiScale
  readonly property var p: Services.Players.active
  readonly property real len: Services.Players.length
  readonly property bool hasLen: len > 0
  readonly property bool playing: Services.Players.isPlaying
  readonly property bool hasArt: Services.Players.shownArt !== ""   // shown*: held through Chromium's blank between tracks
  // MprisPlayer.position re-estimates on read only: tick it while shown; hold a seek target 1 s
  // so the bar does not jump back before the player reports the new position.
  property real heldPos: -1
  readonly property real pos: card.heldPos >= 0 ? card.heldPos : (card.p ? card.p.position : 0)
  function seekTo(t) {
    card.heldPos = t
    seekHold.restart()
    card.p.position = t
  }
  // Apple Music lyrics strip under the row (Services.Lyrics). `lyricsT` 0..1 opens / closes it (200 ms, no overshoot:
  // the pane below must not bounce); the card grows by the strip, which fades with it (a snapped height jumped).
  readonly property bool lyricsOn: Services.Lyrics.shown
  readonly property real lyricsH: lyr.height + lyr.anchors.topMargin
  property real lyricsT: card.lyricsOn ? 1 : 0
  Behavior on lyricsT { id: lyricsB; enabled: card.live; Menu.MenuAnim { effects: true; exit: lyricsB.targetValue < 1 } }

  // Accent from the cover (end-4 PlayerControl, surface-dots MediaCard): the most colourful of four quantized colours,
  // its lightness set for the theme (light on dark panels, dark on paper); the theme accent without art. Once per track
// (Services.Players quantizes for every card).
  function vivid(c) { return c.hslSaturation * (1 - Math.abs(c.hslLightness - 0.5)) }
  property color accent: {
    const cs = card.hasArt ? Services.Players.artColors : []
    if (!cs.length) return Style.m3primary
    let best = cs[0]
    for (const c of cs) if (card.vivid(c) > card.vivid(best)) best = c
    return Qt.hsla(best.hslHue, Math.max(0.45, Math.min(0.85, best.hslSaturation)), Style.isDark ? 0.72 : 0.34, 1)
  }
  // Only while shown (`live`): a closed popup in every bar eased on each track; on open it now starts settled.
  Behavior on accent { enabled: card.live; ColorAnimation { duration: 400 } }

  function px(n) { return Math.round(n * card.fontScale) }
  function fmtTime(s) {
    s = Math.max(0, Math.round(s || 0))
    const h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), sec = ("0" + (s % 60)).slice(-2)
    return h > 0 ? h + ":" + ("0" + m).slice(-2) + ":" + sec : m + ":" + sec
  }

  color: Style.m3surfaceSolid
  radius: Style.menuRadiusLg
  implicitHeight: body.implicitHeight + 36 + card.lyricsH * card.lyricsT
  clip: true

  onLiveChanged: if (card.live && card.p) card.p.positionChanged()
  Timer {
    // Synced lyrics follow the line within a quarter second.
    interval: card.lyricsOn && Services.Lyrics.synced ? 250 : 1000; repeat: true
    running: card.live && card.playing
    onTriggered: card.p.positionChanged()
  }
  Timer { id: seekHold; interval: 1000; onTriggered: card.heldPos = -1 }

  // Upstream IconButton look: surface0 rounded square; prev/next glyph subtext0 → text on hover,
  // play text → accent on hover. `active` (shuffle / loop on) tints the glyph. Play says the state by shape
  // (end-4): paused = tonal circle, playing = solid accent squircle. Every button answers a press (layer + give).
  component CtlBtn: Rectangle {
    id: btn
    property string icon
    property int size: 32
    property bool primary: false
    property bool active: false
    property bool available: true
    readonly property bool down: btnMa.pressed
    readonly property bool solid: primary && card.playing
    signal clicked()
    implicitWidth: size; implicitHeight: size
    radius: primary && !card.playing ? size / 2 : primary ? Style.menuRadiusMd : Style.radius
    Behavior on radius { enabled: card.live; Menu.MenuAnim { fast: true } }   // play / pause also flips while hidden
    // Expressive: the solid (playing) button also leans in on hover.
    scale: Style.reduceMotion ? 1 : down ? 0.94 : solid && btnMa.containsMouse ? 1.06 : 1
    Behavior on scale { Menu.MenuAnim { fast: true } }
    color: solid ? card.accent : primary ? Qt.alpha(card.accent, btnMa.containsMouse ? 0.28 : 0.18)
      : btnMa.containsMouse ? Style.m3containerHigh : Style.m3container
    opacity: available ? 1 : 0.35
    Behavior on color { enabled: card.live; ColorAnimation { duration: Style.menuStateMs } }
    // The state layer; on the solid (playing) fill it is the on-accent ink (M3: the content colour), and it shows on hover
    // too: that fill has no hover colour of its own.
    Rectangle {
      anchors.fill: parent; radius: parent.radius
      color: btn.solid ? Qt.alpha(Style.menuOnAccent, btn.down ? 0.18 : 0.12) : Style.m3statePress
      opacity: btn.down || btn.solid && btnMa.containsMouse ? 1 : 0
      Behavior on opacity { NumberAnimation { duration: Style.menuStateMs } }
    }
    Text {
      anchors.centerIn: parent
      text: parent.icon
      color: parent.solid ? Style.menuOnAccent
        : parent.active ? card.accent
        : parent.primary ? card.accent
        : btnMa.containsMouse ? Style.m3onSurface : Style.m3onSurfaceVariant
      font.family: Style.fontMono
      font.pixelSize: Math.round(parent.size * (parent.primary ? 0.42 : 0.38))
      Behavior on color { enabled: card.live; ColorAnimation { duration: Style.menuStateMs } }
    }
    MouseArea {
      id: btnMa
      anchors.fill: parent
      hoverEnabled: true
      enabled: parent.available
      cursorShape: Qt.PointingHandCursor
      onClicked: parent.clicked()
    }
  }

  // Transport: shuffle · prev · play · next · loop (shuffle / loop only if the player has them).
  component Transport: RowLayout {
    spacing: card.px(14)
    CtlBtn {
      icon: "󰒟"; size: card.px(32)
      visible: !!(card.p && card.p.shuffleSupported)
      active: !!(card.p && card.p.shuffle)
      available: !!(card.p && card.p.canControl)
      onClicked: card.p.shuffle = !card.p.shuffle
    }
    CtlBtn {
      icon: "󰒮"; size: card.px(36)
      available: !!(card.p && card.p.canGoPrevious)
      onClicked: card.p.previous()
    }
    CtlBtn {
      icon: card.playing ? "󰏤" : "󰐊"; size: card.px(52); primary: true
      available: !!(card.p && card.p.canTogglePlaying)
      onClicked: card.p.togglePlaying()
    }
    CtlBtn {
      icon: "󰒭"; size: card.px(36)
      available: !!(card.p && card.p.canGoNext)
      onClicked: card.p.next()
    }
    CtlBtn {
      icon: card.p && card.p.loopState === MprisLoopState.Track ? "󰑘" : "󰑖"; size: card.px(32)
      visible: !!(card.p && card.p.loopSupported)
      active: !!(card.p && card.p.loopState !== MprisLoopState.None)
      available: !!(card.p && card.p.canControl)
      onClicked: card.p.loopState = card.p.loopState === MprisLoopState.None ? MprisLoopState.Playlist
        : card.p.loopState === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None
    }
  }

  // Wavy seek bar + elapsed / length. Without a track length (Players.length) the bar stays as an
  // animated placeholder: no progress, no handle, no times.
  component Seek: ColumnLayout {
    spacing: 6
    Components.WavySeekBar {
      Layout.fillWidth: true
      indeterminate: !card.hasLen
      value: card.hasLen ? card.pos / card.len : 0
      playing: card.playing
      live: card.live
      seekable: !!(card.p && card.p.canSeek && card.p.positionSupported)
      color: card.accent
      onSeek: (f) => card.seekTo(f * card.len)
    }
    RowLayout {
      Layout.fillWidth: true
      visible: card.hasLen
      Text {
        text: card.fmtTime(card.pos)
        color: Style.m3onSurfaceVariant
        font.family: Style.menuSans; font.pixelSize: card.px(12); font.weight: Font.DemiBold; font.features: Style.fontTabular
      }
      Item { Layout.fillWidth: true }
      Text {
        text: card.fmtTime(card.len)
        color: Style.m3onSurfaceVariant
        font.family: Style.menuSans; font.pixelSize: card.px(12); font.weight: Font.DemiBold; font.features: Style.fontTabular
      }
    }
  }

  // Backdrop in a rounded clip: plain `clip` is rectangular, so the blur's square corners
  // showed past the card radius (visible on light themes).
  ClippingRectangle {
    anchors.fill: parent
    anchors.margins: card.border.width  // inside the card's outline, which it would paint over
    radius: card.radius - card.border.width
    color: "transparent"
    // Backdrop: the cover, heavily blurred and washed with the surface so text stays legible.
    Image {
      id: backdrop
      anchors.fill: parent
      source: Services.Players.shownArt
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      retainWhileLoading: true   // a track change kept the old cover until the new one decoded (no one-frame dark flash)
      sourceSize: Qt.size(128, 128)
      visible: false
    }
    MultiEffect {
      anchors.fill: parent
      source: backdrop
      visible: card.hasArt && (backdrop.status === Image.Ready || backdrop.status === Image.Loading)
      blurEnabled: true
      blur: 1.0
      blurMax: 64
      opacity: 0.9
    }
    // Reference wash: base at 0.55 / 0.72 / 0.90 top to bottom.
    Rectangle {
      anchors.fill: parent
      gradient: Gradient {
        GradientStop { position: 0.0; color: Qt.alpha(card.color, 0.55) }
        GradientStop { position: 0.5; color: Qt.alpha(card.color, 0.72) }
        GradientStop { position: 1.0; color: Qt.alpha(card.color, 0.90) }
      }
    }
  }

  RowLayout {
    id: body
    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
    spacing: card.px(16)

    // Vinyl disc (upstream MusicPopup): round cover in a record with grooves and an accent-ringed
    // label; one turn per 25 s while shown, paused (and shrunk to 0.9) when not playing; a soft
    // accent glow sits behind it while playing (the cava ring instead, when it shows).
    Item {
      Layout.preferredWidth: disc.width + 14
      Layout.preferredHeight: disc.width + 14
      Layout.alignment: Qt.AlignVCenter
      Rectangle {
        anchors.centerIn: parent
        width: disc.width + 12; height: width; radius: width / 2
        color: card.accent
        opacity: card.playing && !ring.count ? 0.35 : 0
        scale: disc.scale
        Behavior on opacity { enabled: card.live; NumberAnimation { duration: 500 } }
        layer.enabled: opacity > 0   // the blur pass re-renders with the disc's pulse even when invisible
        layer.effect: MultiEffect { blurEnabled: true; blurMax: 32; blur: 1.0 }
      }
      // Ring: cava bars radiating from the rim, mirrored so both halves meet at the bottom.
      Repeater {
        id: ring
        model: card.cavaOn ? 48 : 0
        Item {
          required property int index
          readonly property real maxLen: card.px(14)
          anchors.centerIn: parent
          width: 3; height: disc.width + 2 * (maxLen + 3)
          rotation: index * 7.5
          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 3; radius: 1.5
            height: CavaBars.barHeight(Services.Cava.values[index < 24 ? index : 47 - index] || 0, parent.maxLen)
            y: parent.maxLen - height
            color: Qt.alpha(card.accent, 0.8)
          }
        }
      }
      Rectangle {
        id: disc
        anchors.centerIn: parent
        width: card.px(110); height: width; radius: width / 2
        color: Style.surface1
        scale: card.playing ? 1.0 : 0.9
        Behavior on scale { enabled: card.live; SpringAnimation { spring: 5.2; damping: 0.35; mass: 0.75 } }
        NumberAnimation on rotation {
          from: 0; to: 360; duration: 25000
          loops: Animation.Infinite
          running: card.live && !!card.p
          paused: running && !card.playing
        }
        ClippingRectangle {
          anchors.fill: parent
          radius: width / 2
          color: Style.mantle
          Text {
            anchors.centerIn: parent
            visible: !card.hasArt
            text: "󰝚"
            color: Style.overlay1
            font.family: Style.fontMono
            font.pixelSize: parent.width * 0.26
          }
          Image {
            anchors.fill: parent
            visible: card.hasArt
            source: Services.Players.shownArt
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            retainWhileLoading: true
            sourceSize: Qt.size(256, 256)
          }
          // Accent tint + grooves (alternating light / dark rings), as upstream.
          Rectangle { anchors.fill: parent; radius: width / 2; color: Qt.alpha(card.accent, 0.08); visible: card.hasArt }
          Repeater {
            model: [0.92, 0.84, 0.76, 0.68, 0.60, 0.52, 0.44]
            Rectangle {
              required property real modelData
              required property int index
              anchors.centerIn: parent
              width: parent.width * modelData; height: width; radius: width / 2
              color: "transparent"
              border.width: 1
              border.color: index % 2 === 0 ? "#ffffff" : "#000000"
              opacity: index % 2 === 0 ? 0.035 : 0.06
            }
          }
        }
        // Label: crust disc with an accent ring, surface2 centre, black spindle hole.
        Rectangle {
          anchors.centerIn: parent
          width: parent.width * 0.28; height: width; radius: width / 2
          color: Style.crust
          opacity: 0.96
          border.width: 1.5
          border.color: Qt.alpha(card.accent, 0.45)
          Rectangle {
            anchors.centerIn: parent
            width: parent.width * 0.68; height: width; radius: width / 2
            color: Style.surface2
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.18)
            Rectangle { anchors.centerIn: parent; width: parent.width * 0.38; height: width; radius: width / 2; color: "#0d0e15" }
          }
        }
      }
    }

    ColumnLayout {
      Layout.fillWidth: true
      Layout.alignment: Qt.AlignVCenter
      spacing: 2

      // Source pill: the player's app icon (the play / pause glyph without one) and name; with 2+ players a click cycles
      // (Players.pinned). Playing tints the pill and its name with the cover accent and springs the icon up; paused
      // shrinks and dims it, on the disc's spring.
      Rectangle {
        readonly property bool many: Services.Players.list.length > 1
        visible: !!card.p
        Layout.bottomMargin: 4
        implicitWidth: srcRow.implicitWidth + 16
        implicitHeight: card.px(22)
        radius: height / 2
        color: srcMa.containsMouse && many ? Style.m3containerHigh
          : card.playing ? Qt.alpha(card.accent, 0.2) : Qt.alpha(Style.m3container, 0.8)
        Behavior on color { enabled: card.live; ColorAnimation { duration: Style.menuStateMs } }
        Row {
          id: srcRow
          anchors.centerIn: parent
          spacing: 5
          Image {
            id: srcIcon
            readonly property string iconName: Services.Players.iconName(card.p)
            visible: status === Image.Ready
            source: srcIcon.iconName ? Quickshell.iconPath(srcIcon.iconName, true) : ""
            width: card.px(14); height: width
            sourceSize: Qt.size(width * 2, height * 2)
            opacity: card.playing ? 1 : 0.45
            Behavior on opacity { enabled: card.live; NumberAnimation { duration: Style.menuStateMs } }
            scale: card.playing ? 1.15 : 0.85
            Behavior on scale { enabled: card.live && !Style.reduceMotion; SpringAnimation { spring: 5.2; damping: 0.35; mass: 0.75 } }
            anchors.verticalCenter: parent.verticalCenter
          }
          Text {
            visible: !srcIcon.visible
            text: card.playing ? "󰐊" : "󰏤"
            color: card.playing ? card.accent : Style.m3onSurfaceVariant
            font.family: Style.fontMono; font.pixelSize: card.px(11)
            anchors.verticalCenter: parent.verticalCenter
          }
          Text {
            textFormat: Text.PlainText
            text: Services.Players.name(card.p)
              + (parent.parent.many ? "  ·  " + (Services.Players.list.indexOf(card.p) + 1) + "/" + Services.Players.list.length : "")
            color: card.playing ? card.accent : Style.m3onSurfaceVariant
            Behavior on color { enabled: card.live; ColorAnimation { duration: Style.menuStateMs } }
            font.family: Style.menuSans; font.pixelSize: card.px(11); font.weight: Font.Medium
            anchors.verticalCenter: parent.verticalCenter
          }
          Text {
            visible: parent.parent.many
            text: "󰑐"
            color: Style.m3onSurfaceVariant
            font.family: Style.fontMono; font.pixelSize: card.px(11)
            anchors.verticalCenter: parent.verticalCenter
          }
        }
        MouseArea {
          id: srcMa
          anchors.fill: parent
          hoverEnabled: true
          enabled: parent.many
          cursorShape: Qt.PointingHandCursor
          onClicked: Services.Players.cycle()
        }
      }
      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: card.p ? (Services.Players.shownTitle || "Unknown track") : "Nothing playing"
        color: Style.m3onSurface
        font.family: Style.menuSans; font.pixelSize: card.px(18); font.weight: Font.DemiBold; font.variableAxes: Style.opsz(card.px(18))
        elide: Text.ElideRight
      }
      Text {
        Layout.fillWidth: true
        visible: text !== ""
        textFormat: Text.PlainText
        text: card.p ? Services.Players.shownArtist : "Start a player — its controls show up here"
        color: Style.m3onSurfaceVariant
        font.family: Style.menuSans; font.pixelSize: card.px(14); font.weight: Font.Medium
        // The empty hint wraps (it elided to "its controls show …" beside the transport).
        wrapMode: card.p ? Text.NoWrap : Text.WordWrap
        elide: Text.ElideRight
      }
      Text {
        Layout.fillWidth: true
        visible: text !== ""
        textFormat: Text.PlainText
        text: Services.Players.shownAlbum
        color: Style.m3outline
        font.family: Style.menuSans; font.pixelSize: card.px(12)
        elide: Text.ElideRight
      }
      Seek { Layout.fillWidth: true; Layout.topMargin: 4 }
    }

    Transport { Layout.alignment: Qt.AlignVCenter; Layout.leftMargin: card.px(8) }
  }

  // Lyrics: three fixed rows (the card never jumps with the text), the sung line in the middle in the accent (word-timed:
  // filling word by word); a line change scrolls one row, a click seeks to the line. Unsynced lyrics: plain rows.
  ListView {
    id: lyr
    readonly property real rowH: card.px(22)
    readonly property int cur: Services.Lyrics.synced ? Services.Lyrics.indexAt(card.pos) : -1
    visible: card.lyricsT > 0
    opacity: card.lyricsT
    anchors { left: parent.left; right: parent.right; top: body.bottom; margins: 18; topMargin: 10 }
    height: lyr.rowH * 3
    clip: true
    interactive: !Services.Lyrics.synced
    boundsBehavior: Flickable.StopAtBounds
    currentIndex: -1
    model: Services.Lyrics.lines
    // Before the first row (no intro break) it waits in the bottom row.
    readonly property real wantY: Services.Lyrics.synced ? (lyr.cur - 1) * lyr.rowH : 0
    contentY: lyr.wantY
    // A new model puts the list back at 0 and the binding only fires on the next line: bound again (opened mid-song, the
    // strip showed the first lines until then), at once, no scroll from the top.
    property bool snapping: false
    onModelChanged: Qt.callLater(() => { lyr.forceLayout(); lyr.snapping = true; lyr.contentY = Qt.binding(() => lyr.wantY); lyr.snapping = false })
    Behavior on contentY { enabled: card.live && !lyr.snapping; NumberAnimation { duration: Style.reduceMotion ? 0 : 320; easing.type: Easing.OutCubic } }
    delegate: Text {
      id: row
      required property var modelData
      required property int index
      readonly property bool now: index === lyr.cur
      // Word-timed current line: the sung share of its width (Services.Lyrics.sungShare), -1 otherwise. Aimed one 250 ms
      // tick ahead while the fill glides there (fillB), so it lands on time instead of a tick late.
      readonly property real sung: now && modelData.words
        ? Services.Lyrics.sungShare(modelData, card.pos + (fillB.enabled && card.playing ? 0.25 : 0), s => rowFm.advanceWidth(s)) : -1
      width: lyr.width; height: lyr.rowH
      horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
      textFormat: Text.PlainText
      text: modelData.text   // a break row has none (its ring below)
      color: !now ? Style.m3onSurfaceVariant : sung >= 0 ? Qt.alpha(Style.m3onSurface, 0.6) : card.accent
      opacity: now || !Services.Lyrics.synced ? 1 : 0.6
      scale: now || !Services.Lyrics.synced ? 1 : 0.92
      font.family: Style.menuSans; font.pixelSize: card.px(14); font.weight: now ? Font.DemiBold : Font.Medium
      fontSizeMode: Text.HorizontalFit; minimumPixelSize: card.px(10)
      elide: Text.ElideRight
      Behavior on color { ColorAnimation { duration: Style.menuAnimMs } }
      Behavior on scale { NumberAnimation { duration: Style.reduceMotion ? 0 : 250; easing.type: Easing.OutCubic } }
      FontMetrics { id: rowFm; font: row.font }
      // The sung part: an accent copy over the unsung ink, clipped at the sung share of the drawn (fitted) width; only the
      // colour edge moves.
      Item {
        clip: true
        visible: row.sung >= 0
        height: row.height
        width: row.sung < 0 ? 0 : (row.width - row.contentWidth) / 2 + row.sung * row.contentWidth
        Behavior on width { id: fillB; enabled: card.live && !Style.reduceMotion; NumberAnimation { duration: 250 } }
        Text {
          width: row.width; height: row.height
          horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
          textFormat: Text.PlainText
          text: row.text
          color: card.accent
          font: row.font
          fontSizeMode: Text.HorizontalFit; minimumPixelSize: row.minimumPixelSize
          elide: Text.ElideRight
        }
      }
      // An instrumental break: a ring that fills once over it (no loop), the next line waiting below.
      Shape {
        id: brkRing
        readonly property real share: parent.now
          ? Math.max(0, Math.min(1, (card.pos - parent.modelData.t) / (parent.modelData.e - parent.modelData.t))) : 0
        visible: !!parent.modelData.brk
        anchors.centerIn: parent
        width: card.px(14); height: width
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
          fillColor: "transparent"; strokeColor: Qt.alpha(card.accent, 0.25); strokeWidth: 2
          PathAngleArc { centerX: brkRing.width / 2; centerY: brkRing.height / 2; radiusX: brkRing.width / 2 - 1; radiusY: radiusX; sweepAngle: 360 }
        }
        ShapePath {
          fillColor: "transparent"; strokeColor: card.accent; strokeWidth: 2; capStyle: ShapePath.RoundCap
          PathAngleArc {
            centerX: brkRing.width / 2; centerY: brkRing.height / 2; radiusX: brkRing.width / 2 - 1; radiusY: radiusX
            startAngle: -90; sweepAngle: 360 * brkRing.share
          }
        }
      }
      MouseArea {
        anchors.fill: parent
        enabled: Services.Lyrics.synced && !!(card.p && card.p.canSeek)
        cursorShape: Qt.PointingHandCursor
        onClicked: card.seekTo(parent.modelData.t)
      }
    }
  }

  // Lyrics on / off, in the corner (Apple Music once its extension sent lyrics).
  Rectangle {
    visible: Services.Lyrics.available
    anchors { top: parent.top; right: parent.right; margins: 10 }
    width: card.px(26); height: width; radius: width / 2
    color: lyrMa.containsMouse ? Style.m3containerHigh : Qt.alpha(Style.m3container, 0.8)
    Text {
      anchors.centerIn: parent
      text: Services.Lyrics.enabled ? "󱀡" : "󱀢"   // comment-quote (outline when off)
      color: Services.Lyrics.enabled ? card.accent : Style.m3onSurfaceVariant
      font.family: Style.fontMono; font.pixelSize: card.px(14)
    }
    MouseArea {
      id: lyrMa
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: Services.Lyrics.setEnabled(!Services.Lyrics.enabled)
    }
  }
}
