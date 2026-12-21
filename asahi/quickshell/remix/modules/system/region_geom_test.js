#!/usr/bin/env node
"use strict";
// region_geom.js: the region picker's window snap, drag rect, slurp string, label spots, chip cycle.
const fs = require("fs");
const path = require("path");
const vm = require("vm");

const src = fs.readFileSync(path.join(__dirname, "region_geom.js"), "utf8").replace(".pragma library", "");
const G = {};
vm.runInNewContext(src + "\nG.windowRects = windowRects; G.windowAt = windowAt; G.dragRect = dragRect; G.isClick = isClick;"
  + " G.slurp = slurp; G.tagPos = tagPos; G.cycle = cycle;", { G });

let failed = 0;
function check(ok, msg) { console.log((ok ? "ok  " : "FAIL  ") + msg); if (!ok) failed++; }
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

// Second screen at 1512,0 (1920 × 1080); workspace 2 shown there.
const clients = [
  { at: [1524, 52], size: [900, 800], workspace: { id: 2 }, class: "ghostty", title: "notes" },
  { at: [1700, 200], size: [300, 200], workspace: { id: 2 }, class: "pavucontrol", title: "Volume" },
  { at: [3300, 900], size: [400, 400], workspace: { id: 2 }, class: "big" },             // runs off the right edge
  { at: [1600, 100], size: [200, 200], workspace: { id: 3 }, class: "elsewhere" },       // other workspace
  { at: [1600, 100], size: [200, 200], workspace: { id: 2 }, class: "tab", hidden: true }, // grouped, not shown
  { at: [10, 10], size: [100, 100], workspace: { id: 2 }, class: "left" }                // other screen (no overlap)
];
const rects = G.windowRects(clients, 2, 1512, 0, 1920, 1080);
check(rects.length === 3, "shown windows of this screen's workspace only (" + rects.length + ")");
check(same(rects[0], { x: 12, y: 52, w: 900, h: 800, name: "ghostty", title: "notes", floating: false }), "global → local px");
check(rects[2].w === 1920 - 1788 && rects[2].h === 1080 - 900, "clipped to the screen");

check(G.windowAt(rects, 250, 300).name === "pavucontrol", "smallest window under the point wins");
check(G.windowAt(rects, 20, 60).name === "ghostty", "only one holds it");
check(G.windowAt(rects, 5, 5) === null, "desktop: none");
const over = G.windowRects([{ at: [0, 0], size: [800, 600], workspace: { id: 1 }, class: "thunar", floating: true },
  { at: [100, 100], size: [200, 200], workspace: { id: 1 }, class: "term" }], 1, 0, 0, 1920, 1080);
check(G.windowAt(over, 150, 150).name === "thunar", "a big floating window over a small tile wins (drawn on top)");
check(G.windowAt(rects, 912, 60) === null, "right edge is outside (half-open)");
const full = G.windowRects([{ at: [0, 0], size: [1920, 1080], workspace: { id: 1 }, class: "mpv", fullscreen: 2 },
  { at: [100, 100], size: [600, 400], workspace: { id: 1 }, class: "ghostty" }], 1, 0, 0, 1920, 1080);
check(full.length === 1 && G.windowAt(full, 300, 300).name === "mpv", "fullscreen: the hidden tile behind it is not taken");
const pip = G.windowRects([{ at: [0, 0], size: [1920, 1080], workspace: { id: 1 }, class: "mpv", fullscreen: 2 },
  { at: [1500, 800], size: [400, 240], workspace: { id: 1 }, class: "firefox", floating: true, pinned: true },
  { at: [100, 100], size: [300, 300], workspace: { id: 1 }, class: "thunar", floating: true }], 1, 0, 0, 1920, 1080);
check(pip.length === 2 && G.windowAt(pip, 1600, 900).name === "firefox" && G.windowAt(pip, 200, 200).name === "mpv",
  "fullscreen: a pinned floating window over it (PiP) stays pickable, a plain floating one does not");
