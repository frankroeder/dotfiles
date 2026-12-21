// node asahi/quickshell/remix/modules/bar/components/tray_model_test.js
const assert = require("assert")
const T = require("./tray_model.js")

const P = 0
const items = [
  { id: "a", status: 1 },
  { id: "b", status: P },
  { id: "c", status: 1 },
  { id: "d", status: 2 },
  { id: "e", status: 1 }
]

assert.deepStrictEqual(T.manageItems(items, P).map(i => i.id), ["a", "c", "d", "e"], "passive dropped")
assert.deepStrictEqual(T.inlineItems(items, [], [], 3, P).map(i => i.id), ["a", "c", "d"], "first three of whoever registered")
assert.deepStrictEqual(T.inlineItems(items, ["e", "c"], [], 3, P).map(i => i.id), ["e", "c", "a"], "pins lead, in pin order")
assert.deepStrictEqual(T.inlineItems(items, ["e"], ["a"], 3, P).map(i => i.id), ["e", "c", "d"], "hidden leaves the slots")
assert.deepStrictEqual(T.overflowItems(items, ["e"], ["a"], 3, P).map(i => i.id), [], "three visible fit")
assert.deepStrictEqual(T.overflowItems(items, [], [], 3, P).map(i => i.id), ["e"], "the fourth waits behind +N")
assert.deepStrictEqual(T.togglePin({ pinned: [], hidden: ["a"] }, "a"), { pinned: ["a"], hidden: [] }, "pin unhides")
assert.deepStrictEqual(T.togglePin({ pinned: ["a"], hidden: [] }, "a"), { pinned: [], hidden: [] }, "pin again clears it")
assert.deepStrictEqual(T.toggleHide({ pinned: ["a"], hidden: [] }, "a"), { pinned: [], hidden: ["a"] }, "hide unpins")
assert.deepStrictEqual(T.toggleHide({ pinned: [], hidden: ["a"] }, "a"), { pinned: [], hidden: [] }, "hide again shows it")
assert.deepStrictEqual(T.inlineItems(items, ["missing"], [], 3, P).map(i => i.id), ["a", "c", "d"], "a pin for a gone icon changes nothing")

const twins = [{ id: "x", status: 1, n: 1 }, { id: "b", status: 1 }, { id: "c", status: 1 }, { id: "x", status: 1, n: 2 }]
assert.deepStrictEqual(T.overflowItems(twins, [], [], 3, P).map(i => i.n), [2], "a second icon with a shown one's id waits behind +N")
assert.deepStrictEqual(T.hiddenItems(items, ["a", "b", "gone"], P).map(i => i.id), ["a"], "hidden: only icons that are there")
assert.deepStrictEqual(T.parseState('{"pinned":["a"],"hidden":["b"]}'), { pinned: ["a"], hidden: ["b"] }, "state file")
for (const bad of ["", "{", "null", "[]", '{"pinned":"a"}', undefined])
  assert.deepStrictEqual(T.parseState(bad), { pinned: [], hidden: [] }, "broken state file: " + bad)
// FileView.text is a method: JSON.parse(text) threw into an empty catch and no pin outlived a restart.
const prefs = require("fs").readFileSync(require("path").join(__dirname, "../../../services/TrayPrefs.qml"), "utf8")
assert.ok(/parseState\(file\.text\(\)\)/.test(prefs), "TrayPrefs reads the file with text()")

console.log("tray_model_test.js: all ok")
