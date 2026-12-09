// Numbers for the battery pane's 24 h plot and its Sleep card.
// QML: import "watts_overview.js" as Watts
// Node: require("./watts_overview.js")
//
// Awake draw is UPower's rate. Sleep is a measured line from idle.log
// (wake time, duration, watts). "Gained" is charging and is not a sleep draw.

var MIN_SLEEP_S = 30 * 60

function dayDraw(bins) {
  let min = Infinity
  let max = 0
  let sum = 0
  let n = 0
  for (let i = 0; i < (bins || []).length; i++) {
    const w = bins[i]
    if (!(w > 0)) continue
    if (w < min) min = w
    if (w > max) max = w
    sum += w
    n++
  }
  if (!n) return null
  return { min: min, max: max, avg: sum / n, count: n }
}

// Every logged sleep: { t0, t1, w, ac, mode }. w = measured watts, NaN when it charged. mode = mem_sleep's pick at the
// mark ("… in deep"); untagged lines predate the tag (2026-12-09), when every kernel here slept in s2idle only.
var SLEEP_RE = /^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}) slept (\d+)h(\d+)m( on AC)?, (used|gained) [\d.]+ Wh(?: \(([\d.]+) W\))?(?: in (\w+))?/

function sleepRows(text) {
  const out = []
  const lines = String(text || "").split("\n")
  for (let i = 0; i < lines.length; i++) {
    const m = lines[i].match(SLEEP_RE)
    if (!m) continue
    const wake = Date.parse(m[1].replace(" ", "T")) / 1000
    if (!isFinite(wake)) continue
    const dur = (Number(m[2]) * 60 + Number(m[3])) * 60
    out.push({ t0: wake - dur, t1: wake, w: m[5] === "used" ? Number(m[6]) : NaN, ac: !!m[4], mode: m[7] || "s2idle" })
  }
  return out
}

// The ones that touch the last 24 h.
function sleepSpans(text, nowMs) {
  const now = (nowMs || Date.now()) / 1000
  return sleepRows(text).filter(s => s.t1 >= now - 86400 && s.t0 <= now)
}

// The plotted sleeps: on battery, measured, at least 30 min. A short nap reads mostly the wake-up
// spike; on AC the battery delta is not the sleep draw (one read 0.15 W).
function sleepMarks(spans) {
  return (spans || []).filter(s => !s.ac && s.w > 0 && s.t1 - s.t0 >= MIN_SLEEP_S)
}

// UPower logs nothing in s2idle, so the rate from before a sleep was held across it and counted as
// awake draw. A bin whose middle lies in any logged sleep reads 0, like charging.
function maskSleep(bins, spans, fromS, binS) {
  return bins.map((w, i) => {
    const mid = fromS + (i + 0.5) * binS
    return w > 0 && (spans || []).some(s => mid >= s.t0 && mid < s.t1) ? 0 : w
  })
}

function sleepLabel(sleeps) {
  if (!sleeps || !sleeps.length) return ""
  let min = Infinity
  let max = 0
  for (let i = 0; i < sleeps.length; i++) {
    if (sleeps[i].w < min) min = sleeps[i].w
    if (sleeps[i].w > max) max = sleeps[i].w
  }
  const num = min === max ? min.toFixed(2) : min.toFixed(2) + "–" + max.toFixed(2)
  return "slept " + num + " W"
}

// Per sleep mode, every measured battery sleep of the log (sleepMarks): watts weighted by time asleep (Wh / h), that
// as % of the full charge per hour, the count, the first wake, and each sleep's watts (dots).
function modeStats(rows, fullWh) {
  const out = {}
  const marks = sleepMarks(rows)
  for (let i = 0; i < marks.length; i++) {
    const s = marks[i]
    const m = out[s.mode] || (out[s.mode] = { n: 0, h: 0, wh: 0, since: s.t1, dots: [] })
    const h = (s.t1 - s.t0) / 3600
    m.n++
    m.h += h
    m.wh += s.w * h
    m.dots.push({ w: s.w, t: s.t1 })
  }
  for (const k in out) {
    out[k].w = out[k].wh / out[k].h
    out[k].pctH = fullWh > 0 ? out[k].w / fullWh * 100 : NaN
  }
  return out
}

