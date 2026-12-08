#!/usr/bin/env node
"use strict";

const fs = require("fs");
const path = require("path");
const qml = fs.readFileSync(path.join(__dirname, "AppGrid.qml"), "utf8");

let failed = 0;
function assert(cond, msg) {
  if (cond) console.log("ok  " + msg);
  else { failed += 1; console.log("FAIL  " + msg); }
}

assert(/onCurrentIndexChanged: if \(currentIndex >= 0 && root\.keysOwn\) \{[\s\S]*positionViewAtIndex\(i, GridView\.Center\)/.test(qml),
  "arrow keys keep the focused app in the middle of the grid (hover and open do not center)");
assert(/function toggle\(\)[\s\S]{0,160}root\.keysOwn = false/.test(qml),
  "an open starts without key ownership (centering before the card has a size hid the first row)");
assert(/onTextChanged:[\s\S]{0,120}positionViewAtBeginning\(\)/.test(qml),
  "a new filter jumps back to the first match");
assert(/onVisibleChanged:[\s\S]{0,220}positionViewAtBeginning\(\)/.test(qml),
  "opening the grid starts at the top");
assert(/function armKeys\(\)/.test(qml) && /Key_Down[\s\S]{0,80}armKeys\(\)/.test(qml),
  "arrow keys take the selection from the pointer");
assert(/keysOwn[\s\S]{0,400}< 8/.test(qml),
  "a scroll jitter under the cursor does not retarget the highlight");

if (failed) {
  console.log(failed + " failed");
  process.exit(1);
}
console.log("app grid scroll ok");
