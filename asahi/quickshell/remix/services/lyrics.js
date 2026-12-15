// Lyrics line lookup for services/Lyrics.qml. ES2018, node-testable (asahi/apple-music/lyrics_test.js).

// Index of the line sung at `s` seconds: the last one starting at or before it (lines sorted by `t`), -1 before
// the first.
function indexAt(lines, s) {
  var lo = 0, hi = (lines ? lines.length : 0) - 1, at = -1
  while (lo <= hi) {
    var mid = (lo + hi) >> 1
    if (lines[mid].t <= s) { at = mid; lo = mid + 1 } else hi = mid - 1
  }
  return at
}

// Instrumental breaks (DMS LyricsModel): a gap of more than `gap` s before a line, before the first one too, becomes a
// row of its own, {t, e, brk: true}: the strip shows a filling ring there instead of the last line. Needs the lines'
// ends (`e`, newer records); unsynced lines (t null) stay as they are.
function withBreaks(lines, gap) {
  var out = [], prevEnd = 0
  for (var i = 0; i < (lines ? lines.length : 0); i++) {
    var l = lines[i]
    if (l.t !== null && prevEnd !== null && l.t - prevEnd > gap) out.push({ t: prevEnd, e: l.t, brk: true, text: "" })
    out.push(l)
    prevEnd = typeof l.e === "number" ? Math.max(prevEnd || 0, l.e) : null   // duets overlap: the latest end so far
  }
  return out
}

// Word fill: the share 0..1 of a word-timed line's width sung at `s` seconds = up to the word being sung (the last
// started one, in line order) plus its sung share of its width; `width(text)` measures (FontMetrics in MediaCard).
// -1 for a line without word timings (`words` from syllable-lyrics).
function sungShare(line, s, width) {
  var w = line && line.words, i = 0, pre = ""
  if (!w || !w.length) return -1
  while (i < w.length && w[i].t <= s) i++
  if (i === 0) return 0
  for (var j = 0; j < i - 1; j++) pre += w[j].text
  var cur = w[i - 1], f = cur.e > cur.t ? Math.min(1, (s - cur.t) / (cur.e - cur.t)) : 1
  var a = width(pre), all = width(line.text)
  return all > 0 ? Math.min(1, (a + f * (width(pre + cur.text) - a)) / all) : 0
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = { indexAt: indexAt, withBreaks: withBreaks, sungShare: sungShare }
}
