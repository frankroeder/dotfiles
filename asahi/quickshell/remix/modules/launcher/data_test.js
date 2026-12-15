#!/usr/bin/env node
"use strict";

const fs = require("fs");
const path = require("path");
const vm = require("vm");

const src = fs.readFileSync(path.join(__dirname, "Data.js"), "utf8").replace(/^\.pragma library\n/, "");
const out = {};
const names = ["categoryNav", "itemTint", "deckTint", "categoryTints", "tildify", "categoryPrefix", "parseHyprBinds", "foldBinds", "oneEdit",
  "fileFacts", "fileWhen", "parseOpenWith", "fold", "markMatch"];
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
// Keys families fold: one row each, at its first member's place.
const kb = (combo, desc) => ({ combo: combo, desc: desc });
const ws = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map(i => kb("Super+" + (i % 10), "Workspace " + i));
const fold = out.foldBinds([kb("Super+T", "Terminal"), kb("Super+H", "Focus left"), kb("Super+L", "Focus right"), kb("Super+K", "Focus up"),
  kb("Super+K", "Keybindings (hold)"), kb("Super+J", "Focus down")].concat(ws, [kb("Super+TAB", "Next workspace"), kb("Super+U", "Next workspace"),
  kb("Super+ScrollDown", "Next workspace"), kb("Super+Shift+TAB", "Previous workspace"), kb("Super+I", "Previous workspace"),
  kb("Super+ScrollUp", "Previous workspace"), kb("Super+LeftClick", "Drag window"), kb("Super+Shift+D", "Look up selection"),
  kb("Super+Ctrl+right", "Focus monitor right"), kb("Super+Ctrl+left", "Focus monitor left")]));
const fd = desc => fold.find(r => r.desc === desc) || {};
assert(fold.map(r => r.desc).join() === "Terminal,Focus ←↓↑→,Keybindings (hold),Workspace 1–10,Next workspace,Previous workspace,Drag window,"
  + "Look up selection,Focus monitor ←→", "families fold in place (got " + fold.map(r => r.desc).join() + ")");
assert(fd("Terminal").combo === "Super+T" && !fd("Terminal").info && !fd("Terminal").keywords, "a lone bind stays a runnable row");
assert(fd("Focus ←↓↑→").combo === "Super+H/J/K/L" && fd("Focus ←↓↑→").info, "direction family: HJKL order, info row");
assert(fd("Focus monitor ←→").combo === "Super+Ctrl+←/→", "arrow keys read as arrows (got " + fd("Focus monitor ←→").combo + ")");
assert(fd("Workspace 1–10").combo === "Super+1…0" && fd("Workspace 1–10").info, "number family: one info row on Super+1…0");
assert(/Workspace 7 Super\+7/.test(fd("Workspace 1–10").keywords), "members stay searchable (workspace 7)");
assert(fd("Next workspace").combo === "Super+TAB/U/Scroll↓" && !fd("Next workspace").info, "aliases: combos joined, Enter runs the first");
assert(fd("Previous workspace").combo === "Super+Shift+TAB · Super+I/Scroll↑", "aliases on other mods: a dot between groups");
assert(fd("Drag window").info && fd("Look up selection").combo === "Super+Shift+D", "mouse rows only show; a lone \"up\" desc is no family");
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

// "Open with": content type, then `gio mime` (real output, 2026-12-08).
const pdf = out.parseOpenWith(["application/pdf", "Default application for “application/pdf”: org.kde.okular.desktop",
  "Registered applications:", "\torg.libreoffice.LibreOffice.draw.desktop", "\torg.mozilla.firefox.desktop", "\tmupdf-gl.desktop",
  "\tokularApplication_pdf.desktop", "Recommended applications:", "\torg.libreoffice.LibreOffice.draw.desktop",
  "\torg.mozilla.firefox.desktop", "\tmupdf-gl.desktop", "\tokularApplication_pdf.desktop", ""].join("\n"));
assert(pdf.type === "application/pdf" && pdf.def === "org.kde.okular", "open with: type and default (.desktop cut)");
assert(pdf.ids.join() === "org.kde.okular,org.libreoffice.LibreOffice.draw,org.mozilla.firefox,mupdf-gl,okularApplication_pdf",
  "open with: default first, the recommended repeats dropped (got " + pdf.ids.join() + ")");
