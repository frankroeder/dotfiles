#!/usr/bin/env node
"use strict";

const W = require("./watts_overview.js");

let failed = 0;
function assert(cond, msg) {
  if (cond) console.log("ok  " + msg);
  else { failed += 1; console.log("FAIL  " + msg); }
}

const day = W.dayDraw([-1, 0, 4, 6, -1]);
assert(day.min === 4 && day.max === 6 && day.avg === 5 && day.count === 2, "awake draw skips empty bins");
assert(W.dayDraw([-1, 0, 0]) === null, "no discharge means no average");

const now = Date.parse("2026-12-07T14:00:00");
const log = [
  "2026-12-07 13:35:25 slept 0h42m, used 2.43 Wh (3.44 W)",
  "2026-12-07 07:54:29 slept 7h3m, used 5.25 Wh (0.74 W)",
  "2026-12-07 09:55:40 slept 0h4m, used 1.42 Wh (17.82 W)",
  "2026-12-06 23:26:08 slept 0h38m, used 0.90 Wh (1.41 W)",
  "2026-12-05 09:09:11 slept 5h19m on AC, gained 7.43 Wh",
  "2026-12-07 08:30:00 slept 0h20m on AC, gained 0.40 Wh",
  "2026-12-07 08:00:00 slept 1h0m on AC, used 1.00 Wh (0.15 W)"
].join("\n");
const spans = W.sleepSpans(log, now);
assert(spans.length === 6, "every sleep inside the day is a span, short, gained and AC ones too (got " + spans.length + ")");
assert(spans.some(s => s.ac && isNaN(s.w)), "a gained sleep has no watts");
const marks = W.sleepMarks(spans);
assert(marks.length === 3, "marks: on battery, measured, at least 30 min (got " + marks.length + ")");
assert(marks[0].w === 3.44 && marks[1].w === 0.74, "reads the measured watts in log order");
assert(!marks.some(s => s.w === 0.15), "an AC sleep is no sleep draw (the charger fed it)");
assert(!marks.some(s => s.w === 17.82), "a 4 min reading is not a sleep");
assert(W.sleepLabel(marks) === "slept 0.74–3.44 W", "the caption is the range of measured sleep watts");
assert(W.sleepLabel([{ t0: 0, t1: 1, w: 1.52 }]) === "slept 1.52 W", "one sleep is a single figure");
assert(W.sleepLabel([]) === "", "no sleep, no caption");

// 4 bins of 15 min from 0: a sleep 900–2700 covers the middles of bins 1 and 2 (1350, 2250).
const masked = W.maskSleep([5, 3.9, 3.9, 8, -1], [{ t0: 900, t1: 2700 }], 0, 900);
assert(masked.join() === "5,0,0,8,-1", "the rate held through a sleep is not awake draw (got " + masked.join() + ")");
assert(W.dayDraw(masked).avg === 6.5, "the average counts awake bins only");

// Sleep card: `asahi-idle modes` lines → steps (s2idle, deep, hibernate) + facts (key, value, …).
const s2 = W.sleepModes("mem_sleep=[s2idle]\nstate=freeze mem\ndisk=\ndeep=N\nuntested_commit=N\ntested=\n"
  + "kernel=7.3.0-51.fc45.aurora.aarch64\nnext=7.3.0-55.fc45.aurora.aarch64\n");
assert(s2.steps.map(s => s.state).join() === "on,next" && s2.steps[1].note === "reboot → 7.3.0-55",
  "s2idle boot: deep is one reboot away, no hibernate row without /sys/power/disk");
assert(s2.facts.join("|") === "mem_sleep|[s2idle]|sleep-tested|no|state|freeze mem|deep|N|disk|—|untested_commit|N",
  "every kernel property, key then value");
const dp = W.sleepModes("mem_sleep=s2idle [deep]\ntested=/proc/device-tree/soc/sleep/apple,sleep-tested\nnext=7.3.0-55.fc45\n");
assert(dp.steps.map(s => s.state).join() === "offered,on" && dp.facts[3] === "yes", "[deep]: in use, s2idle the fallback");
assert(W.sleepModes("mem_sleep=[s2idle] deep\n").steps[1].state === "offered", "deep listed without the brackets is offered, not used");
assert(W.sleepModes("mem_sleep=[s2idle]\n").steps[1].note === "not in this kernel", "no deep and no installed kernel with it");
assert(W.sleepModes("mem_sleep=[s2idle]\ndisk=[platform] shutdown\n").steps[2].state === "offered", "a disk file is hibernate");
assert(W.sleepModes("").steps.length === 0, "no mem_sleep, no card");
const idleM = W.sleepModes("mem_sleep=[s2idle]\nidle_battery=0 150 300\nidle_ac=180 300 600\nsource=battery\n").idle;
assert(idleM.source === "battery" && idleM.battery.map(s => s.name + " " + s.at).join() === "dim 2:30,lock 5:00,sleep 6:00",
  "battery idle: no saver, sleep a minute after lock");
assert(idleM.ac.map(s => s.at).join() === "3:00,5:00,10:00,11:00", "AC idle: saver first");

// Mode tag: "in deep" at the end; untagged lines are s2idle (the only mode before the tag).
const rows = W.sleepRows("2026-12-10 07:00:00 slept 8h0m, used 3.20 Wh (0.40 W) in deep\n"
  + "2026-12-08 07:00:00 slept 4h0m, used 8.00 Wh (2.00 W)\n2026-12-07 07:00:00 slept 2h0m, used 2.00 Wh (1.00 W)\n"
  + "2026-12-06 07:00:00 slept 9h0m on AC, gained 3.00 Wh in s2idle\n2026-12-05 07:00:00 slept 0h10m, used 1.00 Wh (6.00 W)\n");
assert(rows.length === 5 && rows[0].mode === "deep" && rows[1].mode === "s2idle" && rows[3].mode === "s2idle" && rows[3].ac,
  "every sleep line parses, with its mode");
const st = W.modeStats(rows, 50);
assert(st.s2idle.n === 2 && Math.abs(st.s2idle.w - 10 / 6) < 1e-9 && Math.abs(st.s2idle.pctH - 10 / 6 / 50 * 100) < 1e-9,
  "s2idle: Wh over hours asleep (2 W for 4 h + 1 W for 2 h = 1.67 W), as % of the full charge per hour");
assert(st.deep.n === 1 && st.deep.w === 0.4 && st.deep.dots.length === 1, "deep apart; AC and short sleeps left out");
const hd = W.idleHolds([{ kind: "claude", who: "Claude Code" }, { kind: "window", who: "mpv" },
  { kind: "inhibitor", who: "tlp", what: "sleep" }, { kind: "inhibitor", who: "vlc", what: "idle" }]);
assert(hd.sleep.join() === "Claude Code,tlp" && hd.all.join() === "mpv,vlc", "sleep-only holds vs. idle-wide holds");

if (failed) {
  console.log(failed + " failed");
  process.exit(1);
}
console.log("watts overview ok");
