#!/usr/bin/env node
"use strict";

const fs = require("fs");
const path = require("path");

const shipped = require("./temp_display.js");
if (typeof shipped.parseTemperatures !== "function" || typeof shipped.tempDisplayRows !== "function") {
  throw new Error("shipped temp_display.js did not export parseTemperatures/tempDisplayRows");
}

let failed = 0;
function assert(cond, msg) {
  if (cond) console.log("ok  " + msg);
  else {
    failed += 1;
    console.log("FAIL  " + msg);
  }
}

function rowTemps(row) {
  const nums = [];
  if (row.value !== null && row.value !== undefined) nums.push(row.value);
  const kids = row.sensors || [];
  for (let i = 0; i < kids.length; i++) {
    if (kids[i].value !== null && kids[i].value !== undefined) nums.push(kids[i].value);
  }
  return nums;
}

const fixturePath = path.join(__dirname, "fixtures", "asahi_temperature.stdout");
const stdout = fs.readFileSync(fixturePath, "utf8");
console.log("fixture " + fixturePath + " bytes " + stdout.length);

const parsed = shipped.parseTemperatures(stdout);
const multi = (parsed.groups || []).filter(function (g) { return (g.sensors || []).length >= 2; });
console.log("groups " + parsed.groups.length + " multi " + multi.length);
assert(multi.length >= 1, "fixture has a group with ≥2 sensors");

const rows = shipped.tempDisplayRows(parsed.groups);
console.log("display rows " + rows.length);
assert(rows.length > 0, "display model is non-empty");

let sawMultiGroup = false;
for (let i = 0; i < rows.length; i++) {
  const row = rows[i];
  assert(row.avg === undefined, "row[" + i + "] has no avg field");
  if (row.kind === "group") {
    sawMultiGroup = true;
    assert(row.value === null, "group row has no headline temperature (not avg)");
    const kids = row.sensors || [];
    assert(kids.length >= 2, "group row has nested sensors");
    for (let k = 0; k < kids.length; k++) {
      assert(kids[k].avg === undefined, "sensor child[" + k + "] has no avg");
      assert(typeof kids[k].value === "number", "sensor child[" + k + "] has one current value");
    }
  } else {
    assert(typeof row.value === "number", "item row[" + i + "] has exactly one temperature");
    assert((row.sensors || []).length === 0, "item row[" + i + "] has no nested sensors");
  }
}
assert(sawMultiGroup, "multi-sensor group is represented without an avg headline");

assert(parsed.heatpipe && parsed.heatpipe.value === 4.22, "heatpipe watts from SMC power rail");
assert((parsed.power || []).length >= 2, "power rails parsed");
assert((parsed.fans || []).length === 2, "both fans parsed");
assert(parsed.fans[0].value === 0 && parsed.fans[0].min === 2317, "idle fan keeps 0 RPM and min");
assert(parsed.fans[1].value === 2400 && parsed.fans[1].max === 6800, "spinning fan keeps RPM window");
assert(JSON.stringify(parsed.throttle) === JSON.stringify([{ type: "cpufreq-cpu0", cur: 0, max: 5 },
  { type: "cpufreq-cpu4", cur: 3, max: 16 }, { type: "cpufreq-cpu8", cur: 0, max: 16 }]), "throttle line parsed");
assert(parsed.sensors.every(function (s) { return !/Voltage|Current/.test(s.label) }), "V / A rows are no temperatures");
assert(parsed.hottest && parsed.hottest.value === 44.20, "hottest is still the exposed °C peak");
assert(parsed.sensors.every(function (s) { return s.name !== "macsmc_hwmon" || s.label.indexOf("/") !== 0 }),
  "trailing Hottest: summary line is not parsed as a sensor");
assert(parsed.sensors.length === 11, "11 sensors (no duplicate from the Hottest: summary, the battery's sensor once)");

