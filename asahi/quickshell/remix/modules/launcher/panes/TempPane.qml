import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Io
import "../../menu" as Menu
import "../../../"
import "../temp_display.js" as TempDisplay

// Temperatures pane: sensor groups from asahi-temperature.
// `root` is the LauncherWindow (fontPx, uiFont/uiSans, launcherGeom, quickMode, quickPaneKey, binDir, ...).
// M3 look (caelestia Performance): hero card with the average as a ring gauge, group cards with heat bars.
Item {
  property var root
  id: quickTempRoot
  anchors.fill: parent
  // full port of temp: parse/groups/hottest/bars/color/percent/proc/timer/UI (exact old, guards, live)
  property string tempOutput: ""
  property var tempSensors: []
  property var tempGroups: []
  property var tempRows: []
  // Open folds by title: a chip that comes or goes rebuilds the cards, a delegate flag was lost.
  property var openFolds: ({})
  function toggleFold(t) { const o = Object.assign({}, quickTempRoot.openFolds); o[t] = !o[t]; quickTempRoot.openFolds = o }
  property var tempValues: ({})
  property string tempStructureKey: ""
  property real average: NaN
  property real hottest: NaN
  property real coolest: NaN
  property int heat: 0   // TempDisplay.heatStep of the average
  readonly property color heatColor: tempSensors.length ? [Style.green, Style.yellow, Style.orange, Style.red][heat] : Style.m3onSurfaceVariant
  readonly property string fullClock: "full clock  ·  no throttling"
  property var tempFans: []
  // Kernel CPU throttling per cluster ({type, cur, max}; cur 0 = full clock).
  property var tempThrottle: []
  readonly property var throttled: (quickTempRoot.tempThrottle || []).filter(t => t.cur > 0)
  Component.onCompleted: {
    root.paneSeed("temp", quickTempRoot)
    if (quickTempRoot.tempOutput) quickTempRoot.parseTemperatures(quickTempRoot.tempOutput)
  }
  Component.onDestruction: root.paneKeep("temp", quickTempRoot, ["tempOutput"])

  function parseTemperatures(out) {
    const parsed = TempDisplay.parseTemperatures(out)
    const rows = TempDisplay.tempDisplayRows(parsed.groups)
    quickTempRoot.tempSensors = parsed.sensors
    quickTempRoot.tempGroups = parsed.groups
    quickTempRoot.average = parsed.average
    quickTempRoot.hottest = parsed.hottest ? parsed.hottest.value : NaN
    quickTempRoot.coolest = parsed.coolest ? parsed.coolest.value : NaN
    quickTempRoot.heat = TempDisplay.heatStep(parsed.average, quickTempRoot.heat)
    quickTempRoot.tempFans = parsed.fans || []
    quickTempRoot.tempThrottle = parsed.throttle || []
    const nextKey = TempDisplay.structureKey(rows)
    if (nextKey !== quickTempRoot.tempStructureKey) {
      quickTempRoot.tempRows = rows
      quickTempRoot.tempStructureKey = nextKey
    }
    quickTempRoot.tempValues = TempDisplay.valuesMap(rows)
  }
  function tempColor(value) {
    if (value >= 70) return Style.red
    if (value >= 55) return Style.orange
    if (value >= 45) return Style.yellow
    return Style.green
  }
  function tempPercent(value) { return Math.max(0, Math.min(1, (value - 25) / 55)) }
  function groupGlyph(title) {
    const t = String(title || "").toLowerCase()
    if (t.indexOf("nvme") >= 0) return "󰋊"
    if (t.indexOf("battery") >= 0) return "󰁹"
    if (t.indexOf("speaker") >= 0) return "󰓃"
    if (t.indexOf("smc") >= 0) return "󰘚"
    return "󰔏"
  }

  Process {
    id: tProc
    command: [root.binDir + "/asahi-temperature"]
    stdout: StdioCollector {
      onStreamFinished: {
        quickTempRoot.tempOutput = (text || "").trim()
        quickTempRoot.parseTemperatures(quickTempRoot.tempOutput)
      }
    }
  }
  Timer {
    interval: 2500; running: root.shouldShow && root.quickMode && root.quickPaneKey === "temp"; repeat: true; triggeredOnStart: true
    onTriggered: if (!tProc.running) tProc.running = true
  }

  // Sensor row: name + description, thin heat bar, °C value coloured by heat.
  // Width is bound to tempValues[sensorKey] so live polls do not rebuild the row
  // (a new Repeater delegate would restart the bar at 0).
  component SensorRow: RowLayout {
    property string name: ""
    property string desc: ""
    property string sensorKey: ""
    // A folded family: the hottest member's value, the coolest one for the range line, a chevron.
    property var memberKeys: []
    property bool open: false
    readonly property var memberValues: memberKeys.map(k => Number(quickTempRoot.tempValues[k])).filter(v => isFinite(v))
    readonly property real liveValue: {
      if (memberValues.length) return Math.max.apply(null, memberValues)
      const v = Number(quickTempRoot.tempValues[sensorKey])
      return isFinite(v) ? v : 0
    }
    readonly property real liveMin: memberValues.length ? Math.min.apply(null, memberValues) : liveValue
    spacing: 12
    ColumnLayout {
      Layout.fillWidth: true; Layout.preferredWidth: 3; spacing: 0
      Text {
        Layout.fillWidth: true; visible: name !== ""; text: name; color: Style.m3onSurface
        font.family: root.uiSans; font.pixelSize: root.fontPx(11); elide: Text.ElideRight
      }
      Text {
        Layout.fillWidth: true; visible: desc !== "" || memberKeys.length > 0; color: Style.m3onSurfaceVariant
        text: memberKeys.length ? memberKeys.length + " sensors  ·  " + liveMin.toFixed(0) + "–" + liveValue.toFixed(0) + "°C" : desc
        font.family: root.uiSans; font.pixelSize: root.fontPx(10); elide: Text.ElideRight
        font.features: memberKeys.length ? Style.fontTabular : Style.fontFeatures   // tnum on the numbers only (it spaces "Wi-Fi")
      }
    }
    Text {
      visible: memberKeys.length > 0
      text: "󰅂"; rotation: open ? 90 : 0
      color: Style.m3onSurfaceVariant; font.family: root.uiFont; font.pixelSize: root.fontPx(11)
      Behavior on rotation { enabled: !Style.reduceMotion; NumberAnimation { duration: 150 } }
    }
    // Fixed width (not a share of the row) so bars line up between the
    // expanded SMC card and the one-line header rows.
    Menu.MenuMeter {
      Layout.preferredWidth: Math.round(quickTempRoot.width * 0.26)
      value: quickTempRoot.tempPercent(liveValue)
      fill: quickTempRoot.tempColor(liveValue)
    }
    Text {
      Layout.preferredWidth: Math.round(root.fontPx(12) * 4.2); horizontalAlignment: Text.AlignRight   // room for "111.9°C"
      text: liveValue.toFixed(1) + "°C"; color: quickTempRoot.tempColor(liveValue)
      font.family: root.uiSans; font.features: Style.fontTabular; font.pixelSize: root.fontPx(12); font.weight: Font.DemiBold
    }
  }

  // A row that may fold a sensor family (`members`: the nine P0-cluster sensors): a click lists them below it.
  component FoldRow: ColumnLayout {
    id: fold
    property var row: ({})
    readonly property bool open: !!quickTempRoot.openFolds[fold.row.title]
    readonly property var members: row.members || []
    spacing: 8
    Item {
      Layout.fillWidth: true
      implicitHeight: foldHead.implicitHeight
      Rectangle {
        anchors.fill: parent; anchors.margins: -4; radius: Style.menuRowRadius
        color: foldMa.containsMouse ? Style.m3stateHover : "transparent"
        Behavior on color { ColorAnimation { duration: Style.menuStateMs } }
      }
      SensorRow {
        id: foldHead
        anchors.fill: parent
        name: fold.row.title || ""; desc: fold.row.desc || ""
        sensorKey: fold.row.path || fold.row.title || ""
        memberKeys: fold.members.map(m => m.path || m.title)
        open: fold.open
      }
      MouseArea {
        id: foldMa
        anchors.fill: parent; enabled: fold.members.length > 0
        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
        onClicked: quickTempRoot.toggleFold(fold.row.title)
      }
    }
    Repeater {
      model: fold.open ? fold.members : []
      delegate: SensorRow {
        required property var modelData
        Layout.fillWidth: true; Layout.leftMargin: 20
        name: modelData.title || ""; desc: modelData.desc || ""
        sensorKey: modelData.path || modelData.title || ""
      }
    }
  }

  ColumnLayout {
    anchors.fill: parent
    spacing: 12

    // Hero: the average of all sensors in the ring, as a word beside it, the spread on a scale; fans and throttling right.
    // Nothing here is laid out by a live value: the hottest sensor's name as headline changed on 17 of 23 polls (his report
    // 2026-12-22: "makes the text jump"), its description line came and went with it.
    Rectangle {
      Layout.fillWidth: true
      implicitHeight: heroRow.implicitHeight + 2 * Style.menuHeroPad
      radius: Style.menuPaneRadius
      color: Style.m3container
      RowLayout {
        id: heroRow
        anchors.fill: parent
        anchors.margins: Style.menuHeroPad
        spacing: Style.menuHeroGap
        Menu.MenuHudDial {
          Layout.preferredWidth: Math.round(90 * root.uiFontScale); Layout.preferredHeight: Layout.preferredWidth
          value: isFinite(quickTempRoot.average) ? Math.max(0, Math.min(100, quickTempRoot.average)) : 0
          accent: quickTempRoot.heatColor
          label: "Average"
          icon: "󰔏"
          suffix: "°C"
          fontFamily: root.uiFont
          labelFamily: root.uiSans
        }
        ColumnLayout {
          Layout.fillWidth: true
          spacing: 4
          Menu.MenuFadeText {   // what the average means: the ring beside it has the number
            Layout.fillWidth: true
            text: quickTempRoot.tempSensors.length ? TempDisplay.HEAT_WORDS[quickTempRoot.heat]
              : (quickTempRoot.tempOutput ? "No sensors" : "Loading sensors…")
            color: quickTempRoot.heatColor
            font.family: root.uiSans; font.pixelSize: root.fontPx(17); font.weight: Font.DemiBold
            font.variableAxes: Style.opsz(root.fontPx(17))
            elide: Text.ElideRight
          }
          Text {   // same wording as a folded row below
            Layout.fillWidth: true
            text: quickTempRoot.tempSensors.length
              ? quickTempRoot.tempSensors.length + " sensors  ·  " + quickTempRoot.coolest.toFixed(0) + "–" + quickTempRoot.hottest.toFixed(0) + "°C" : " "
            color: Style.m3onSurface; font.family: root.uiSans; font.features: Style.fontTabular
            font.pixelSize: root.fontPx(12); elide: Text.ElideRight
          }
          // Every sensor as a tick, the average as the bar (the Battery pane's sleep strip).
          Item {
            id: strip
            Layout.fillWidth: true
            Layout.maximumWidth: Math.round(quickTempRoot.width * 0.42)
            Layout.topMargin: 6
            implicitHeight: root.fontPx(16)
            opacity: quickTempRoot.tempSensors.length ? 1 : 0
            readonly property int from: 20
            readonly property int to: 100
            function at(v) { return Math.max(0, Math.min(1, (v - from) / (to - from))) * width }
            // The first values snap, later ones glide.
            property bool settled: false
            Timer { running: strip.width > 0 && quickTempRoot.tempSensors.length > 0; interval: 400; onTriggered: strip.settled = true }
            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width; height: 2; radius: 1
              color: Style.menuMeterTrack
            }
            Repeater {
              model: quickTempRoot.tempSensors.length
              delegate: Rectangle {
                required property int index
                readonly property real v: (quickTempRoot.tempSensors[index] || {}).value || 0
                x: Math.min(strip.width - width, strip.at(v))
                anchors.verticalCenter: parent.verticalCenter
                width: 2; height: 10; radius: 1
                color: Qt.alpha(quickTempRoot.tempColor(v), 0.55)
                Behavior on x { enabled: strip.settled && !Style.reduceMotion && root.shouldShow; Menu.MenuAnim {} }
              }
            }
            Rectangle {
              x: Math.min(strip.width - width, strip.at(quickTempRoot.average) - 1.5)
              anchors.verticalCenter: parent.verticalCenter
              visible: isFinite(quickTempRoot.average)
              width: 4; height: strip.height; radius: 2
              color: quickTempRoot.heatColor
              Behavior on x { enabled: strip.settled && !Style.reduceMotion && root.shouldShow; Menu.MenuAnim {} }
            }
          }
          Item {   // °C axis
            Layout.fillWidth: true
            Layout.maximumWidth: strip.Layout.maximumWidth
            Layout.topMargin: -3
            implicitHeight: root.fontPx(8) + 3
            opacity: strip.opacity
            Repeater {
              model: [20, 40, 60, 80, 100]
              delegate: Text {
                required property int modelData
                x: Math.max(0, Math.min(parent.width - width, strip.at(modelData) - width / 2))
                text: modelData + (modelData === strip.to ? "°C" : "")
                color: Style.m3onSurfaceVariant
                font.family: root.uiSans; font.features: Style.fontTabular; font.pixelSize: root.fontPx(8)
              }
            }
          }
        }
        // Fixed columns: an RPM that gains digits or a throttled cluster moves nothing.
        GridLayout {
          id: coolGrid
          visible: quickTempRoot.tempFans.length > 0 || quickTempRoot.tempThrottle.length > 0
          columns: 3
          columnSpacing: 8; rowSpacing: 6
          TextMetrics { id: clockW; text: quickTempRoot.fullClock; font.family: root.uiSans; font.pixelSize: root.fontPx(11) }
          TextMetrics { id: fanW; text: "8888 RPM  ·  8888–8888"; font.family: root.uiSans; font.features: Style.fontTabular; font.pixelSize: root.fontPx(11) }
          readonly property int valueW: Math.ceil(Math.max(clockW.advanceWidth, fanW.advanceWidth))
          Repeater {
            model: quickTempRoot.tempFans.length * 3
            delegate: Text {
              required property int index
              readonly property var fan: quickTempRoot.tempFans[Math.floor(index / 3)] || {}
              readonly property int col: index % 3
              Layout.row: Math.floor(index / 3); Layout.column: col
              Layout.preferredWidth: col === 2 ? coolGrid.valueW : -1
              text: col === 0 ? "󰈐" : col === 1 ? fan.displayLabel || fan.label || "Fan"
                : Math.round(fan.value || 0) + " RPM" + (isFinite(fan.min) && isFinite(fan.max) ? "  ·  " + fan.min + "–" + fan.max : "")
              color: col === 0 ? Style.m3primary : col === 1 ? Style.m3onSurface : Style.m3onSurfaceVariant
              font.family: col === 0 ? root.uiFont : root.uiSans
              font.features: col === 2 ? Style.fontTabular : Style.fontFeatures
              font.pixelSize: root.fontPx(col === 0 ? 13 : 11)
            }
          }
          // The kernel's cpufreq cooling: "full clock", or which cluster is held back and how far.
          Text {
            visible: quickTempRoot.tempThrottle.length > 0
            Layout.row: quickTempRoot.tempFans.length; Layout.column: 0
            text: "󰍛"
            color: quickTempRoot.throttled.length > 0 ? Style.orange : Style.m3primary
            font.family: root.uiFont; font.pixelSize: root.fontPx(13)
          }
          Text {
            visible: quickTempRoot.tempThrottle.length > 0
            Layout.row: quickTempRoot.tempFans.length; Layout.column: 1
            text: "CPU"
            color: Style.m3onSurface
            font.family: root.uiSans; font.pixelSize: root.fontPx(11)
          }
          Text {
            visible: quickTempRoot.tempThrottle.length > 0
            Layout.row: quickTempRoot.tempFans.length; Layout.column: 2
            Layout.preferredWidth: coolGrid.valueW
            wrapMode: Text.Wrap
            text: quickTempRoot.throttled.length === 0 ? quickTempRoot.fullClock
              : "throttled  ·  " + quickTempRoot.throttled.map(t => t.type.replace("cpufreq-", "") + " " + t.cur + "/" + t.max).join(", ")
            color: quickTempRoot.throttled.length > 0 ? Style.orange : Style.m3onSurfaceVariant
            font.family: root.uiSans; font.pixelSize: root.fontPx(11)
          }
        }
      }
    }

    // Sensor groups as cards.
    Flickable {
      id: tempFlick
      Layout.fillWidth: true; Layout.fillHeight: true
      clip: true
      contentHeight: tempCol.implicitHeight
      boundsBehavior: Flickable.StopAtBounds
      ScrollBar.vertical: Menu.MenuScrollBar { id: tempScroll }
      Menu.MenuEdgeFade { parent: tempFlick; surface: Style.m3surface; atTop: true; gutter: tempScroll.width }
      Menu.MenuEdgeFade { parent: tempFlick; surface: Style.m3surface; gutter: tempScroll.width }
      Menu.MenuEmptyState {
        parent: tempFlick
        anchors.centerIn: parent
        visible: (quickTempRoot.tempRows || []).length === 0
        fontScale: root.uiFontScale
        glyph: "󰔏"
        title: quickTempRoot.tempOutput ? "No sensors" : "Reading sensors…"
        detail: quickTempRoot.tempOutput ? "asahi-temperature listed no °C readings." : ""
      }
      Column {
        id: tempCol
        // Gutter so the scrollbar never paints over the cards.
        width: tempFlick.width - (tempScroll.overflow ? tempScroll.implicitWidth + 4 : 0)
        spacing: 12
        Repeater {
          model: quickTempRoot.tempRows || []
          delegate: Rectangle {
            id: groupCard
            required property var modelData
            readonly property bool single: modelData.kind === "item"
            readonly property var members: modelData.members || []
            readonly property bool open: !!quickTempRoot.openFolds[modelData.title]
            width: parent.width; height: groupCol.implicitHeight + 24
            radius: Style.menuRadiusLg
            color: headMa.containsMouse ? Qt.tint(Style.m3container, Style.m3stateHover) : Style.m3container
            Behavior on color { ColorAnimation { duration: Style.menuStateMs } }
            // A folded chip family (six speaker amps): the header lists its members on a click.
            MouseArea {
              id: headMa
              anchors { left: parent.left; right: parent.right; top: parent.top }
              height: headRow.height + 24
              enabled: groupCard.members.length > 0; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
              onClicked: quickTempRoot.toggleFold(modelData.title)
            }
            ColumnLayout {
              id: groupCol
              anchors.fill: parent; anchors.margins: 12
              spacing: 6   // with 8 the laptop's list scrolled by a few px
              RowLayout {
                id: headRow
                Layout.fillWidth: true
                spacing: 10
                Menu.MenuGlyphTile { glyph: quickTempRoot.groupGlyph(modelData.title); fontScale: root.uiFontScale }
                Text {
                  Layout.fillWidth: !single
                  text: modelData.title || ""; color: Style.m3onSurface
                  font.family: root.uiSans; font.pixelSize: root.fontPx(13); font.weight: Font.DemiBold; elide: Text.ElideRight
                }
                // Single-sensor group: the row sits right in the header.
                SensorRow {
                  visible: single && modelData.value !== null && modelData.value !== undefined
                  Layout.fillWidth: true; Layout.leftMargin: 8
                  name: ""; desc: modelData.desc || ""; sensorKey: modelData.path || modelData.title || ""
                  memberKeys: groupCard.members.map(m => m.path || m.title); open: groupCard.open
                }
              }
              Repeater {
                model: groupCard.open ? groupCard.members : []
                delegate: SensorRow {
                  required property var modelData
                  Layout.fillWidth: true; Layout.leftMargin: 40
                  name: modelData.title || ""; desc: modelData.desc || ""
                  sensorKey: modelData.path || modelData.title || ""
                }
              }
              Repeater {
                model: modelData.sensors || []
                delegate: FoldRow {
                  required property var modelData
                  Layout.fillWidth: true; Layout.leftMargin: 40
                  row: modelData
                }
              }
            }
          }
        }
      }
    }
  }
}
