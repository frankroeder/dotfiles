#!/usr/bin/env node
"use strict";

const fs = require("fs");
const path = require("path");
const assert = require("assert");

const M = require("./quick_models.js");
if (typeof M.formatRate !== "function" || typeof M.rateChipWidth !== "function") {
  throw new Error("shipped quick_models.js did not export formatRate/rateChipWidth");
}
if (typeof M.wifiRadioStatus !== "function") {
  throw new Error("shipped quick_models.js did not export wifiRadioStatus");
}

let failed = 0;
function check(cond, msg) {
  if (cond) console.log("ok  " + msg);
  else {
    failed += 1;
    console.log("FAIL  " + msg);
  }
}

console.log("== wifiRadioStatus (single off copy) ==");
check(M.wifiRadioStatus(false, "") === "Off", "wifi off → Off");
check(M.wifiRadioStatus(false, "Home") === "Off", "wifi off ignores leftover ssid");
check(M.wifiRadioStatus(true, "Home") === "Connected", "wifi on + ssid → Connected");
check(M.wifiRadioStatus(true, "") === "Not connected", "wifi on, no ssid → Not connected");

console.log("\n== formatRate + rateChipWidth (fixed chip, no reflow) ==");
const rates = [0, 12.3 * 1024, 1.2 * 1048576];
const labels = rates.map(function(b) { return M.formatRate(b); });
const widths = rates.map(function() { return M.rateChipWidth(10); });
console.log("labels " + JSON.stringify(labels));
console.log("chip widths " + JSON.stringify(widths));
check(labels[0].indexOf("B/s") !== -1, "0 bps formats as B/s (got " + labels[0] + ")");
check(labels[1].indexOf("KB/s") !== -1, "12.3 KiB/s-class formats as KB/s (got " + labels[1] + ")");
check(labels[2].indexOf("MB/s") !== -1, "1.2 MiB/s-class formats as MB/s (got " + labels[2] + ")");
check(
  widths[0] === widths[1] && widths[1] === widths[2],
  "Tx/Rx chip width is constant across 0 / KiB / MiB rates (got " + widths.join(", ") + ")"
);
check(widths[0] > 40, "chip width is wide enough for a rate label (got " + widths[0] + ")");
const w12 = M.rateChipWidth(12);
const w10 = M.rateChipWidth(10);
check(w12 === M.rateChipWidth(12), "rateChipWidth(12) is stable");
check(w10 === widths[0], "rateChipWidth depends on font size, not throughput");
rates.forEach(function(b, i) {
  check(
    labels[i].length <= M.RATE_CHIP_CHARS,
    "label[" + i + "] \"" + labels[i] + "\" fits the " + M.RATE_CHIP_CHARS + "-char chip"
  );
});

console.log("\n== NetworkPane.qml structure ==");
const qml = fs.readFileSync(path.join(__dirname, "panes/NetworkPane.qml"), "utf8");
check(
  qml.indexOf("QuickModels.wifiRadioStatus") !== -1,
  "Network pane uses shipped wifiRadioStatus (one status string)"
);
check(
  qml.indexOf("Wi-Fi is off") === -1,
  "Network pane does not repeat \"Wi-Fi is off\""
);
const offLiterals = qml.match(/"Off"/g) || [];
check(
  offLiterals.length === 0,
  "Network pane has no extra \"Off\" literals (got " + offLiterals.length + ")"
);
check(
  qml.indexOf("QuickModels.formatRate") !== -1,
  "Tx/Rx chips use shipped formatRate"
);
check(
  qml.indexOf("QuickModels.rateChipWidth") !== -1,
  "Tx/Rx chips use shipped rateChipWidth"
);
check(
  /fixedWidth:\s*QuickModels\.rateChipWidth/.test(qml),
  "Tx/Rx Chip.fixedWidth is the shipped helper"
);
check(
  !/function fmtRate/.test(qml),
  "Network pane does not keep a local fmtRate"
);

// Which scanned networks ask for a password (nmcli SECURITY strings).
check(!M.wifiNeedsPassword("") && !M.wifiNeedsPassword("--"), "open networks connect without a password");
check(!M.wifiNeedsPassword("OWE"), "OWE (Enhanced Open) connects without a password");
check(M.wifiNeedsPassword("WPA2") && M.wifiNeedsPassword("WPA2 WPA3") && M.wifiNeedsPassword("WPA3")
  && M.wifiNeedsPassword("WEP") && M.wifiNeedsPassword("WPA2 802.1X"), "WEP / WPA / enterprise ask for credentials");

// Passphrases checked before a connect; nmcli errors mapped to a reason.
check(M.passphraseOk("WPA2", "12345678") && !M.passphraseOk("WPA2", "1234567") && !M.passphraseOk("WPA2 WPA3", "x".repeat(64))
  && M.passphraseOk("WPA2", "a".repeat(64)) && !M.passphraseOk("WPA2", ""), "WPA passphrase: 8-63 characters or 64 hex");