const withPath = rows.filter(function (r) {
  return r.path || (r.sensors || []).concat(r.members || []).some(function (s) { return s.path; });
});
assert(withPath.length === rows.length, "every display row keeps a sensor path for live updates");
const again = shipped.tempDisplayRows(parsed.groups);
assert(shipped.structureKey(rows) === shipped.structureKey(again), "structure key is stable across identical polls");
const bumped = shipped.tempDisplayRows(parsed.groups);
bumped[0].value = (bumped[0].value || 0) + 1;
if ((bumped[0].sensors || []).length) bumped[0].sensors[0].value += 1;
assert(shipped.structureKey(rows) === shipped.structureKey(bumped), "value-only changes do not retarget rows");
const vals = shipped.valuesMap(rows);
assert(Object.keys(vals).length >= rows.length, "values map covers each current reading");

// Sensor families fold into one row: SMC "P0-cluster Tp00" … → "P0 cluster", six tas2764 amps → one "Speaker Amps".
const famOut = [
  ">>> macsmc_hwmon (/sys/class/hwmon/hwmon3)",
  "  macsmc_hwmon       P0-cluster Tp00                41.61°C   /sys/class/hwmon/hwmon3/temp13_input",
  "  macsmc_hwmon       P0-cluster Tp01                48.31°C   /sys/class/hwmon/hwmon3/temp14_input",
  "  macsmc_hwmon       NAND Flash Temperature         30.28°C   /sys/class/hwmon/hwmon3/temp1_input",
  "  macsmc_hwmon       P1-cluster Tp0W                42.12°C   /sys/class/hwmon/hwmon3/temp37_input",
  ">>> tas2764 (/sys/class/hwmon/hwmon8)",
  "  tas2764            temp1                          35.00°C   /sys/class/hwmon/hwmon8/temp1_input",
  ">>> tas2764 (/sys/class/hwmon/hwmon9)",
  "  tas2764            temp1                          33.00°C   /sys/class/hwmon/hwmon9/temp1_input"
].join("\n");
const famRows = shipped.tempDisplayRows(shipped.parseTemperatures(famOut).groups);
const smc = famRows[0];
assert(smc.sensors.map(r => r.title).join(",") === "NAND Flash Temperature,P0 cluster,P1 cluster",
  "SMC rows follow the input number (temp1 before temp13); cluster rows fold");
assert(smc.sensors[1].value === 48.31 && smc.sensors[1].members.map(r => r.title).join(",") === "Tp00,Tp01",
  "a cluster row shows its hottest member and lists the Tp keys");
const amps = famRows.filter(r => r.title === "Speaker Amps");
assert(amps.length === 1 && amps[0].members.length === 2 && amps[0].value === 35, "one Speaker Amps row folds both amps");
assert(shipped.valuesMap(famRows)["/sys/class/hwmon/hwmon9/temp1_input"] === 33, "folded members keep live values");
const swapped = shipped.tempDisplayRows(shipped.parseTemperatures(famOut.replace("35.00°C", "32.00°C")).groups);
const amps2 = swapped.filter(r => r.title === "Speaker Amps")[0];
assert(amps2.members[0].title === "#1" && amps2.members[0].path === amps[0].members[0].path
  && shipped.structureKey(swapped) === shipped.structureKey(famRows), "amps that swap heat keep #N and the fold's key");

// The hero: an average over every listed sensor, a word for it that does not flip at a limit, nothing sized by a name.
const mean = l => l.reduce((a, b) => a + b, 0) / l.length;
const famParsed = shipped.parseTemperatures(famOut);
assert(Math.abs(famParsed.average - mean([41.61, 48.31, 30.28, 42.12, 35, 33])) < 1e-9 && famParsed.coolest.value === 30.28,
  "average and coolest cover every sensor");
assert(isNaN(shipped.parseTemperatures("").average), "no sensors: no average");
assert([44.9, 45, 55, 70].map(v => shipped.heatStep(v, 0)).join() === "0,1,2,3" && shipped.HEAT_WORDS.length === 4, "heat steps on the row colours' limits");
assert(shipped.heatStep(44, 1) === 1 && shipped.heatStep(42.9, 1) === 0 && shipped.heatStep(40, 3) === 0, "a step is left 2 °C under its limit");
// Two chips that swap heat keep their places (each swap rebuilt every card), the battery's one sensor is listed once.
const two = (nvme, bat, extra) => shipped.parseTemperatures([
  ">>> nvme (/sys/class/hwmon/hwmon0)", "  nvme               Composite                      " + nvme + "°C   /sys/class/hwmon/hwmon0/temp1_input",
  ">>> macsmc_battery (/sys/class/hwmon/hwmon1)", "  macsmc_battery     temp                           " + bat + "°C   /sys/class/hwmon/hwmon1/temp1_input",
  ">>> macsmc_hwmon (/sys/class/hwmon/hwmon4)", "  macsmc_hwmon       NAND Flash Temperature         32.27°C   /sys/class/hwmon/hwmon4/temp1_input", extra || ""].join("\n"));
