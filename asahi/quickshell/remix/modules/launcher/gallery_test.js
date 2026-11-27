#!/usr/bin/env node
"use strict";
const fs = require("fs");
const path = require("path");
const G = require("./gallery.js");

if (G.label("/home/x/screenshots/screenshot-2026-09-14_12-00-00.png") !== "2026-09-14_12-00-00") throw new Error("shot label");
if (G.label("/home/x/Videos/recording-2026-09-14_12-00-00.mp4") !== "2026-09-14_12-00-00") throw new Error("rec label");

const shotCmd = G.scanCommand("shots", "/home/x/");
if (shotCmd.indexOf("\"/home/x/screenshots\"") === -1 || shotCmd.indexOf("-iname '*.png'") === -1 || shotCmd.indexOf("-iname '*.jpg'") === -1) throw new Error("shot cmd lists every image in the folder: " + shotCmd);
if (shotCmd.indexOf("sort -rn") === -1) throw new Error("shots newest (mtime) first");
if (shotCmd.indexOf("rm -f") === -1 || shotCmd.indexOf("/.cache/asahi/shot-thumbs") === -1) throw new Error("scan prunes orphaned thumbs");
if (G.thumbPath("/home/x/screenshots/a.png", "/home/x") !== "/home/x/.cache/asahi/shot-thumbs/a.png.jpg") throw new Error("thumb path keeps the extension");
if (G.label("/x/screenshot_2026-05-21_21-42-14.png") !== "2026-05-21_21-42-14") throw new Error("underscore shot label");
const vidCmd = G.scanCommand("videos", "/home/x");
if (vidCmd.indexOf("\"/home/x/Videos\"") === -1 || vidCmd.indexOf("recording-*.mp4") === -1) throw new Error("vid cmd " + vidCmd);
if (vidCmd.indexOf("ffmpeg") === -1 || vidCmd.indexOf("/.cache/asahi/video-thumbs") === -1 || vidCmd.indexOf("shot-thumbs") !== -1)
  throw new Error("recordings get a preview frame in their own folder: " + vidCmd);
if (G.thumbPath("/home/x/Videos/recording-a.mp4", "/home/x") !== "/home/x/.cache/asahi/video-thumbs/recording-a.mp4.jpg")
  throw new Error("video thumb path");

const mapped = G.mapPaths("/home/x/Videos/recording-a.mp4\n/home/x/Videos/recording-b.mp4\n");
if (mapped.length !== 2 || mapped[0].label !== "a" || mapped[1].path !== "/home/x/Videos/recording-b.mp4") throw new Error("map");
if (G.mapPaths("").length !== 0) throw new Error("empty scan");

// Short (< 0.5 s) clip falls back to frame 0 instead of writing an empty thumb (also over an older thumb);
// a broken file writes a 0-byte marker.
const { execFileSync } = require("child_process");
const os = require("os");
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "gallery-test-"));
try {
  const vids = path.join(tmp, "Videos");
  fs.mkdirSync(vids, { recursive: true });
  const shortClip = path.join(vids, "recording-short.mp4");
  const brokenClip = path.join(vids, "recording-broken.mp4");
  // mpeg4: built into Fedora's ffmpeg-free (libopenh264 can be the noopenh264 stub).
  execFileSync("ffmpeg", ["-v", "error", "-y", "-f", "lavfi", "-i", "color=c=blue:s=64x64:d=0.2", "-c:v", "mpeg4", shortClip]);
  fs.writeFileSync(brokenClip, "not-an-mp4");
  fs.mkdirSync(G.thumbDir(tmp, true), { recursive: true });
  fs.writeFileSync(G.thumbPath(shortClip, tmp), "stale");
  fs.utimesSync(G.thumbPath(shortClip, tmp), 0, 0);
  const out = execFileSync("sh", ["-c", G.scanCommand("videos", tmp)], { encoding: "utf8" });
  if (out.indexOf("recording-short.mp4") === -1) throw new Error("short clip missing from scan");
  const shortThumb = fs.readFileSync(G.thumbPath(shortClip, tmp));
  const brokenThumb = fs.statSync(G.thumbPath(brokenClip, tmp));
  if (shortThumb[0] !== 0xff || shortThumb[1] !== 0xd8) throw new Error("short (< 0.5 s) clip: no fresh JPEG thumb");
  if (brokenThumb.size !== 0) throw new Error("broken clip should leave 0-byte marker");
} finally {
  fs.rmSync(tmp, { recursive: true, force: true });
}

const qml = fs.readFileSync(path.join(__dirname, "LauncherWindow.qml"), "utf8");
if (qml.indexOf("gallery.js") === -1) throw new Error("LauncherWindow must import gallery.js");
if (qml.indexOf("scanVideos") === -1 || qml.indexOf("galleryKind") === -1) throw new Error("LauncherWindow must have the videos tab");

const pane = fs.readFileSync(path.join(__dirname, "panes/ScreenshotsPane.qml"), "utf8");
if (pane.indexOf("id: shotHoverActions") === -1) throw new Error("screenshot hover actions row missing");
if (!/opacity:\s*tileHover\.hovered \? 1 : 0/.test(pane)) {
  throw new Error("hover actions must follow tile HoverHandler so buttons stay visible when the cursor moves onto them");
}
if (/shotHoverActions[\s\S]{0,400}opacity:\s*hma\.containsMouse/.test(pane)) {
  throw new Error("hover actions must not use hma.containsMouse (IconBtn steals it and hides the row)");
}
// Image preview + image/png copy cannot handle mp4: preview/copy hide on the videos tab.
if (!/visible:\s*!shotsPane\.videoMode;\s*icon:\s*"󰋲"/.test(pane)) {
  throw new Error("preview button must hide on videos");
}
if (!/visible:\s*!shotsPane\.videoMode;\s*icon:\s*"󰆏"/.test(pane)) {
  throw new Error("copy button must hide on videos");
}

console.log("ok  gallery.js + LauncherWindow.qml + ScreenshotsPane.qml");
