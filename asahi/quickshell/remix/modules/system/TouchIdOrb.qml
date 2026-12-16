import QtQuick
import QtQuick.Shapes
import "../../"
import "../menu" as Menu

// The Touch ID orb, shared by the lock screen (remix/lock.qml, no breathing there) and the shell's own prompts: a glass disc with a
// hairline ring and the glyph in the state's colour; once something happens the disc turns solid in that colour and
// the glyph takes the text-on-accent colour. No glow, no bold ring. It animates:
// the glyph breathes while it waits, an arc scans round the rim while the finger is read, and every other state lands
// with a small pop (the new glyph — check, crossed fingerprint — grows in). Expressive (2026-12, his direction; round at
// rest, no glow): a lit state floods the disc from the centre on a spring, reading pulls a hairline in onto the scan
// track, a match's check springs in with a turn, a no-match squashes the orb and shakes it. One-shots, none looping.
// view = touchid_model.js view(); its orb phase:
//   ready    ring + fingerprint in the accent, breathing   reading  solid second accent, scanning arc
//   nomatch  solid red      retry  solid amber             match    solid green, a check
//   failed   crossed fingerprint, solid red / amber (tone) off      a lock, dim ring (no Touch ID in play)
Item {
  id: orb

  property var view: ({ orb: "off", tone: "" })
  property bool live: true                // animate: false while hidden (no per-frame work)
  property bool breathe: true             // the waiting glyph's loop; the lock turns it off (it would redraw all lock long)
  readonly property string phase: view.orb
  property real size: 46
  implicitWidth: size
  implicitHeight: size

  readonly property color ink: phase === "reading" ? Style.vivid2 : phase === "match" ? Style.green
    : phase === "nomatch" ? Style.red : phase === "retry" ? Style.yellow
    : phase === "failed" ? (view.tone === "fail" ? Style.red : Style.yellow)
    : phase === "off" ? Style.menuInk : Style.vivid
  readonly property string glyph: phase === "match" ? "󰄬" : phase === "failed" ? "󰺱" : phase === "off" ? "󰌾" : "󰈷"
  // Lit once something happens: the disc goes solid. Not while it waits or when Touch ID is not in play.
  readonly property bool lit: phase !== "ready" && phase !== "off"
  readonly property color glass: Style.isDark ? Qt.darker(Style.menuBg, 1.25) : Qt.lighter(Style.menuBg, 1.04)

  // 1 → 0 → 1 while it waits for a finger.
  property real beat: 1
  SequentialAnimation on beat {
    running: orb.live && orb.breathe && orb.phase === "ready"
    loops: Animation.Infinite
    onRunningChanged: if (!running) orb.beat = 1
    NumberAnimation { to: 0; duration: 1400; easing.type: Easing.InOutSine }
    NumberAnimation { to: 1; duration: 1400; easing.type: Easing.InOutSine }
  }
  // A lit state lands: the glyph grows in (a match's check from further, with a turn); a miss squashes and shakes.
  // From `phase` itself: `lit` (a binding on it) still held the old phase here, so the start values are set here too.
  onPhaseChanged: {
    if (!orb.live || Style.reduceMotion || orb.phase === "ready" || orb.phase === "off") return
    landScale.from = orb.phase === "match" ? 0.2 : 0.5
    landTurn.from = orb.phase === "match" ? -50 : 0
    land.restart()
    if (orb.phase === "nomatch") squash.restart()
  }
  ParallelAnimation {
    id: land
    NumberAnimation {
      id: landScale
      target: mark; property: "scale"; to: 1; duration: 420
      easing.type: Easing.OutBack; easing.overshoot: 2.4
    }
    NumberAnimation {
      id: landTurn
      target: mark; property: "rotation"; to: 0; duration: 420
      easing.type: Easing.OutBack; easing.overshoot: 1.6
    }
  }
  // No match: wider and flatter in 70 ms, then round again on the fast spring while it shakes its head (−6 / 5 / −3 / 0).
  SequentialAnimation {
    id: squash
    ParallelAnimation {
      NumberAnimation { target: squashScale; property: "xScale"; to: 1.14; duration: 70; easing.type: Easing.OutQuad }
      NumberAnimation { target: squashScale; property: "yScale"; to: 0.86; duration: 70; easing.type: Easing.OutQuad }
    }
    ParallelAnimation {
      Menu.MenuAnim { target: squashScale; property: "xScale"; to: 1; fast: true }
      Menu.MenuAnim { target: squashScale; property: "yScale"; to: 1; fast: true }
      SequentialAnimation {
        NumberAnimation { target: squashShift; property: "x"; to: -6; duration: 50; easing.type: Easing.OutQuad }
        NumberAnimation { target: squashShift; property: "x"; to: 5; duration: 70; easing.type: Easing.InOutQuad }
        NumberAnimation { target: squashShift; property: "x"; to: -3; duration: 70; easing.type: Easing.InOutQuad }
        NumberAnimation { target: squashShift; property: "x"; to: 0; duration: 80; easing.type: Easing.OutQuad }
      }
    }
  }
  Item {
    anchors.fill: parent
    transform: [
      Scale { id: squashScale; origin.x: orb.size / 2; origin.y: orb.size / 2 },
      Translate { id: squashShift }
    ]
    Rectangle {
      id: disc
      anchors.fill: parent
      radius: width / 2
      color: orb.glass
      border.width: Math.max(1, orb.size * 0.028)
      border.color: Qt.alpha(orb.ink, orb.phase === "off" ? 0.55 : 1)
      Behavior on border.color { ColorAnimation { duration: 180 } }

      // The state's colour floods out from the centre (fast spring, a little past the rim) and drains back on the exit
      // curve. Each colour eases once, straight to its target (easing the disc toward an easing ink lagged the miss by 0.2 s).
      Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: orb.ink
        scale: orb.lit ? 1 : 0
        visible: scale > 0
        Behavior on color { ColorAnimation { duration: 180 } }
        Behavior on scale { id: flood; enabled: orb.live; Menu.MenuAnim { fast: flood.targetValue > 0; exit: flood.targetValue === 0 } }
      }
      // Reading: a hairline tightens from the rim onto the scan arc's track (default spring).
      Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: "transparent"
        border.width: Math.max(1, orb.size * 0.028)
        border.color: Qt.alpha(Style.menuOnAccent, 0.45)
        scale: orb.phase === "reading" ? 0.8 : 1
        opacity: orb.phase === "reading" ? 1 : 0
        visible: opacity > 0
        Behavior on scale { id: tighten; enabled: orb.live; Menu.MenuAnim { exit: tighten.targetValue === 1 } }
        Behavior on opacity { enabled: orb.live; Menu.MenuAnim { effects: true } }
      }

      // Reading: a quarter arc runs round inside the rim, in the glyph's colour.
      Shape {
        id: scan
        anchors.fill: parent
        visible: orb.phase === "reading"
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
          strokeColor: Qt.alpha(Style.menuOnAccent, 0.7)
          strokeWidth: Math.max(1.5, orb.size * 0.05)
          fillColor: "transparent"
          capStyle: ShapePath.RoundCap
          PathAngleArc {
            centerX: orb.size / 2; centerY: orb.size / 2
            radiusX: orb.size * 0.4; radiusY: orb.size * 0.4
            startAngle: -90; sweepAngle: 100
          }
        }
        RotationAnimator on rotation {
          running: orb.live && scan.visible
          from: 0; to: 360; duration: 900
          loops: Animation.Infinite
        }
      }
    }
    Text {
      id: mark
      anchors.centerIn: parent
      text: orb.glyph
      color: orb.lit ? Style.menuOnAccent : orb.ink
      Behavior on color { ColorAnimation { duration: 180 } }
      font.family: Style.menuMono
      font.pixelSize: orb.size * 0.52
      opacity: orb.phase === "ready" ? 0.45 + 0.55 * orb.beat : 1
    }
  }
}
