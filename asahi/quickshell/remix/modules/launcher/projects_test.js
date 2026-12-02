#!/usr/bin/env node
"use strict";

const assert = require("assert");
const P = require("./projects.js");

const home = "/home/u";
const now = 1800000000;
assert.strictEqual(P.term("~"), "");
assert.strictEqual(P.term("~ dot"), "dot");
assert.strictEqual(P.term("dot"), null);

assert.strictEqual(P.ago(30), "just now");
assert.strictEqual(P.ago(120), "2 min ago");
assert.strictEqual(P.ago(2 * 3600), "2 h ago");
assert.strictEqual(P.ago(47 * 3600), "47 h ago");
assert.strictEqual(P.ago(3 * 86400), "3 d ago");
assert.strictEqual(P.ago(90 * 86400), "3 mo ago");
assert.strictEqual(P.ago(800 * 86400), "2 y ago");

const dot = { path: home + "/.dotfiles", name: ".dotfiles", branch: "master", dirty: true, ahead: 2, behind: 0, last: now - 7200 };
const wham = { path: home + "/Documents/python/WHAM", name: "WHAM", branch: "main", dirty: false, ahead: 0, behind: 1, last: now - 3 * 86400 };
const rl = { path: home + "/Documents/html/wham-rl", name: "wham-rl", branch: "main", dirty: false, ahead: 0, behind: 0, last: now - 600 };
const dotty = { path: home + "/src/anecdote", name: "anecdote", branch: "main", dirty: false, ahead: 0, behind: 0, last: now };
const empty = { path: "/srv/x", name: "x", branch: "main", dirty: true, ahead: 0, behind: 0, last: 0 };
assert.strictEqual(P.subline(dot, now, home), "master ↑2 · ● changed · 2 h ago · ~/.dotfiles");
assert.strictEqual(P.subline(wham, now, home), "main ↓1 · 3 d ago · ~/Documents/python/WHAM");
assert.strictEqual(P.subline(empty, now, home), "main · ● changed · no commits · /srv/x");

const list = [dot, wham, rl, dotty];
const names = l => l.map(p => p.name);
assert.deepStrictEqual(names(P.search(list, "", home)), ["anecdote", "wham-rl", ".dotfiles", "WHAM"], "empty: newest first");
assert.deepStrictEqual(names(P.search(list, "dot", home)), [".dotfiles", "anecdote"], "name word start beats a newer contains");
assert.deepStrictEqual(names(P.search(list, "wham", home)), ["wham-rl", "WHAM"], "same tier: newest first");
assert.deepStrictEqual(names(P.search(list, "python", home)), ["WHAM"], "path words match too");
assert.deepStrictEqual(names(P.search(list, "wham html", home)), ["wham-rl"], "every word must match");
assert.strictEqual(P.search(list, "zzz", home).length, 0);

const fs = require("fs");
const path = require("path");
const qml = fs.readFileSync(path.join(__dirname, "LauncherWindow.qml"), "utf8");
assert.ok(qml.indexOf('import "projects.js" as Projects') >= 0, "LauncherWindow imports Projects");
assert.ok(qml.indexOf('"/asahi-projects", "--json"') >= 0, "LauncherWindow runs asahi-projects --json");
assert.ok(qml.indexOf('"asahi-launch-tui", "nvim"') >= 0 || qml.indexOf('/asahi-launch-tui", "nvim"') >= 0, "Enter: Neovim in Ghostty");

console.log("ok  projects");
