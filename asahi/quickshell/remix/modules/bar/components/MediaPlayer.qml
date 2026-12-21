import QtQuick
import Quickshell.Widgets
import "../../../"
import "../../../services" as Services

// Now-playing chip (serpantinum MediaFace): art thumb + title / artist. Click = MediaPanel,
// middle = play/pause, right = next. Accent thumb ring while playing; title scrolls on hover only
// (a free-running marquee would repaint the bar every frame).
Item {
  id: root

  property var barHost: null
  property real maxChipWidth: 260
  property bool panelOpen: false
  signal toggled()
  // Notch budget from BarHost: on the notched panel the title may run up to the cutout's wall; 380 caps the chip on
  // notchless externals.
  readonly property int chipCap: root.barHost && root.barHost.notchInset > 0 ? root.maxChipWidth : Math.min(root.maxChipWidth, 380)
  readonly property int thumb: 24
  // The chip's smallest form is the thumb alone: under ~8 characters of title the text goes (two lines of "…" said
  // nothing), and without room for the thumb the chip goes too (never half a chip at the notch wall).
  readonly property int thumbWidth: root.thumb + 12
  readonly property bool thumbOnly: root.chipCap < 104
  readonly property real textMax: root.chipCap - root.thumb - 22

  // Uncapped wish (BarHost's temperature-fits check must not depend on the cap it feeds).
  readonly property real naturalWidth: root.thumb + 22 + Math.max(titleText.implicitWidth, artistText.implicitWidth)
  implicitWidth: root.thumbOnly ? root.thumbWidth : Math.min(root.chipCap, root.naturalWidth)
  implicitHeight: Style.barHeight

  readonly property bool hasMedia: Services.Players.hasPlayer
  readonly property bool playing: Services.Players.isPlaying
  visible: hasMedia && root.maxChipWidth >= root.thumbWidth

  HoverTint { down: chipMouse.pressed; lit: chipMouse.containsMouse || root.panelOpen }

  Rectangle {
    id: thumbBox
    x: 6
    anchors.verticalCenter: parent.verticalCenter
    width: root.thumb; height: root.thumb; radius: 7
    color: Style.m3primaryContainer
    border.width: 1.5
    border.color: root.playing ? Style.accent : Style.surface1
    Behavior on border.color { ColorAnimation { duration: 200 } }
    Text {
      anchors.centerIn: parent
      visible: Services.Players.shownArt === ""
      text: "󰎈"
      color: Style.accent
      font.family: Style.fontFamily
      font.pixelSize: 14
    }
    ClippingRectangle {
      anchors.fill: parent
      anchors.margins: 1.5
      radius: 6
      color: "transparent"
      visible: Services.Players.shownArt !== ""
      Image {
        anchors.fill: parent
        source: Services.Players.shownArt
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        retainWhileLoading: true   // the last cover until the new one decodes (it flashed the empty box per track)
        // The media popup card's backdrop size (MediaCard, always built): same url + size = a pixmap-cache hit, no decode.
        sourceSize: Qt.size(128, 128)
      }
    }
  }

  Item {
    id: textBox
    visible: !root.thumbOnly
    anchors.left: thumbBox.right
    anchors.leftMargin: 8
    anchors.verticalCenter: parent.verticalCenter
    width: Math.min(root.textMax, Math.max(titleText.implicitWidth, artistText.implicitWidth))
    height: titleText.height + artistText.height - 2
    clip: true

    Text {
      id: titleText
      // Overflowing titles slide to their end while hovered, then back.
      readonly property real overflow: Math.max(0, implicitWidth - textBox.width)
      readonly property bool sliding: chipMouse.containsMouse && overflow > 0
      x: sliding ? -overflow : 0
      width: sliding ? implicitWidth : textBox.width
      elide: sliding ? Text.ElideNone : Text.ElideRight
      Behavior on x { NumberAnimation { duration: Math.max(400, titleText.overflow * 18); easing.type: Easing.InOutSine } }
      textFormat: Text.PlainText
      wrapMode: Text.NoWrap
      maximumLineCount: 1
      text: Services.Players.shownTitle || "Media"
      font.family: Style.fontBar
      font.pixelSize: Style.barFontCaption + 1
      font.weight: Font.DemiBold
      color: root.barHost ? root.barHost.barForeground : Style.text
    }
    Text {
      id: artistText
      y: titleText.height - 2
      width: textBox.width
      textFormat: Text.PlainText
      wrapMode: Text.NoWrap
      maximumLineCount: 1
      text: Services.Players.shownArtist || Services.Players.name(Services.Players.active)
      font.family: Style.fontBar
      font.pixelSize: Style.barFontCaption - 1
      color: root.barHost ? Qt.alpha(root.barHost.barForeground, 0.72) : Style.barStripMuted
      elide: Text.ElideRight
    }
  }

  MouseArea {
    id: chipMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
    onClicked: (mouse) => {
      if (mouse.button === Qt.RightButton) Services.Players.next()
      else if (mouse.button === Qt.MiddleButton) Services.Players.playPause()
      else root.toggled()
    }
    onContainsMouseChanged: if (root.barHost) root.barHost.chipHovered("media", containsMouse)
  }
}
