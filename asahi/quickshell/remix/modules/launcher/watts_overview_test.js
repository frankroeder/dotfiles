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

if (failed) {
  console.log(failed + " failed");
  process.exit(1);
}
console.log("watts overview ok");
