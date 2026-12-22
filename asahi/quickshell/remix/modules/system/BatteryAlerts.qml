import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import "../../services" as Services
import "battery_alerts.js" as Alerts

// Low / critical battery cards (idea: caelestia's BatteryMonitor). Was asahi-battery-alertd, a bash loop waking every
// 30 s to read sysfs; this follows the bar's number (BarData.batteryPct, read on UPower's change signals): no wakeups of
// its own. Cards via notify-send as before (NotificationCenter's "Asahi Battery" rules: one card at a time,
// shown under Do Not Disturb). The critical repeat timer runs only while critical on battery.
Scope {
  id: root

  readonly property var dev: UPower.displayDevice
  readonly property int pct: Services.BarData.batteryPct >= 0 ? Services.BarData.batteryPct : 100
  readonly property bool plugged: !UPower.onBattery
  property var alertState: Alerts.initial()

  function check() {
    if (!root.dev.ready || Services.BarData.batteryPct < 0) return
    const r = Alerts.next(root.alertState, root.pct, root.plugged, Date.now())
    root.alertState = r.state
    if (!r.card) return
    const send = ["notify-send", "-a", "Asahi Battery", "-u", r.card[3], "-i", "battery-alert"]
    // The ask carries no -t: notify-send stops listening at its own timeout while the card pauses on hover (a Low
    // Power click after 30 s did nothing). The shell gives it 30 s (lifeMs).
    if (r.card[0] === "Low battery" && PowerProfiles.profile !== PowerProfile.PowerSaver && !saverAsk.running) {
      saverAsk.command = send.concat(["-A", "saver=Low Power", "-A", "no=Not now", r.card[0], r.card[1] + " Switch to Low Power?"])
      saverAsk.running = true
    } else Quickshell.execDetached(send.concat(["-t", String(r.card[2]), r.card[0], r.card[1]]))
  }
  // The low card's buttons (notify-send waits and prints the pick): Low Power until the charger is back.
  // No pick (timeout, dismissed, Not now) changes nothing.
  // Kept in a runtime file: the shell restarted in between (a crash) forgot it, and Low Power stayed on at the charger.
  FileView { id: byCardFile; path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/asahi-low-power-by-card"; blockLoading: true; printErrors: false }
  property bool saverByCard: false
  Component.onCompleted: root.saverByCard = byCardFile.text().trim() === "1"
  function setByCard(on) { if (root.saverByCard !== on) { root.saverByCard = on; byCardFile.setText(on ? "1" : "0") } }
  function endSaver() {
    if (!root.saverByCard) return
    PowerProfiles.profile = PowerProfile.Balanced
    root.setByCard(false)
  }
  function drainToLimit() { Quickshell.execDetached(["sh", "-c", Alerts.DRAIN_SH, "sh", "/sys/class/power_supply/macsmc-battery"]) }
  Process {
    id: saverAsk
    stdout: StdioCollector {
      onStreamFinished: {
        if (String(text || "").trim() !== "saver") return
        root.setByCard(true)
        PowerProfiles.profile = PowerProfile.PowerSaver
      }
    }
  }
  // Low Power turned off by hand: a later Low Power is his own pick, the charger must not reset it.
  Connections {
    target: PowerProfiles
    function onProfileChanged() { if (PowerProfiles.profile !== PowerProfile.PowerSaver) root.setByCard(false) }
  }
  onPctChanged: root.check()
  // The charger's chime (macOS MagSafe feel; ideas: Ryoku, end-4). UPower's first readings after a start only set the
  // baseline: chimes from 3 s on (on AC at start nothing changes, so a flag set by a change left the first unplug silent).
  property bool seenPlug: false
  onPluggedChanged: {
    root.check()
    if (root.plugged && root.seenPlug) { root.endSaver(); root.drainToLimit() }
    if (root.dev.ready && root.seenPlug)
      Quickshell.execDetached(["paplay", "/usr/share/sounds/freedesktop/stereo/" + (root.plugged ? "power-plug" : "power-unplug") + ".oga"])
  }
  Timer { interval: 3000; running: root.dev.ready; onTriggered: {
    root.seenPlug = true
    root.drainToLimit()
    if (root.plugged) root.endSaver()   // plugged in while the shell was down
  } }

  Timer {
    interval: 60000
    repeat: true
    running: !root.plugged && root.pct <= Alerts.CRITICAL
    onTriggered: root.check()
  }
}
