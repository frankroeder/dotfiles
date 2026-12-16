import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import "../../../"
import "../../../services" as Services
import "../../launcher/arg_commands.js" as ArgCommands

// Click-only chips: stay awake, night light, recorder, screen share, timer, updates (bell: Notifications.qml).
// Stay-awake / night-light / timer state follows files their scripts write (FileView watches).
RowLayout {
  id: root

  property bool updatesAvailable: false
  property bool stayAwake: false
  property int awakeLeft: 0   // seconds of a timed stay awake (":awake 2h"); 0 = until turned off
  property bool nightLightOn: false
  property int nightTemp: 3000
  readonly property Item nightChip: nightChipItem   // NightLightPanel hangs from it
  // Soonest asahi-timer (systemd user timers); left ticks locally between syncs.
  property int timerCount: 0
  property int timerLeft: 0
  property string timerUnit: ""
  property bool timerArmed: false
  property var barHost: null
  // BarHost grants each chip while the right side has room for it (REC first); what each costs, shown or not.
  property bool showCup: true
  property bool showNight: true
  property bool showRec: true
  property bool showShare: true
  property bool showTimer: true
  property bool showUpdates: true
  readonly property real cupWidth: cupRow.implicitWidth + 6 + root.spacing
  readonly property real nightWidth: root.nightLightOn ? Style.barIconSlot + root.spacing : 0
  readonly property real recWidth: recChip.wanted
    ? recGlyph.implicitWidth + (recChip.rec ? recRow.spacing + recText.implicitWidth : 0) + 8 + root.spacing : 0
  // Screen share (ideas: end-4 Privacy, mel-edo's island): xdph's stream node lives while an app shares a screen or
  // window, after its picker is gone; screen capture has no hardware light (the camera has its LED). Our recorder and
  // screenshots use screencopy, not xdph. Bound to PipeWire's node list: no polling.
  readonly property bool sharing: (Pipewire.nodes.values || []).some(n => String(n.name || "").startsWith("xdph-streaming"))
  readonly property real shareWidth: root.sharing ? Style.barIconSlot + root.spacing : 0
  readonly property real timerWidth: root.timerCount > 0
    ? timerGlyph.implicitWidth + timerRow.spacing + timerText.implicitWidth + 8 + root.spacing : 0
  readonly property real updatesWidth: root.updatesAvailable ? Style.barIconSlot + root.spacing : 0

  readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
  readonly property string nightLightStatePath: Quickshell.env("ASAHI_NIGHTLIGHT_STATE") || Quickshell.env("HOME") + "/.local/state/asahi/nightlight.json"   // env: asahi-nightlight's, tests
  readonly property string binDir: Quickshell.env("HOME") + "/.dotfiles/asahi/bin"
  readonly property color fg: barHost ? barHost.barForeground : Style.text

  spacing: 2

  // --- night light: asahi-nightlight rewrites nightlight.json in place.
  // asahi-nightlight rewrites the file in place (truncate, then write): a read in between is empty or cut short. Keep
  // the last state then — read as "off" it hid the chip and closed its popup on every slider step (flicker).
  function parseNightLight(raw) {
    let s = null
    try { s = JSON.parse(String(raw || "").trim()) } catch (e) { return }
    root.nightLightOn = !!s.on
    if (s.temperature > 0) root.nightTemp = s.temperature
  }
  FileView {
    id: nightLightFile
    path: root.nightLightStatePath
    watchChanges: true
    blockLoading: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.parseNightLight(nightLightFile.text())
    onTextChanged: root.parseNightLight(nightLightFile.text())
    onLoadFailed: root.nightLightOn = false
  }

  // --- stay awake: asahi-stay-awake creates / removes a flag file (the watch sees both).
  // A timed one holds the epoch second it ends at: the cup counts down and asks the script at that second (its
  // `expire` removes the ended flag and restarts hypridle: the chip and the idle chain are back, the OSD says "Off").
  FileView {
    id: awakeFile
    path: root.runtimeDir + "/asahi-stay-awake"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { root.stayAwake = true; awakeTick.until = parseInt(awakeFile.text()) || 0; awakeTick.sync() }
    onLoadFailed: { root.stayAwake = false; awakeTick.until = 0; root.awakeLeft = 0 }
  }
  Timer {
    id: awakeTick
    property int until: 0
    function sync() {
      root.awakeLeft = until > 0 ? Math.max(1, until - Math.floor(Date.now() / 1000)) : 0
      if (until > 0 && until <= Math.floor(Date.now() / 1000)) Quickshell.execDetached([root.binDir + "/asahi-stay-awake", "expire"])
    }
    interval: Math.max(1, Math.min(30, root.awakeLeft - 60)) * 1000   // minutes: every 30 s; the last minute shows (and ends on) seconds
    running: until > 0
    repeat: true
    onTriggered: sync()
  }

  // --- timers: asahi-timer touches a stamp on add/cancel; tick locally while one runs.
  function refreshTimers() { if (!timerProc.running) timerProc.running = true }
  Process {
    id: timerProc
    command: [root.binDir + "/asahi-timer", "list", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const list = JSON.parse(text.trim() || "[]")
          root.timerCount = list.length
          root.timerLeft = list.length ? list[0].left : 0
          root.timerUnit = list.length ? list[0].unit : ""
        } catch (e) {
          root.timerCount = 0
        }
      }
    }
  }
  FileView {
    path: root.runtimeDir + "/asahi-timer.stamp"
    watchChanges: true
    printErrors: false
    onFileChanged: root.refreshTimers()
  }
  // 1 s countdown while a timer runs (resync every 5 s catches expiry); new timers touch the stamp. Not under the lock /
  // saver (the bar is covered): it resyncs as it starts again. Display only: the timer rings from its own systemd unit.
  Timer {
    interval: 1000
    running: root.timerCount > 0 && !Services.BarData.paused
    repeat: true
    onRunningChanged: if (running) root.refreshTimers()
    onTriggered: {
      if (root.timerLeft > 0) root.timerLeft--
      if (root.timerLeft % 5 === 0) root.refreshTimers()
    }
  }
  Component.onCompleted: root.refreshTimers()
  Timer {
    id: disarmTimer
    interval: 3000
    onTriggered: root.timerArmed = false
  }

  Item {
    visible: root.showCup
    implicitWidth: cupRow.implicitWidth + 6
    implicitHeight: Style.barHeight

    Row {
      id: cupRow
      anchors.centerIn: parent
      spacing: 4
      Text {
        id: stayAwakeGlyph
        anchors.verticalCenter: parent.verticalCenter
        text: "󰅶"
        font.family: Style.fontFamily
        font.pixelSize: Style.barFontGlyph
        color: root.stayAwake ? Style.yellow : root.fg
      }
      Text {   // time left of a timed one, as the timer chip writes it
        visible: root.awakeLeft > 0
        anchors.verticalCenter: parent.verticalCenter
        text: ArgCommands.formatShort(root.awakeLeft)
        font.family: Style.fontFamily
        font.pixelSize: Style.barFontCaption
        font.bold: true
        color: root.fg
      }
    }

    HoverTint { down: chipMouse1.pressed; lit: chipMouse1.containsMouse }
    MouseArea {
      id: chipMouse1
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: Quickshell.execDetached([root.binDir + "/asahi-stay-awake", "toggle"])
    }
  }

  // Only while on (Launcher > Actions): frees room next to the notch. Click = warmth popup, right-click = off.
  Item {
    id: nightChipItem
    visible: root.nightLightOn && root.showNight
    implicitWidth: Style.barIconSlot
    implicitHeight: Style.barHeight

    Text {
      anchors.centerIn: parent
      text: "󰽥"
      font.family: Style.fontFamily
      font.pixelSize: Style.barFontGlyphTall
      color: Style.orange
    }

    HoverTint { down: chipMouse2.pressed; lit: chipMouse2.containsMouse }
    MouseArea {
      id: chipMouse2
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: mouse => {
        if (mouse.button === Qt.RightButton || !root.barHost) Quickshell.execDetached([root.binDir + "/asahi-nightlight", "toggle"])
        else root.barHost.togglePanel("night")
      }
      onContainsMouseChanged: if (root.barHost) root.barHost.chipHovered("night", containsMouse)
      // Wheel: warmer (up) / cooler (down), 250 K a notch; accumulates to 120 like the audio chips. A gesture's notches
      // go out as one step count 250 ms after the wheel stops: a run per notch raced (two runs set their own
      // temperature in turns: flicker, and each saw the other's value: a "Night light failed" card each).
      property real wheelAcc: 0
      property int wheelSteps: 0
      onWheel: wheel => {
        if (Math.abs(wheel.angleDelta.x) > Math.abs(wheel.angleDelta.y)) return
        wheelAcc += wheel.angleDelta.y
        if (Math.abs(wheelAcc) < 120) return
        wheelSteps += wheelAcc > 0 ? 1 : -1
        wheelAcc = 0
        nightWheelSend.restart()
      }
      Timer {
        id: nightWheelSend
        interval: 250
        onTriggered: {
          const n = chipMouse2.wheelSteps
          chipMouse2.wheelSteps = 0
          if (n !== 0) Quickshell.execDetached([root.binDir + "/asahi-nightlight", n > 0 ? "warmer" : "cooler", String(Math.abs(n))])
        }
      }
    }
  }

  // Recorder chip: only while recording, with the running clock. Click opens
  // the panel, right-click stops. Idle, the panel comes from Super+Alt+R.
  Item {
    id: recChip
    readonly property bool rec: Services.Recorder.running
    readonly property bool panelShown: !!root.barHost && root.barHost.openPanel === "rec"
    // Stays visible while the panel is open even after recording stops, so the chip
    // that opened it is still there to close it (it used to vanish and strand the popup).
    readonly property bool wanted: rec || panelShown
    visible: wanted && root.showRec
    Layout.preferredWidth: recRow.implicitWidth + 8
    implicitHeight: Style.barHeight

    // Mic level while the take records the mic (idea: omarchy #18359, a level line instead of its glow): the default
    // source linked into a stream (the tracker leaves out our own peak monitor). The monitor runs only then; its peak is
    // read 10× a second as -45…0 dB, quick to rise, slow to fall; none under reduceMotion. A still line while talking =
    // no sound captured.
    readonly property var mic: Pipewire.defaultAudioSource
    PwNodeLinkTracker { id: micLinks; node: recChip.rec ? recChip.mic : null }
    readonly property bool micTaken: {
      const groups = micLinks.linkGroups
      for (let i = 0; i < groups.length; i++) if (groups[i].source && recChip.mic && groups[i].source.id === recChip.mic.id) return true
      return false
    }
    property real level: 0
    PwNodePeakMonitor { id: micPeak; node: recChip.rec ? recChip.mic : null; enabled: recChip.rec && recChip.micTaken && !Style.reduceMotion && !Services.BarData.paused }
    Timer {
      interval: 100; repeat: true; running: micPeak.enabled
      onTriggered: {
        const db = 20 * Math.log10(Math.max(micPeak.peak, 1e-4))
        recChip.level = Math.max((db + 45) / 45, recChip.level * 0.6)
      }
      onRunningChanged: if (!running) recChip.level = 0
    }

    // Expressive: the chip is a red capsule that fills with the level from the left; the dot swells with it (10 Hz steps, no tween:
    // a 100 ms scale Behavior kept the bar animating every frame, 18 % of a core).
    Rectangle {
      visible: micPeak.enabled
      z: -2
      anchors { fill: parent; topMargin: Style.barChipInset; bottomMargin: Style.barChipInset }
      radius: height / 2; color: Qt.alpha(Style.red, 0.12)
      Rectangle {
        height: parent.height; radius: parent.radius; color: Qt.alpha(Style.red, 0.32)
        width: Math.max(height, parent.width * Math.min(1, recChip.level))
      }
    }

    RowLayout {
      id: recRow
      anchors.centerIn: parent
      spacing: 5
      Text {
        id: recGlyph
        text: "󰑋"
        font.family: Style.fontFamily; font.pixelSize: Style.barFontGlyph; color: Style.red
        // 1 Hz blink on the repaint the elapsed clock causes anyway (a pulse redrew the bar every frame).
        opacity: recChip.rec && Services.Recorder.elapsed % 2 ? 0.35 : 1
        scale: 1 + 0.3 * recChip.level
      }
      Text {
        id: recText
        visible: recChip.rec
        text: Services.Recorder.fmtElapsed(Services.Recorder.elapsed)
        font.family: Style.fontFamily; font.pixelSize: Style.barFontCaption; font.bold: true; color: Style.red
      }
    }

    HoverTint { down: chipMouse3.pressed; lit: chipMouse3.containsMouse }
    MouseArea {
      id: chipMouse3
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton && recChip.rec) Services.Recorder.stop()
        else if (root.barHost) root.barHost.togglePanel("rec")
      }
      onContainsMouseChanged: if (root.barHost) root.barHost.chipHovered("rec", containsMouse)
    }
  }

  // Screen-share chip: shown while sharing, nothing to click (stop the share in the app that runs it).
  Item {
    visible: root.sharing && root.showShare
    implicitWidth: Style.barIconSlot
    implicitHeight: Style.barHeight
    Text {
      anchors.centerIn: parent
      text: "󰹑"
      font.family: Style.fontFamily; font.pixelSize: Style.barFontGlyph; color: Style.red
    }
  }

  // Timer chip: first click arms (turns red, "cancel?"), a second click within 3 s cancels.
  Item {
    visible: root.timerCount > 0 && root.showTimer
    Layout.preferredWidth: timerRow.implicitWidth + 8
    implicitHeight: Style.barHeight

    RowLayout {
      id: timerRow
      anchors.centerIn: parent
      spacing: 5
      Text { id: timerGlyph; text: "󰔛"; font.family: Style.fontFamily; font.pixelSize: Style.barFontGlyphTall; color: root.timerArmed ? Style.red : Style.yellow }
      Text {
        id: timerText
        text: root.timerArmed ? "cancel?"
          : ArgCommands.formatShort(root.timerLeft) + (root.timerCount > 1 ? " +" + (root.timerCount - 1) : "")
        font.family: Style.fontFamily
        font.pixelSize: Style.barFontCaption
        font.bold: true
        color: root.timerArmed ? Style.red : root.fg
      }
    }

    HoverTint { down: chipMouse4.pressed; lit: chipMouse4.containsMouse }
    MouseArea {
      id: chipMouse4
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: {
        if (!root.timerArmed) { root.timerArmed = true; disarmTimer.restart(); return }
        root.timerArmed = false
        disarmTimer.stop()
        Quickshell.execDetached([root.binDir + "/asahi-timer", "cancel", root.timerUnit])
      }
    }
  }

  Item {
    visible: root.updatesAvailable && root.showUpdates
    implicitWidth: Style.barIconSlot
    implicitHeight: Style.barHeight

    Text {
      anchors.centerIn: parent
      text: "󰏖"
      font.family: Style.fontFamily
      font.pixelSize: Style.barFontGlyph
      color: Style.orange
    }

    HoverTint { down: chipMouse5.pressed; lit: chipMouse5.containsMouse }
    MouseArea {
      id: chipMouse5
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: if (root.barHost) root.barHost.quickRequested("updates")
    }
  }
}
