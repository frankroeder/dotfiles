#!/usr/bin/env node
"use strict";
// battery_alerts.js: low, critical (repeating each minute), then one Charging card on the charger.
const fs = require("fs");
const path = require("path");
const vm = require("vm");

const src = fs.readFileSync(path.join(__dirname, "battery_alerts.js"), "utf8").replace(".pragma library", "");
const A = {};
vm.runInNewContext(src + "\nA.next = next; A.initial = initial;", { A });

let failed = 0;
function check(ok, msg) { console.log((ok ? "ok  " : "FAIL  ") + msg); if (!ok) failed++; }

let s = A.initial();
let r = A.next(s, 50, false, 0);
check(r.card === null, "50 % on battery: nothing");
r = A.next(r.state, 20, false, 1000);
check(r.card && r.card[0] === "Low battery" && r.card[3] === "normal" && r.card[2] === 30000, "20 %: one Low battery card");
r = A.next(r.state, 18, false, 2000);
check(r.card === null, "still low: no second card");
r = A.next(r.state, 10, false, 3000);
check(r.card && r.card[0] === "Critical battery" && r.card[3] === "critical" && r.card[1] === "Battery at 10%. Connect charger.",
  "10 %: critical card");
r = A.next(r.state, 9, false, 30000);
check(r.card === null, "critical again within a minute: nothing");
r = A.next(r.state, 9, false, 63000);
check(r.card && r.card[0] === "Critical battery", "a minute later: the critical card again");
let w = A.next(A.initial(), 20, false, 0);
w = A.next(w.state, 21, false, 1000);
check(w.card === null && w.state.warned, "21 % after a low card: still armed off");
w = A.next(w.state, 20, false, 2000);
check(w.card === null, "back to 20 %: no second Low battery card");
check(A.next(A.initial(), 22, false, 0).card === null, "22 % fresh: no card");
w = A.next(A.next(w.state, 24, false, 3000).state, 20, false, 4000);
check(w.card && w.card[0] === "Low battery", "above 23 % then 20 % again: warns again");
r = A.next(r.state, 9, true, 64000);
check(r.card && r.card[0] === "Charging · 9%" && r.card[3] === "low" && r.card[2] === 4000, "charger after an alert: one Charging card");
r = A.next(r.state, 10, true, 65000);
check(r.card === null, "charging on: no more cards");
r = A.next(A.initial(), 30, true, 0);
check(r.card === null, "charger without an alert before: no Charging card");
r = A.next(A.initial(), 5, false, 0);
check(r.card && r.card[0] === "Critical battery", "starting at 5 %: critical at once (no low card first)");

// The Low Power ask waits for a click: notify-send with -A must not pass -t (it quits at its own timeout while the card
// pauses on hover).
const qml = fs.readFileSync(path.join(__dirname, "BatteryAlerts.qml"), "utf8");
const ask = (qml.match(/const send = .*/) || [""])[0];   // the one-line array (a [^\]] match stopped at r.card[3])
check(ask && ask.indexOf('"-t"') === -1 && /saverAsk\.command = send\.concat\(\["-A"/.test(qml), "Low Power ask: no -t on notify-send -A");

if (failed) { console.log("\n" + failed + " failed"); process.exit(1); }
console.log("\nall passed");