function clock(s) { return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0") }

// asahi-idle's thresholds "saver dim off" (s, saver 0 = none) → the steps idle takes; sleep = off + its minute.
function idleSteps(text) {
  const v = String(text || "").trim().split(/\s+/).map(Number)
  if (v.length !== 3 || v.some(x => !isFinite(x))) return []
  const steps = v[0] > 0 ? [{ name: "saver", t: v[0] }] : []
  steps.push({ name: "dim", t: v[1] }, { name: "lock", t: v[2] }, { name: "sleep", t: v[2] + 60 })
  return steps.map(s => ({ name: s.name, t: s.t, at: clock(s.t) }))
}

// Holds (asahi-idle why --json) that stop the sleep step only vs. every idle step (stay-awake, idle inhibitors).
var SLEEP_ONLY = ["claude", "external", "audio", "suspend-failed"]
function idleHolds(holds) {
  const out = { all: [], sleep: [] }
  for (let i = 0; i < (holds || []).length; i++) {
    const h = holds[i]
    const sleepOnly = SLEEP_ONLY.indexOf(h.kind) >= 0 || (h.kind === "inhibitor" && !/idle/.test(h.what || ""))
    out[sleepOnly ? "sleep" : "all"].push(h.who)
  }
  return out
}

// Sleep card: `asahi-idle modes` (key=value lines) as three depths of sleep plus the kernel properties behind them
// (facts: key, value, key, value per row — /sys/power left, the apple_sleep driver right). A step is "on" (a suspend
// uses it), "offered" (listed, not the default), "next" (an installed kernel has it: a reboot away) or "off".
function sleepModes(text) {
  const p = {}
  String(text || "").split("\n").forEach(l => { const i = l.indexOf("="); if (i > 0) p[l.slice(0, i)] = l.slice(i + 1).trim() })
  if (!p.mem_sleep) return { kernel: "", steps: [], facts: [], idle: { source: "", battery: [], ac: [] } }
  const listed = p.mem_sleep.replace(/[\[\]]/g, "").split(/\s+/)
  const cur = (/\[(\w+)\]/.exec(p.mem_sleep) || [])[1]
  const state = m => cur === m ? "on" : listed.indexOf(m) >= 0 ? "offered" : "off"
  const short = v => String(v || "").split(".fc")[0]   // 7.3.0-55.fc45.aurora.aarch64 → 7.3.0-55
  const idle = state("s2idle")
  const deep = state("deep") !== "off" ? state("deep") : p.next ? "next" : "off"
  return {
    kernel: short(p.kernel),
    steps: [
      { name: "s2idle", state: idle, note: { on: "in use", offered: "fallback", off: "not offered" }[idle] },
      { name: "deep", state: deep,
        note: { on: "in use", offered: "offered, not default", next: "reboot → " + short(p.next), off: "not in this kernel" }[deep] },
    ].concat(p.disk ? [{ name: "hibernate", state: "offered", note: "available" }] : []),   // only a kernel with /sys/power/disk
    facts: ["mem_sleep", p.mem_sleep, "sleep-tested", p.tested ? "yes" : "no",
      "state", p.state || "—", "deep", p.deep || "—",
      "disk", p.disk || "—", "untested_commit", p.untested_commit || "—"],
    idle: { source: p.source || "", battery: idleSteps(p.idle_battery), ac: idleSteps(p.idle_ac) }
  }
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = { dayDraw: dayDraw, sleepRows: sleepRows, sleepSpans: sleepSpans, sleepMarks: sleepMarks, maskSleep: maskSleep,
    sleepLabel: sleepLabel, sleepModes: sleepModes, modeStats: modeStats, idleSteps: idleSteps, idleHolds: idleHolds, clock: clock }
}
