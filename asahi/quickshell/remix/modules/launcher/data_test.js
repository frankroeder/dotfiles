#!/usr/bin/env node
"use strict";

const fs = require("fs");
const path = require("path");
const vm = require("vm");

const src = fs.readFileSync(path.join(__dirname, "Data.js"), "utf8").replace(/^\.pragma library\n/, "");
const out = {};
const names = ["categoryNav", "itemTint", "deckTint", "categoryTints", "tildify", "categoryPrefix", "parseHyprBinds", "oneEdit",
  "fileFacts", "fileWhen"];
vm.runInNewContext(src + names.map(n => "\n__out." + n + " = " + n + ";").join(""), { __out: out });

let failed = 0;
function assert(cond, msg) {
  if (cond) console.log("ok  " + msg);
  else {
    failed += 1;
    console.log("FAIL  " + msg);
  }
}

const nav = out.categoryNav;
assert(nav.length === 10, "overview has 10 menu items (got " + nav.length + ")");
const tints = nav.map(row => row.tint);
assert(tints.every(Boolean), "every overview item has a tint");
assert(new Set(tints).size === tints.length, "overview tints are unique (got " + tints.join(", ") + ")");
assert(out.itemTint(nav[0]) === "sky", "Quick tints sky");
assert(out.itemTint({ category: "System", special: "action" }) === "maroon", "System rows inherit maroon");
assert(out.itemTint({ special: "app", category: "App" }) === "", "desktop apps stay untinted");
assert(out.deckTint("battery") === "green", "deck battery is green");
assert(out.deckTint("dashboard") === "sky", "deck dashboard matches Quick");
assert(out.tildify("/home/u/x", "/home/u") === "~/x" && out.tildify("/home/u", "/home/u") === "~", "tildify home paths");
assert(out.tildify("/home/u2/x", "/home/u") === "/home/u2/x", "tildify stops at a path boundary");
// `hyprctl binds` text: descless binds dropped, keycode / XF86 labels, mods in Super+Ctrl+Alt+Shift order.
const bindsText = [
  "bindd", "\tmodmask: 64", "\tsubmap: ", "\tkey: T", "\tkeycode: 0", "\tdescription: Terminal", "",
  "bindl", "\tmodmask: 0", "\tsubmap: ", "\tkey: switch:on:Apple SMC power/lid events", "\tkeycode: 0", "\tdescription: ", "",
  "bind", "\tmodmask: 0", "\tsubmap: writing", "\tkey: Return", "\tkeycode: 0", "\tdescription: ", "",
  "bindd", "\tmodmask: 65", "\tsubmap: ", "\tkey: ", "\tkeycode: 12", "\tdescription: Screenshot display", "",
  "bindd", "\tmodmask: 69", "\tsubmap: ", "\tkey: XF86AudioLowerVolume", "\tkeycode: 0", "\tdescription: Shot smart", "",
  "bindde", "\tmodmask: 69", "\tsubmap: ", "\tkey: XF86AudioLowerVolume", "\tkeycode: 0", "\tdescription: Shot smart", ""
].join("\n");
const binds = out.parseHyprBinds(bindsText);
assert(binds.length === 3, "descless binds dropped, repeat variant deduped (got " + binds.length + ")");
assert(binds[0].combo === "Super+T" && binds[0].desc === "Terminal", "plain bind label");
assert(binds[1].combo === "Super+Shift+3", "code:12 reads as the de digit (got " + binds[1].combo + ")");
assert(binds[2].combo === "Super+Ctrl+Shift+LowerVolume", "XF86 prefix dropped (got " + binds[2].combo + ")");
const prefixed = nav.filter(row => row.accessory && out.categoryPrefix[row.target] !== undefined);
assert(prefixed.every(row => out.categoryPrefix[row.target] === row.accessory), "overview prefix hints match categoryPrefix");

assert(out.oneEdit("firfox", "firefox") && out.oneEdit("thnuar", "thunar") === false && out.oneEdit("thnar", "thunar"),
  "oneEdit: a missing letter matches, a swap (two edits) does not");
assert(out.oneEdit("gimq", "gimp") && !out.oneEdit("gi", "gimp"), "oneEdit: one wrong letter yes, two missing no");

const qml = fs.readFileSync(path.join(__dirname, "LauncherWindow.qml"), "utf8");
assert(qml.indexOf("function tintColor") !== -1, "LauncherWindow maps tint tokens to Style colors");
assert(qml.indexOf("itemTintColor") !== -1, "LauncherWindow resolves item tints");
assert(qml.indexOf("delegateRoot.dTint") !== -1, "result rows use per-item tint");

// File side card facts (stat, file -b, then the kind's own lines).
const ff = (t, p) => JSON.stringify(out.fileFacts(t, p));
assert(ff("592372 1796307996\nISO Media, MP4 Base Media v1\n1280\n720\n12.345000\n", "/a/b.mp4")
  === '{"kind":"MP4 video","bytes":592372,"mtime":1796307996,"extra":["1280 × 720","0:12"]}', "video: size and length");
assert(out.fileFacts("5 1\nMatroska data\n1920\n1080\n", "/a/b.mkv").extra.join() === "1920 × 1080", "video without a duration: size only");
assert(out.fileFacts("5 1\nAudio file with ID3\n600\n600\n3725.2\n", "/a/b.mp3").extra.join() === "1:02:05", "audio: cover art size is not shown");
assert(out.fileFacts("5 1\nJPEG image data, density 72x72, precision 8, 4032x3024, components 3\n", "/a/b.jpg").extra.join() === "4032 × 3024",
  "JPEG: the picture size, not the density");
assert(out.fileFacts("5 1\nPDF document, version 1.7\nPages:          12\n", "/a/b.pdf").extra.join() === "12 pages", "PDF pages");
assert(ff("5 1\nPython script, ASCII text executable\n1\n", "/a/b.py") === '{"kind":"Python script","bytes":5,"mtime":1,"extra":["1 line"]}',
  "text: kind from file, lines");
assert(out.fileFacts("5 1\nMPEG sequence\n1920\n1080\n12.3\n", "/a/b.mpg").extra.length === 0,
  "an unlisted video extension: its width is no line count");
assert(out.fileFacts("5 1\nZip archive data, at least v2.0 to extract\n", "/a/b.zip").kind === "Zip archive data", "other: first clause of file -b");
assert(out.fileFacts("", "/a/b.zip") === null, "no stat answer: no facts");
const at = (y, m, d, h, mi) => new Date(y, m, d, h || 0, mi || 0) / 1000, now = at(2026, 11, 3, 15, 30);
assert(out.fileWhen(at(2026, 11, 3, 9, 5), now) === "today 09:05", "today with the time");
assert(out.fileWhen(at(2026, 11, 2, 23, 59), now) === "yesterday 23:59", "yesterday with the time");
assert(out.fileWhen(at(2026, 9, 12), now) === "12 Oct" && out.fileWhen(at(2024, 9, 12), now) === "12 Oct 2024",
  "older: the date, the year when it differs");

if (failed) {
  console.log("\n" + failed + " assertion(s) failed");
  process.exit(1);
}
console.log("\nall assertions passed");
