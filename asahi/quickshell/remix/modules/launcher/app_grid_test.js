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

assert(/onCurrentIndexChanged: if \(currentIndex >= 0 && root\.keysOwn\) Qt\.callLater\(grid\.follow\)/.test(qml)
  && /function follow\(\)[\s\S]{0,700}scrollAnim\.restart\(\)/.test(qml) && !/positionViewAtIndex\(/.test(qml),
  "arrow keys scroll only as far as the focused row needs, on the spring (hover and open do not scroll; no jump)");
assert(/Key_PageDown[\s\S]{0,120}pageStep/.test(qml) && /Key_PageUp[\s\S]{0,120}pageStep/.test(qml),
  "PageUp / PageDown move a screenful");
assert(/function toggle\(\)[\s\S]{0,160}root\.keysOwn = false/.test(qml),
  "an open starts without key ownership (centering before the card has a size hid the first row)");
assert(/onVisibleChanged:[\s\S]{0,220}positionViewAtBeginning\(\)/.test(qml),
  "opening the grid starts at the top");
assert(/function armKeys\(\)/.test(qml) && /Key_Down[\s\S]{0,80}armKeys\(\)/.test(qml),
  "arrow keys take the selection from the pointer");
assert(/keysOwn[\s\S]{0,400}< 8/.test(qml),
  "a scroll jitter under the cursor does not retarget the highlight");
assert(/model: ScriptModel \{ values: root\.appIds \}/.test(qml) && /onAppsChanged: Qt\.callLater\(root\.syncIds\)/.test(qml),
  "the grid's model is the app ids, taken once per rescan (a new entry array reset the selection to the first app)");
assert(/return \(l\.deApps \|\| \[\]\)/.test(qml) && !/applications\.values/.test(qml),
  "apps from the launcher's deApps (the last finished scan), never applications.values");
assert(/required property string modelData[\s\S]{0,400}DesktopEntries\.byId\(modelData\)/.test(qml) && /cell\.entry\?\.icon/.test(qml),
  "cells look their entry up by id, null-safe (a rescan deletes the swapped-out entry objects)");
assert(/function syncIds\(\)[\s\S]{0,200}syncedQuery[\s\S]{0,120}grid\.currentIndex = 0\s+scrollAnim\.stop\(\)[^\n]*\n\s+grid\.positionViewAtBeginning\(\)/.test(qml)
  && /onTextChanged: root\.query = text$/m.test(qml),
  "a new query selects the first app once the ids moved (reset at the keystroke, the diff carried it to the old first app)");

if (failed) {
  console.log(failed + " failed");
  process.exit(1);
}
console.log("app grid scroll ok");