check(M.passphraseOk("WEP", "abcde") && !M.passphraseOk("WEP", "abcdef") && M.passphraseOk("WEP", "0123456789"), "WEP key lengths");
check(M.connectFailure("Error: Connection activation failed: Secrets were required, but not provided.").reprompt, "refused secret re-prompts");
check(M.connectFailure("Error: No network with SSID 'Cafe' found.").message === "Out of range", "out of range says so");
check(!M.connectFailure("Error: Connection activation failed: IP configuration could not be reserved (no available address, timeout, etc.).").reprompt
  && M.connectFailure("Error: Connection activation failed: IP configuration could not be reserved").message.indexOf("DHCP") !== -1, "DHCP failure keeps the profile");
check(M.connectFailure("Error: Timeout expired (30 seconds)").reprompt, "a timeout re-prompts (a refused key can end so)");
check(M.connectFailure("").reprompt && M.connectFailure("").message.indexOf("Could not connect") === 0, "empty error re-prompts");
check(!M.connectFailure("Error: No network with SSID 'Cafe' found.").reprompt, "out of range keeps the prompt closed");

console.log("\n== wifi security words ==");
check(M.wifiSecurityLabel("") === "Open" && M.wifiSecurityLabel("--") === "Open", "empty security is Open");
check(M.wifiSecurityLabel("OWE") === "Enhanced Open", "OWE is Enhanced Open");
check(M.wifiPlaceKind("OWE-TM") === "public" && !M.wifiNeedsPassword("OWE-TM"), "OWE transition is Enhanced Open, no password");
check(M.wifiSecurityLabel("WPA2") === "WPA2" && M.wifiSecurityLabel("WPA1 WPA2") === "WPA2", "WPA2");
check(M.wifiSecurityLabel("WPA2 WPA3") === "WPA3" && M.wifiSecurityLabel("WPA3") === "WPA3", "WPA3 wins when both are offered");
check(M.wifiSecurityLabel("WPA2 802.1X") === "WPA2 · 802.1X", "campus WPA2 keeps 802.1X");
check(M.wifiSecurityLabel("WPA3 802.1X") === "WPA3 · 802.1X", "campus WPA3 keeps 802.1X");
check(M.wifiSecurityLabel("WEP") === "WEP", "WEP stays WEP");
check(M.wifiPlaceKind("WPA3") === "private" && M.wifiPlaceWord("WPA2") === "Private", "a password lock is private");
check(M.wifiPlaceKind("WPA2 802.1X") === "signin" && M.wifiPlaceWord("WPA3 802.1X") === "Sign-in", "802.1X is sign-in");
check(M.wifiPlaceKind("") === "public" && M.wifiPlaceKind("WEP") === "public", "open and WEP are public");
check(M.wifiPlaceKind("OWE") === "public", "Enhanced Open is public");
check(M.wifiPlaceNote("WPA3") === "" && M.wifiPlaceNote("WPA2") === "", "a password network gets no lecture");
check(M.wifiPlaceNote("").indexOf("Open network") === 0 && M.wifiPlaceNote("WEP").indexOf("WEP") === 0, "open and WEP notes");
check(M.wifiPlaceNote("OWE").indexOf("Enhanced Open") === 0, "Enhanced Open note");
check(M.wifiPlaceNote("WPA2 802.1X").indexOf("Sign-in") === 0, "campus note");
check(M.wifiRowDetail({ active: true, sec: "WPA3", band: "5 GHz" }, false) === "Connected · Private · WPA3 · 5 GHz", "connected row");
check(M.wifiRowDetail({ known: true, sec: "WPA2 802.1X", band: "" }, false) === "Saved · Sign-in · WPA2 · 802.1X", "saved campus row");
check(M.wifiRowDetail({ sec: "", band: "2.4 GHz" }, false) === "Public · Open · 2.4 GHz", "open row");
check(M.wifiRowDetail({ sec: "OWE", band: "5 GHz" }, false) === "Public · Enhanced Open · 5 GHz", "enhanced open row");
check(M.wifiRowDetail({ sec: "WPA2" }, true) === "Connecting…", "connecting replaces the detail");
check(qml.indexOf("QuickModels.wifiPlaceWord") !== -1, "the card names Private / Sign-in / Public");
check(qml.indexOf("QuickModels.wifiPlaceNote") !== -1, "the card shows the place note");
check(qml.indexOf("Layout.preferredWidth: 112") !== -1, "the join code reserves its width in the layout");
check(qml.indexOf("width: 112") === -1, "the join code does not paint a raw width over the next card");
check(
  /pct >= 70 \? "Excellent" : pct >= 50 \? "Good" : pct >= 30 \? "Fair" : "Weak"/.test(qml),
  "card quality: Excellent ≥ 70, Good ≥ 50, Fair ≥ 30, Weak below"
);
console.log("\n== wifiOrder (held order between scans) ==");
const net = (ssid, signal, extra) => Object.assign({ ssid: ssid, signal: signal, active: false, known: false }, extra || {});
const scan1 = M.wifiOrder([net("A", 62), net("B", 58), net("Home", 80, { active: true, known: true }), net("C", 55)], []);
check(scan1.map(n => n.ssid).join() === "Home,A,B,C", "first scan: connected, then by signal");
const scan2 = M.wifiOrder([net("C", 64), net("New", 71), net("A", 57), net("B", 59), net("Home", 78, { active: true, known: true })], scan1);
check(scan2.map(n => n.ssid).join() === "Home,A,B,C,New", "next scan: shown rows hold their order, new rows follow");
const scan3 = M.wifiOrder([net("B", 59, { known: true }), net("A", 57), net("C", 64)], scan2);
check(scan3.map(n => n.ssid).join() === "B,A,C", "a newly known network still moves up");
{
  const shown = M.wifiOrder(Array.from({ length: 20 }, (_, i) => net("N" + i, 60 - i)), [], 20);
  const next = M.wifiOrder(shown.concat([net("Hotspot", 99)]), shown, 20).map(n => n.ssid);
  check(next.length === 20 && next.indexOf("Hotspot") !== -1 && next.indexOf("N19") === -1 && next.slice(0, 3).join() === "N0,N1,N2",
    "20 rows shown: a strong new network still gets in (the weakest leaves), the rest hold their order");
}
check(qml.indexOf("QuickModels.wifiOrder(next, quickNetworkRoot.wifiNetworks, 20)") !== -1, "the scan parser keeps the held order");
check(!/rows\.sort\(/.test(qml) && qml.indexOf('rows.filter(r => r[0] === "*").concat(rows.filter(r => r[0] !== "*"))') !== -1,
  "in use first by a stable split (V4's sort shuffled the other rows)");
const secs = M.wifiSections([net("Home", 80, { active: true }), net("eduroam", 60, { known: true }), net("A", 55), net("B", 40)]);
check(secs.map(n => n.section).join("|") === "||Other networks|", "one 'Other networks' caption, on the first never-joined row");
check(M.wifiSections([net("A", 55)])[0].section === "Other networks", "a list of strangers starts with the caption");
console.log("\n== wifiListRows (known networks folded) ==");
{
  const nets = [{ ssid: "Home", active: true, known: true }, { ssid: "eduroam", known: true }, { ssid: "Café" }];
  const saved = [{ ssid: "WIFI@DB", saved: true, known: true }];
  const ids = (rows) => rows.map(r => r.header ? "[" + r.count + (r.open ? " open]" : "]") : r.ssid).join(",");
  check(ids(M.wifiListRows(nets, saved, false)) === "Home,[2],Café", "folded: connected, the fold row, never-joined");
  check(ids(M.wifiListRows(nets, saved, true)) === "Home,[2 open],eduroam,WIFI@DB,Café", "open: known in range, then saved");
  check(ids(M.wifiListRows([{ ssid: "Café" }], [], false)) === "Café", "no known profiles: no fold row");
}
console.log("\n== parseSpeedLine (speed-test dials) ==");
const sp = (line) => JSON.stringify(M.parseSpeedLine(line));
check(sp("Measuring latency…") === '{"down":null,"up":null,"ping":null}', "nothing measured yet");
check(sp("14 ms · measuring download…") === '{"down":null,"up":null,"ping":14}', "ping first");
check(sp("↓ 245 Mbit/s · 14 ms · measuring upload…") === '{"down":245,"up":null,"ping":14}', "download landed");
check(sp("↓ 245 Mbit/s  ↑ 38 Mbit/s  14 ms") === '{"down":245,"up":38,"ping":14}', "final line");
check(qml.indexOf("speedProc.running || quickNetworkRoot.speedNums.up !== null") !== -1, "dials while running or after a full result");
const tooltip = fs.readFileSync(path.join(__dirname, "../../../../bin/asahi-network"), "utf8");
check(tooltip.indexOf("dBm:") !== -1 && tooltip.indexOf("^-?[0-9]{1,3}$") !== -1, "tooltip dBm is a short signed integer");
check(tooltip.indexOf("Channel:") !== -1 && tooltip.indexOf('"$channel" != 0') !== -1, "tooltip channel, 0 omitted");

check(/onVpnModeChanged: if \(visible\) resetFields\(\)/.test(qml) && /function resetFields\(\) \{\s*netPassInput\.text = ""/.test(qml),
  "pass card: switching Wi-Fi <-> VPN login while open clears the typed password");

if (failed > 0) {
  console.log("\n" + failed + " assertion(s) failed");
  process.exit(1);
}
console.log("\nall assertions passed");
assert.strictEqual(failed, 0);
