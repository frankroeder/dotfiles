// Which tray icons occupy the notch's three slots. Passive is dropped. Hidden is
// dropped. Pinned ids come first, in pin order; the rest fill what is left.
// node-testable via module.exports (tray_model_test.js).

function idOf(item) {
  return String(item && item.id || "")
}

function visibleItems(items, hidden, passive) {
  var out = []
  var hide = hidden || []
  for (var i = 0; i < (items || []).length; i++) {
    var it = items[i]
    if (!it || it.status === passive) continue
    if (hide.indexOf(idOf(it)) >= 0) continue
    out.push(it)
  }
  return out
}

function manageItems(items, passive) {
  var out = []
  for (var i = 0; i < (items || []).length; i++) {
    var it = items[i]
    if (it && it.status !== passive) out.push(it)
  }
  return out
}

function inlineItems(items, pinned, hidden, maxInline, passive) {
  var vis = visibleItems(items, hidden, passive)
  var order = {}
  var pins = pinned || []
  for (var p = 0; p < pins.length; p++) order[String(pins[p])] = p
  var first = []
  var rest = []
  for (var i = 0; i < vis.length; i++) {
    if (order[idOf(vis[i])] !== undefined) first.push(vis[i])
    else rest.push(vis[i])
  }
  first.sort(function(a, b) { return order[idOf(a)] - order[idOf(b)] })
  var n = maxInline > 0 ? maxInline : 0
  return first.concat(rest).slice(0, n)
}

// By item, not by id: every Electron app calls its icon chrome_status_icon_1, and the second one vanished.
function overflowItems(items, pinned, hidden, maxInline, passive) {
  var inline = inlineItems(items, pinned, hidden, maxInline, passive)
  return visibleItems(items, hidden, passive).filter(function(it) { return inline.indexOf(it) < 0 })
}

// Hidden icons whose app runs now: a hidden id of a closed app needs no "+N" pill.
function hiddenItems(items, hidden, passive) {
  return manageItems(items, passive).filter(function(it) { return (hidden || []).indexOf(idOf(it)) >= 0 })
}

// tray.json → { pinned, hidden }; empty lists for a missing or broken file.
function parseState(text) {
  var d = null
  try { d = JSON.parse(text) } catch (e) {}
  function list(v) { return Array.isArray(v) ? v.map(String) : [] }
  return { pinned: list(d && d.pinned), hidden: list(d && d.hidden) }
}

function togglePin(state, id) {
  id = String(id || "")
  var pinned = (state && state.pinned || []).slice()
  var hidden = (state && state.hidden || []).slice()
  if (!id) return { pinned: pinned, hidden: hidden }
  var i = pinned.indexOf(id)
  if (i >= 0) pinned.splice(i, 1)
  else {
    pinned.push(id)
    var h = hidden.indexOf(id)
    if (h >= 0) hidden.splice(h, 1)
  }
  return { pinned: pinned, hidden: hidden }
}

function toggleHide(state, id) {
  id = String(id || "")
  var pinned = (state && state.pinned || []).slice()
  var hidden = (state && state.hidden || []).slice()
  if (!id) return { pinned: pinned, hidden: hidden }
  var i = hidden.indexOf(id)
  if (i >= 0) hidden.splice(i, 1)
  else {
    hidden.push(id)
    var p = pinned.indexOf(id)
    if (p >= 0) pinned.splice(p, 1)
  }
  return { pinned: pinned, hidden: hidden }
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    visibleItems: visibleItems, manageItems: manageItems, inlineItems: inlineItems, overflowItems: overflowItems,
    hiddenItems: hiddenItems, parseState: parseState, togglePin: togglePin, toggleHide: toggleHide
  }
}
