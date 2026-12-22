.pragma library

// Low / critical battery cards (BatteryAlerts.qml; was asahi-battery-alertd). `next(state, pct, plugged, now)` →
// { state, card }: card = [title, body, timeout ms, urgency] or null. Low once at ≤ 20 %, critical at ≤ 10 % again every
// minute; the low card asks for Power Saver (BatteryAlerts adds the buttons), and after an alert the charger gets one short low-urgency "Charging" card (the shell keeps one "Asahi
// Battery" card and never times a critical one out).
var LOW = 20
var CRITICAL = 10
var REPEAT_MS = 60000
var REARM = 3   // re-armed only above 23 %: a 20 ↔ 21 % wobble on battery warned again each time (omarchy #21446)

function initial() { return { warned: false, criticalAt: 0 } }

function next(s, pct, plugged, now) {
  if (plugged || pct > LOW + REARM) {
    return { state: initial(), card: plugged && s.warned ? ["Charging · " + pct + "%", "", 4000, "low"] : null }
  }
  if (pct > LOW) return { state: s, card: null }
  if (pct <= CRITICAL) {
    if (s.criticalAt > 0 && now - s.criticalAt < REPEAT_MS) return { state: s, card: null }
    return { state: { warned: true, criticalAt: now },
      card: ["Critical battery", "Battery at " + pct + "%. Connect charger.", 30000, "critical"] }
  }
  if (s.warned) return { state: s, card: null }
  return { state: { warned: true, criticalAt: s.criticalAt }, card: ["Low battery", "Battery at " + pct + "%.", 30000, "normal"] }
}

// The Battery pane's Hold also sets charge_behaviour `auto-discharge` (drain on the charger down to the limit). The kernel
// forgets it at a reboot while UPower keeps the limit: 75/80 with `[auto]` stayed above 80 % again (2026-12-20). sh -c,
// $1 = the battery's sysfs folder: a limit below 100 and `[auto]` = set it again (Full sets the limit to 100).
var DRAIN_SH = 'read -r end <"$1/charge_control_end_threshold" && [ "$end" -lt 100 ] || exit 0; '
  + 'case "$(cat "$1/charge_behaviour")" in *"[auto]"*auto-discharge*) echo auto-discharge >"$1/charge_behaviour" ;; esac'

if (typeof module !== "undefined" && module.exports) module.exports = { next: next, initial: initial, LOW: LOW, CRITICAL: CRITICAL, DRAIN_SH: DRAIN_SH }
