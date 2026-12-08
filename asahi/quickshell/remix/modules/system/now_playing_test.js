#!/usr/bin/env node
"use strict";

const fs = require("fs");
const path = require("path");
const qml = fs.readFileSync(path.join(__dirname, "NowPlayingCard.qml"), "utf8");
const shell = fs.readFileSync(path.join(__dirname, "../../shell.qml"), "utf8");

let failed = 0;
function assert(cond, msg) {
  if (cond) console.log("ok  " + msg);
  else { failed += 1; console.log("FAIL  " + msg); }
}

assert(!/anchors \{\s*bottom:\s*true/.test(qml), "the card is not on the OSD anchor");
assert(!/bottom:\s*90/.test(qml), "the card does not use the OSD's bottom margin");
assert(/top:\s*true/.test(qml), "the card hangs from the top, with the toasts");
assert(/toastDrop/.test(qml) && /shownToasts/.test(qml), "a live toast deck pushes the card down");
assert(!/addHistory|addToast/.test(qml), "the card never enters the notification history");
assert(/notices:\s*notifCenter/.test(shell), "the shell hands it the notification center");

if (failed) {
  console.log(failed + " failed");
  process.exit(1);
}
console.log("now playing place ok");
