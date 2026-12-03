import QtQuick
import QtQuick.Shapes
import "../../"

// Ring gauge (caelestia CircularProgress): 270° track in the container tone,
// value arc in the accent with round caps and a small gap, icon + percent
// inside and the label underneath.
Item {
  id: dial
  property real value: 0
  property string label: ""
  property string icon: ""
  property string suffix: "%"
  property color accent: Style.m3primary
  // Optional tick across the ring at this value (0-100), e.g. the battery charge limit; < 0 = none.
  property real marker: -1
  property string fontFamily: Style.menuMono
  property string labelFamily: Style.menuSans

  readonly property real diameter: Math.max(8, Math.min(width, height - labelText.height - 6))
  readonly property real stroke: Math.max(4, Math.round(diameter * 0.075))
  readonly property real arcR: diameter / 2 - stroke / 2
  readonly property real start: -225
  readonly property real sweep: 270
  readonly property real gapDeg: (stroke * 1.6 / Math.max(1, arcR)) * 180 / Math.PI
  // Full scale (100 = percent); the speed test's dials use Mbit/s on a shared scale.
  property real maxValue: 100
  property real shown: 0
  readonly property real frac: Math.max(0.003, Math.min(1, shown / maxValue))
  // Centre text; a caller can swap it (the speed dials show "…" while a phase runs).
  property string readout: Math.round(shown) + suffix

  // Values landing in the first 0.4 s (read just after the pane is built: disk from the fastfetch cache, the first
  // battery / memory sample) snap: they swept from 0 / 100 on every Dashboard build. Later changes and the open sweep glide.
  property bool settled: false
  Timer { running: true; interval: 400; onTriggered: dial.settled = true }
  Behavior on shown { enabled: dial.settled && !!dial.Window.window && dial.Window.window.visible; MenuAnim {} }
  // `sweepDelay` >= 0: start empty and sweep to the value after that many ms, the number counting up with it (the
  // Dashboard's gauges, on the launcher's open). Off under reduced motion.
  property int sweepDelay: -1
  property bool swept: sweepDelay < 0
  onValueChanged: if (swept) shown = value
  Component.onCompleted: { if (sweepDelay < 0 || Style.reduceMotion) { swept = true; shown = value } else sweepTimer.start() }
  Timer { id: sweepTimer; interval: Math.max(1, dial.sweepDelay); onTriggered: { dial.settled = true; dial.swept = true; dial.shown = dial.value } }

  Item {
    id: ring
    width: dial.diameter
    height: dial.diameter
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.top: parent.top

    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer

      // remaining track
      ShapePath {
        strokeWidth: dial.stroke
        strokeColor: Qt.alpha(dial.accent, 0.20)
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        PathAngleArc {
          centerX: dial.diameter / 2; centerY: dial.diameter / 2
          radiusX: dial.arcR; radiusY: dial.arcR
          startAngle: dial.start + dial.sweep * dial.frac + dial.gapDeg
          sweepAngle: Math.max(0.5, dial.sweep * (1 - dial.frac) - dial.gapDeg)
        }
      }
      // value arc
      ShapePath {
        strokeWidth: dial.stroke
        strokeColor: dial.accent
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        PathAngleArc {
          centerX: dial.diameter / 2; centerY: dial.diameter / 2
          radiusX: dial.arcR; radiusY: dial.arcR
          startAngle: dial.start
          sweepAngle: dial.sweep * dial.frac
        }
      }
    }
    // marker tick: a radial line from inside to outside the ring
    Shape {
      id: tick
      readonly property real a: (dial.start + dial.sweep * Math.min(100, dial.marker) / 100) * Math.PI / 180
      readonly property real r0: dial.arcR - dial.stroke
      readonly property real r1: dial.arcR + dial.stroke * 0.6
      visible: dial.marker >= 0
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      ShapePath {
        strokeWidth: Math.max(2, Math.round(dial.stroke * 0.4))
        strokeColor: Style.m3onSurface
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        startX: dial.diameter / 2 + tick.r0 * Math.cos(tick.a); startY: dial.diameter / 2 + tick.r0 * Math.sin(tick.a)
        PathLine { x: dial.diameter / 2 + tick.r1 * Math.cos(tick.a); y: dial.diameter / 2 + tick.r1 * Math.sin(tick.a) }
      }
    }

    Column {
      anchors.centerIn: parent
      anchors.verticalCenterOffset: Math.round(dial.diameter * 0.03)
      spacing: 0
      Text {
        visible: dial.icon !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        text: dial.icon
        color: dial.accent
        font.family: dial.fontFamily
        font.pixelSize: Math.max(14, Math.round(dial.diameter * 0.28))
      }
      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        text: dial.readout
        font.features: Style.fontTabular
        color: dial.accent
        font.family: dial.labelFamily
        font.pixelSize: Math.max(10, Math.round(dial.diameter * 0.2))
        font.variableAxes: Style.opsz(Math.max(10, Math.round(dial.diameter * 0.2)))
        font.weight: Font.DemiBold
      }
    }
  }

  Text {
    id: labelText
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.top: ring.bottom
    anchors.topMargin: 6
    text: dial.label
    color: Style.m3onSurfaceVariant
    font.family: dial.labelFamily
    // Sized from the item height, not the diameter, so the ring can size from the label.
    font.pixelSize: Math.max(10, Math.round(dial.height * 0.09))
    font.weight: Font.Medium
  }
}
