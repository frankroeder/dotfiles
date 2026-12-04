#!/usr/bin/env node
"use strict";

const assert = require("assert");
const A = require("./arg_commands.js");

const engines = [
  { name: "dict.cc", prefix: "dcc", url: "https://www.dict.cc/?s=%TERM%" },
  { name: "Jax Documentation", prefix: "jaxdoc", url: "https://docs.jax.dev/?q=%TERM%" },
  { name: "Kagi", prefix: "kagi", url: "https://kagi.com/search?q=%TERM%" }
];

assert.strictEqual(A.join("dict", ""), "dict");
assert.strictEqual(A.join("dict", "haus"), "dict haus");
assert.strictEqual(A.join("@dcc", "haus"), "@dcc haus");
assert.strictEqual(A.join(">", "src"), "> src");
assert.strictEqual(A.join("!", "hypr"), "! hypr");
assert.strictEqual(A.join("=", "2+2"), "= 2+2");
assert.strictEqual(A.join(";", "smile"), "; smile");
assert.deepStrictEqual(A.parse("; fire", engines), { command: ";", arg: "fire" });
assert.strictEqual(A.placeholder(";"), "Type to filter emoji");
assert.strictEqual(A.placeholder("#"), "Search your Zotero library");
assert.deepStrictEqual(A.parse("#mnih dqn", engines), { command: "#", arg: "mnih dqn" });
assert.strictEqual(A.argFromQuery("# mnih", "#"), "mnih");
assert.deepStrictEqual(A.tabArm("#", null, engines), { command: "#", placeholder: "Search your Zotero library" });

assert.strictEqual(A.argFromQuery("dict", "dict"), "");
assert.strictEqual(A.argFromQuery("dict haus", "dict"), "haus");
assert.strictEqual(A.argFromQuery("@dcc haus tür", "@dcc"), "haus tür");
assert.strictEqual(A.argFromQuery("> src/foo", ">"), "src/foo");
assert.strictEqual(A.argFromQuery("apps", "dict"), "");

assert.deepStrictEqual(A.parse("dict", engines), { command: "dict", arg: "" });
assert.deepStrictEqual(A.parse("dict haus", engines), { command: "dict", arg: "haus" });
assert.deepStrictEqual(A.parse("@dcc", engines), { command: "@dcc", arg: "" });
assert.deepStrictEqual(A.parse("@dcc haus", engines), { command: "@dcc", arg: "haus" });
assert.deepStrictEqual(A.parse("@", engines), { command: "@", arg: "" });
assert.strictEqual(A.parse("@nope", engines), null);
assert.strictEqual(A.parse("firefox", engines), null);

assert.strictEqual(A.uniqueEngine("@jax", engines).prefix, "jaxdoc");
assert.strictEqual(A.uniqueEngine("@dcc", engines).prefix, "dcc");
assert.strictEqual(A.uniqueEngine("dcc", engines), null);
assert.strictEqual(A.uniqueEngine("@", engines), null);
assert.strictEqual(A.uniqueEngine("@j", engines).prefix, "jaxdoc");
assert.strictEqual(A.uniqueEngine("@x", engines), null);

const dictTab = A.tabArm("dict", null, engines);
assert.ok(dictTab && dictTab.command === "dict", "tab on dict arms dict");
assert.ok(dictTab.placeholder.toLowerCase().indexOf("word") >= 0, "dict placeholder asks for a word");
assert.strictEqual(A.tabArm("dict haus", null, engines), null, "dict with a word keeps Tab for results");

const dccTab = A.tabArm("@dcc", null, engines);
assert.ok(dccTab && dccTab.command === "@dcc", "tab on @dcc arms the engine");
assert.strictEqual(A.tabArm("@dcc haus", null, engines), null, "@dcc with a term keeps Tab for results");

const jaxTab = A.tabArm("@jax", null, engines);
assert.ok(jaxTab && jaxTab.command === "@jaxdoc", "partial @jax tabs to jaxdoc");

const fromRow = A.tabArm("", { special: "doc", prefix: "dcc", name: "dict.cc" }, engines);
assert.ok(fromRow && fromRow.command === "@dcc", "Tab on a web row arms @prefix");
assert.ok(fromRow.placeholder.indexOf("dict.cc") >= 0, "web placeholder names the engine");

const prompt = A.tabArm("dict", { id: "dict-prompt", special: "noop" }, engines);
assert.ok(prompt && prompt.command === "dict", "Tab on dict-prompt arms dict");

assert.strictEqual(A.tabArm("@", { title: "Kagi" }, engines), null, "bare @ still picks an engine");
assert.strictEqual(A.tabArm("firefox", null, engines), null, "plain app query does not arm");

assert.strictEqual(A.placeholder("dict"), "Type a word to translate");
assert.ok(A.placeholder("@dcc", { name: "dict.cc" }).indexOf("dict.cc") >= 0);