const keyOf = p => shipped.structureKey(shipped.tempDisplayRows(p.groups));
assert(keyOf(two("30.85", "31.40")) === keyOf(two("31.60", "31.40")) && two("30.85", "31.40").groups[0].name === "macsmc_hwmon",
  "card order does not follow the heat");
const dup = two("30.85", "31.40", "  macsmc_hwmon       Battery Hotspot                31.40°C   /sys/class/hwmon/hwmon4/temp2_input");
assert(dup.sensors.length === 3 && !dup.groups.some(g => g.name === "macsmc_battery"), "Battery Hotspot and the battery driver are one sensor");

const qmlPath = path.join(__dirname, "panes/TempPane.qml");
const qml = fs.readFileSync(qmlPath, "utf8");
const src = fs.readFileSync(path.join(__dirname, "temp_display.js"), "utf8");
assert(src.indexOf("\\0") === -1, "structureKey must not join on NUL (QML drops the function)");
assert(qml.indexOf("No sensors parsed") === -1, "hero does not say 'No sensors parsed'");
assert(qml.indexOf("average = parsed.average") !== -1 && qml.indexOf("average = parsed.average") < qml.indexOf("TempDisplay.structureKey"),
  "hero data is applied before structureKey so a QML helper miss still shows temps");
assert(qml.indexOf("TempDisplay.tempDisplayRows") !== -1, "TempPane.qml uses shipped tempDisplayRows");
assert(qml.indexOf("SMC Power") === -1, "TempPane does not host SMC power rails");
assert(qml.indexOf("tempValues") !== -1 && qml.indexOf("Menu.MenuMeter") !== -1,
  "heat bars keep delegates; MenuMeter eases value changes from the last width (never from 0 on build)");
assert(!/text:\s*"Fans"/.test(qml), "Fans card is not a separate group");
assert(qml.indexOf("tempFans") !== -1 && qml.indexOf("tempUpdated") === -1, "fan rows sit on the hero pill row");
assert(!/avg\s*"\s*\+\s*modelData\.avg/.test(qml), "temp pane template has no avg + °C pair");
assert(!/"avg " \+/.test(qml), "temp pane template does not render avg headline");
assert(!/displayLabel \|\||hottest\.(displayLabel|desc)/.test(qml.replace(/fan\.displayLabel \|\|/, "")), "the hero names no hottest sensor (it changed on most polls)");
const batQml = fs.readFileSync(path.join(__dirname, "panes/BatteryPane.qml"), "utf8");
assert(batQml.indexOf("SMC Power") !== -1, "BatteryPane hosts SMC power rails");
assert(batQml.indexOf("watts_overview.js") !== -1 && batQml.indexOf("drawCaption") !== -1,
  "the 24 h draw line carries the day's average");
assert(batQml.indexOf("sleepCaption") !== -1 && batQml.indexOf("sleepBars") !== -1,
  "measured sleep is a caption and a mark on that plot");
assert(batQml.indexOf("wattTarget") === -1 && batQml.indexOf("text: \"Draw\"") === -1,
  "no catalog idle band and no second watt chart");
assert(batQml.indexOf("asahi-temperature") !== -1, "BatteryPane reads asahi-temperature --json");
assert(batQml.indexOf('"/asahi-idle", "modes"') !== -1 && batQml.indexOf("Watts.sleepModes(text)") !== -1
  && batQml.indexOf("FileView { id: memSleepFile") === -1 && batQml.indexOf("sleepModeLine") === -1,
  "the Sleep card reads asahi-idle modes (no sysfs chips, no caption line)");

if (failed > 0) {
  console.log("\n" + failed + " assertion(s) failed");
  process.exit(1);
}
console.log("\nall assertions passed");