const csv = out.parseOpenWith("text/csv\nDefault application for “text/csv”: org.libreoffice.LibreOffice.calc.desktop\n"
  + "Registered applications:\n\torg.libreoffice.LibreOffice.calc.desktop\n\tasahi-nvim.desktop\n");
assert(csv.ids.join() === "org.libreoffice.LibreOffice.calc,asahi-nvim", "open with: the default listed again is not doubled");
const zip = out.parseOpenWith("application/zip\nNo default applications for “application/zip”\n");
assert(zip.type === "application/zip" && zip.def === "" && zip.ids.length === 0, "open with: no handler, no rows");
assert(out.parseOpenWith("\n").type === "" && out.parseOpenWith("").ids.length === 0, "open with: unreadable file, nothing");

assert(out.fold("Schölkopf DÉJÀ Dup") === "scholkopf deja dup", "fold: lowercase, accents off (search text and query alike)");
assert(out.fold("Straße Łódź") === "straße łodz" && out.fold(undefined) === "", "fold: ß / ł stay (no base letter), nothing → empty");

const mm = out.markMatch;
assert(mm("Firefox", ["fi"], "#c00") === '<font color="#c00">Fi</font>refox', "mark: prefix span, original case kept");
assert(mm("Thunar File Manager", ["fi"], "#c00") === 'Thunar <font color="#c00">Fi</font>le Manager', "mark: word start before anywhere");
assert(mm("LibreOffice Calc", ["lib", "calc"], "#c00") === '<font color="#c00">Lib</font>reOffice <font color="#c00">Calc</font>',
  "mark: one span per term");
assert(mm("Profiles", ["fil"], "#c00") === 'Pro<font color="#c00">fil</font>es', "mark: anywhere when no word starts with it");
assert(mm("Tom & <Jerry>", ["je"], "#c00") === 'Tom &amp; &lt;<font color="#c00">Je</font>rry&gt;', "mark: names are escaped");
assert(mm("Firefox", ["chrome"], "#c00") === "", "mark: keyword-only row stays plain");
assert(mm("Firefox", ["fire", "ref"], "#c00") === '<font color="#c00">Fire</font><font color="#c00">f</font>ox',
  "mark: overlapping spans do not repeat letters");
assert(mm("Schölkopf", [out.fold("schö")], "#c00") === '<font color="#c00">Schö</font>lkopf', "mark: folded terms mark the accented letters");

// Icon index: a dangling icon link (RPM-era grok-bot.png links in ~/.local/share/icons/Papirus-Dark) is no icon: the
// first-seen name won, the Image could not open it ("Cannot open …" on every launcher open), the real one never showed.
{
  const os = require("os");
  const cp = require("child_process");
  const fnAt = qml.indexOf("function iconIndexScanCommand()");
  const body = qml.slice(qml.indexOf("{", fnAt) + 1, qml.indexOf("\n  }\n", fnAt));
  const home = fs.mkdtempSync(path.join(os.tmpdir(), "iconidx-"));
  const apps = path.join(home, ".local/share/icons/Papirus-Dark/128x128/apps");
  fs.mkdirSync(apps, { recursive: true });
  fs.symlinkSync("/nonexistent/grok-bot.png", path.join(apps, "grok-bot.png"));
  fs.writeFileSync(path.join(apps, "real.png"), "");
  const lines = cp.execFileSync("bash", ["-c", new Function(body)()],
    { env: { HOME: home, XDG_DATA_DIRS: path.join(home, "none"), PATH: process.env.PATH }, encoding: "utf8" }).split("\n");
  fs.rmSync(home, { recursive: true, force: true });
  assert(!lines.some(l => l.endsWith("/grok-bot.png")) && lines.some(l => l.endsWith("/real.png")),
    "icon index: dangling icon links left out, real files kept");
}

if (failed) {
  console.log("\n" + failed + " assertion(s) failed");
  process.exit(1);
}
console.log("\nall assertions passed");