const now = new Date(2026, 10, 24, 21, 30, 0);
assert.deepStrictEqual(A.parseDnd("dnd 45m", now), { until: now.getTime() + 45 * 60000, label: "for 45m" });
assert.deepStrictEqual(A.parseDnd("dnd 2h", now), { until: now.getTime() + 7200000, label: "for 2h 0m" });
assert.deepStrictEqual(A.parseDnd("dnd 8:00", now), { until: new Date(2026, 10, 25, 8, 0).getTime(), label: "until 08:00" }, "8:00 = tomorrow");
assert.deepStrictEqual(A.parseDnd("dnd 23:15", now), { until: new Date(2026, 10, 24, 23, 15).getTime(), label: "until 23:15" }, "later today");
assert.deepStrictEqual(A.parseDnd("dnd off", now), { off: true });
assert.strictEqual(A.parseDnd("dnd", now), null);
assert.strictEqual(A.parseDnd("dnd 25:00", now), null);
assert.strictEqual(A.parseDnd("dnd soon", now), null);
assert.deepStrictEqual(A.parseAwake("awake 2h", now), { until: now.getTime() + 7200000, label: "for 2h 0m" }, "stay awake: the :dnd grammar");
assert.deepStrictEqual(A.parseAwake("awake 23:15", now), { until: new Date(2026, 10, 24, 23, 15).getTime(), label: "until 23:15" });
assert.deepStrictEqual(A.parseAwake("awake off", now), { off: true });
assert.strictEqual(A.parseAwake("awake", now), null);
assert.strictEqual(A.parseAwake("dnd 2h", now), null, "each command only answers to its own word");
assert.strictEqual(A.parseDnd("awake 2h", now), null);
assert.deepStrictEqual(A.parseTimer("timer 10m tea"), { duration: "10m", seconds: 600, label: "tea" });
assert.deepStrictEqual(A.parseTimer("timer 1:30"), { duration: "1:30", seconds: 90, label: "Timer" });
assert.strictEqual(A.parseTimer("timer 1h15m30s").seconds, 4530, "h/m/s compound");
assert.strictEqual(A.parseTimer("timer 90 kettle on").label, "kettle on", "label keeps spaces");
assert.strictEqual(A.parseTimer("timer"), null, "no duration yet");
assert.strictEqual(A.parseTimer("timer 5x"), null, "bad unit");
assert.strictEqual(A.parseTimer("timer 0m"), null, "zero length");
const noon = new Date(2026, 11, 3, 12, 0, 0)
assert.deepStrictEqual(A.parseTimer("timer at 14:30 standup", noon), { duration: "@14:30", at: "14:30", seconds: 9000, label: "standup" });
assert.strictEqual(A.parseTimer("timer at 9:05", noon).seconds, 21 * 3600 + 300, "a past time rings tomorrow");
assert.strictEqual(A.parseTimer("timer at 9:05", noon).at, "09:05");
assert.strictEqual(A.parseTimer("timer at 25:00", noon), null, "bad hour");
assert.strictEqual(A.parseTimer("timer at", noon), null, "no time yet");
assert.deepStrictEqual(A.parseNight("night 21:00 7:00"), { from: "21:00", to: "07:00" });
assert.deepStrictEqual(A.parseNight("night off"), { off: true });
assert.deepStrictEqual(A.parseNight("night"), {});
assert.strictEqual(A.parseNight("night 21:00 21:00"), null, "equal times: the whole day");
assert.strictEqual(A.parseNight("night 25:00 7:00"), null, "bad hour");
assert.strictEqual(A.parseNight("nightlight"), null, "the action word stays an action");
assert.strictEqual(A.parseLookup("def Fernweh"), "Fernweh");
assert.strictEqual(A.parseLookup("LOOKUP  kick the bucket "), "kick the bucket", "phrase, case-insensitive");
assert.strictEqual(A.parseLookup("def"), "", "no word yet");
assert.strictEqual(A.parseLookup("default"), null, "a longer action name is not def");
assert.strictEqual(A.parseLookup("timer 10m"), null);
assert.strictEqual(A.formatSeconds(90), "1:30");
assert.strictEqual(A.formatSeconds(4530), "1:15:30");
assert.strictEqual(A.formatSeconds(5), "0:05");
assert.strictEqual(A.formatShort(751), "12m");
assert.strictEqual(A.formatShort(45), "45s");
assert.strictEqual(A.formatShort(3900), "1h 5m");

const fs = require("fs");
const path = require("path");
const qml = fs.readFileSync(path.join(__dirname, "LauncherWindow.qml"), "utf8");
assert.ok(qml.indexOf("ArgCommands.parseTimer") >= 0, "LauncherWindow builds :timer rows from parseTimer");
assert.ok(/key:\s*"timer"[^\n]*query:\s*":timer "/.test(qml), "Timer action seeds the :timer query");
assert.ok(qml.indexOf('import "arg_commands.js" as ArgCommands') >= 0, "LauncherWindow imports ArgCommands");
assert.ok(qml.indexOf("tryArmArgument") >= 0, "LauncherWindow Tab calls tryArmArgument");
assert.ok(qml.indexOf("argCommand") >= 0, "LauncherWindow keeps an armed prefix");

console.log("ok  arg_commands");
