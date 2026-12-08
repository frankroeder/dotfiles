// Numbers for the battery pane's 24 h plot.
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

// Every logged sleep that touches the last 24 h: { t0, t1, w, ac }. w = measured watts, NaN when it charged.
function sleepSpans(text, nowMs) {
  const now = (nowMs || Date.now()) / 1000
  const from = now - 86400
  const re = /^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}) slept (\d+)h(\d+)m( on AC)?, (used|gained) [\d.]+ Wh(?: \(([\d.]+) W\))?/
  const out = []
  const lines = String(text || "").split("\n")
  for (let i = 0; i < lines.length; i++) {
    const m = lines[i].match(re)
    if (!m) continue
    const wake = Date.parse(m[1].replace(" ", "T")) / 1000
    const dur = (Number(m[2]) * 60 + Number(m[3])) * 60
    if (!isFinite(wake) || wake < from || wake - dur > now) continue
    out.push({ t0: wake - dur, t1: wake, w: m[5] === "used" ? Number(m[6]) : NaN, ac: !!m[4] })
  }
  return out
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

if (typeof module !== "undefined" && module.exports) {
  module.exports = { dayDraw: dayDraw, sleepSpans: sleepSpans, sleepMarks: sleepMarks, maskSleep: maskSleep, sleepLabel: sleepLabel }
}