const dialog = G.windowRects([{ at: [0, 0], size: [1920, 1080], workspace: { id: 1 }, class: "firefox", fullscreen: 1 },
  { at: [600, 300], size: [700, 500], workspace: { id: 1 }, class: "chooser", floating: true, allowedOverFullscreen: true },
  { at: [0, 0], size: [960, 1080], workspace: { id: 1 }, class: "ghostty", allowedOverFullscreen: true }], 1, 0, 0, 1920, 1080);
check(dialog.length === 2 && G.windowAt(dialog, 700, 400).name === "chooser" && G.windowAt(dialog, 100, 100).name === "firefox",
  "fullscreen: a dialog opened over it is pickable, a tile never is");

check(same(G.dragRect(300, 200, 100.4, 50.6, 1920, 1080), { x: 100, y: 51, w: 200, h: 149 }), "drag up-left, rounded");
check(same(G.dragRect(-20, 1000, 50, 1200, 1920, 1080), { x: 0, y: 1000, w: 50, h: 80 }), "drag clipped to the screen");
check(G.isClick(10, 10, 13, 7) && !G.isClick(10, 10, 14, 10), "under 4 px travel = click");

check(G.slurp({ x: 12, y: 52, w: 900, h: 800 }, 1512, 0) === "1524,52 900x800", "slurp string in global px");
check(G.slurp({ x: 0, y: 0, w: 1512, h: 982 }, 0, 0) === "0,0 1512x982", "whole display");

let p = G.tagPos({ x: 100, y: 100, w: 200, h: 100 }, 80, 20, 1920, 1080, 6, true);
check(same(p, { x: 220, y: 206 }), "size under the bottom-right corner");
p = G.tagPos({ x: 100, y: 900, w: 200, h: 180 }, 80, 20, 1920, 1080, 6, true);
check(same(p, { x: 220, y: 1054 }), "no room under: inside the corner");
p = G.tagPos({ x: 0, y: 0, w: 60, h: 100 }, 80, 20, 1920, 1080, 6, true);
check(same(p, { x: 0, y: 106 }), "kept on the screen (left)");
p = G.tagPos({ x: 12, y: 52, w: 900, h: 800 }, 120, 24, 1920, 1080, 6, false);
check(same(p, { x: 12, y: 22 }), "name over the top-left corner");
p = G.tagPos({ x: 12, y: 10, w: 900, h: 800 }, 120, 24, 1920, 1080, 6, false);
check(same(p, { x: 12, y: 16 }), "no room over: inside");
const bar = { x: 378, y: 868, w: 760, h: 82 };   // the toolbar, bottom centre of 1512 × 982
p = G.tagPos({ x: 408, y: 898, w: 704, h: 84 }, 130, 28, 1512, 982, 6, false, bar);
check(same(p, { x: 408, y: 834 }), "name would sit under the toolbar: just above it");
p = G.tagPos({ x: 408, y: 898, w: 704, h: 84 }, 130, 28, 1512, 982, 6, false, null);
check(same(p, { x: 408, y: 864 }), "toolbar hidden (other screen / dragging): over the corner");
p = G.tagPos({ x: 10, y: 898, w: 300, h: 84 }, 130, 28, 1512, 982, 6, false, bar);
check(same(p, { x: 10, y: 864 }), "beside the toolbar: over the corner");

const keys = ["shot", "clip", "ocr", "qr", "record"];
check(G.cycle(keys, "shot", 1) === "clip" && G.cycle(keys, "record", 1) === "shot", "Tab forward wraps");
check(G.cycle(keys, "shot", -1) === "record", "Shift+Tab back wraps");
check(G.cycle(keys, "nope", 1) === "shot", "unknown: first");

if (failed) { console.log(failed + " failed"); process.exit(1); }
console.log("all ok");
