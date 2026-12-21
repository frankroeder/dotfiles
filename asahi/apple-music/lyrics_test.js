// node asahi/apple-music/lyrics_test.js — extension/lyrics.js (TTML parser, then the fetch against a fake MusicKit)
// and the shell's line lookup (quickshell/remix/services/lyrics.js).
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const vm = require("vm")

const L = require("./extension/lyrics.js")
const { indexAt, withBreaks, sungShare } = require("../quickshell/remix/services/lyrics.js")

assert.strictEqual(L.seconds("12.345"), 12.345)
assert.strictEqual(L.seconds("1:02.345"), 62.345)
assert.strictEqual(L.seconds("0:01:02.345"), 62.345)
assert.strictEqual(L.seconds("01:00:00"), 3600)
assert.strictEqual(L.seconds("7"), 7)
assert.strictEqual(L.seconds("4.5s"), 4.5)
assert.strictEqual(L.seconds(""), null)
assert.strictEqual(L.seconds("abc"), null)
assert.strictEqual(L.seconds(undefined), null)

// Line-timed, as the catalog's /lyrics sends it (head metadata, divs per song part, entities, a <br/>).
const lineTtml = `<tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal"
 xmlns:ttm="http://www.w3.org/ns/ttml#metadata" itunes:timing="Line" xml:lang="en"><head><metadata>
<iTunesMetadata xmlns="http://music.apple.com/lyric-ttml-internal" leadingSilence="0.420"><songwriters>
<songwriter>A Writer</songwriter></songwriters></iTunesMetadata></metadata></head><body dur="3:31.200">
<div begin="12.345" end="1:02.500" itunes:songPart="Verse">
<p begin="12.345" end="15.100" itunes:key="L1" ttm:agent="v1">Rock &amp; roll &#39;til dawn</p>
<p begin="15.1" end="1:02.5" itunes:key="L2" ttm:agent="v1">Second<br/>line</p></div>
<div begin="1:05.000" end="0:01:20.000"><p begin="0:01:05.000" end="0:01:20.000" itunes:key="L3">Third &lt;3 &#x2665;</p>
<p begin="1:30.000" end="1:31.000" itunes:key="L4">   </p></div></body></tt>`
assert.deepStrictEqual(L.parse(lineTtml), { synced: true, lines: [
  { t: 12.345, e: 15.1, text: "Rock & roll 'til dawn" }, { t: 15.1, e: 62.5, text: "Second line" },
  { t: 65, e: 80, text: "Third <3 ♥" }
] }, "line-timed with ends; empty lines dropped")

// Word-timed (syllable-lyrics): spans joined as written, each kept as a word {t, e, text} with the space after it.
const wordTtml = `<tt itunes:timing="Word"><body><div><p begin="1:00.000" end="1:02.000"><span begin="1:00.000" end="1:00.400">Beau</span>` +
  `<span begin="1:00.400" end="1:00.900">tiful</span> <span begin="1:01.000" end="1:02.000">day</span></p>` +
  `<p begin="50.000" end="52.000"><span begin="50.0" end="52.0">Earlier</span></p></div></body></tt>`
assert.deepStrictEqual(L.parse(wordTtml), { synced: true, lines: [
  { t: 50, e: 52, text: "Earlier", words: [{ t: 50, e: 52, text: "Earlier" }] },
  { t: 60, e: 62, text: "Beautiful day",
    words: [{ t: 60, e: 60.4, text: "Beau" }, { t: 60.4, e: 60.9, text: "tiful " }, { t: 61, e: 62, text: "day" }] }
] }, "word-timed, sorted by start")

// Syllable-lyrics as Apple's format is assumed to look (TTML spec + the line TTML above; not seen live): agents in the
// head, a timed <span> per word or syllable, line breaks between spans, a background vocal <span ttm:role="x-bg"> around
// its own timed spans, entities.
const sylTtml = `<tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal"
 xmlns:ttm="http://www.w3.org/ns/ttml#metadata" itunes:timing="Word" xml:lang="en"><head><metadata>
<ttm:agent type="person" xml:id="v1"/></metadata></head><body dur="3:20.000"><div begin="10.000" end="16.500" itunes:songPart="Verse">
<p begin="10.000" end="13.000" itunes:key="L1" ttm:agent="v1"><span begin="10.000" end="10.400">Rock</span> <span begin="10.400"
 end="10.700">&amp;</span>
<span begin="10.700" end="11.200">roll</span> <span begin="11.200" end="11.600">for</span><span begin="11.600" end="12.100">ev</span><span
 begin="12.1" end="13">er</span></p>
<p begin="13.500" end="16.500" itunes:key="L2" ttm:agent="v1"><span begin="13.500" end="14.200">Stay</span> <span ttm:role="x-bg"><span begin="14.500"
 end="15.000">(oh</span> <span begin="15.000" end="16.500">oh)</span></span></p></div></body></tt>`
const syl = L.parse(sylTtml).lines
assert.deepStrictEqual(syl.map((l) => l.text), ["Rock & roll forever", "Stay (oh oh)"])
assert.deepStrictEqual(syl[0].words.map((w) => w.text), ["Rock ", "& ", "roll ", "for", "ev", "er"], "syllables of one word stay apart")
assert.deepStrictEqual(syl[1].words, [{ t: 13.5, e: 14.2, text: "Stay " }, { t: 14.5, e: 15, text: "(oh " }, { t: 15, e: 16.5, text: "oh)" }],
  "background vocal spans in line order")
for (const l of syl) assert.strictEqual(l.words.map((w) => w.text).join(""), l.text, "words joined = the line")

// Untimed lyrics: plain lines, not synced.
assert.deepStrictEqual(L.parse(`<tt itunes:timing="None"><body><div><p>First</p><p>Second</p></div></body></tt>`),
  { synced: false, lines: [{ t: null, text: "First" }, { t: null, text: "Second" }] })
assert.deepStrictEqual(L.parse(""), { synced: false, lines: [] })
assert.deepStrictEqual(L.parse(undefined), { synced: false, lines: [] })

// Shell lookup: the last line started at or before the position.
const lines = L.parse(lineTtml).lines
assert.strictEqual(indexAt(lines, 0), -1, "before the first line")
assert.strictEqual(indexAt(lines, 12.345), 0, "on the first start")
assert.strictEqual(indexAt(lines, 15), 0)
assert.strictEqual(indexAt(lines, 15.1), 1)
assert.strictEqual(indexAt(lines, 64.9), 1)
assert.strictEqual(indexAt(lines, 1000), 2, "past the end: the last line")
assert.strictEqual(indexAt([], 5), -1)
assert.strictEqual(indexAt(undefined, 5), -1)
// Instrumental breaks: a gap over 5 s before a line (before the first one too) becomes a row {t, e, brk}.
const brk = (l) => withBreaks(l, 5).map((x) => x.brk ? "~" + x.t + "-" + x.e : x.text)
assert.deepStrictEqual(brk(lines), ["~0-12.345", "Rock & roll 'til dawn", "Second line", "Third <3 ♥"],
  "intro break; 62.5 → 65 is no break")
assert.deepStrictEqual(brk([{ t: 3, e: 6, text: "a" }, { t: 20, e: 24, text: "b" }]), ["a", "~6-20", "b"], "a solo")
assert.deepStrictEqual(brk([{ t: 3, text: "a" }, { t: 20, text: "b" }]), ["a", "b"], "no line ends (an old record): no breaks")
assert.deepStrictEqual(brk([{ t: 10, e: 30, text: "a" }, { t: 12, e: 15, text: "b" }, { t: 25, e: 28, text: "c" }]),
  ["~0-10", "a", "b", "c"], "duet: a short line inside a long one makes no break before the long one ends")
assert.deepStrictEqual(brk([{ t: null, text: "a" }, { t: null, text: "b" }]), ["a", "b"], "unsynced: untouched")
assert.strictEqual(indexAt(withBreaks(lines, 5), 8), 0, "in the intro the break row is current")
// Word fill: the line's sung share of its width (here one unit per character).
const len = (s) => s.length
const near = (got, want, m) => assert.ok(Math.abs(got - want) < 1e-9, m + ": " + got + " ≠ " + want)
assert.strictEqual(sungShare(syl[0], 9, len), 0, "before the first word")
near(sungShare(syl[0], 10.2, len), 2.5 / 19, "half of \"Rock \"")
near(sungShare(syl[0], 11.6, len), 15 / 19, "\"ev\" just started: \"Rock & roll for\" sung")
near(sungShare(syl[0], 12.55, len), 18 / 19, "half of \"er\"")
assert.strictEqual(sungShare(syl[0], 40, len), 1, "past the last word")
near(sungShare(syl[1], 14.3, len), 5 / 12, "between words: up to the end of the last one")
assert.strictEqual(sungShare(lines[0], 13, len), -1, "line-timed: no fill")
assert.strictEqual(sungShare(withBreaks(lines, 5)[0], 3, len), -1, "a break row: no fill")
assert.strictEqual(sungShare({ text: "", words: [{ t: 0, e: 1, text: "" }] }, 0.5, len), 0, "nothing to measure")
const many = Array.from({ length: 101 }, (_, i) => ({ t: i * 2 }))
for (let s = -1; s < 205; s += 0.5) assert.strictEqual(indexAt(many, s), Math.min(100, Math.floor(s / 2)), "binary search at " + s)

// The page side: one record per track change, fetched through MusicKit's API client.
const src = fs.readFileSync(path.join(__dirname, "extension", "lyrics.js"), "utf8")
let poll = null
const posts = []
const calls = []
const responses = {}    // path → ttml, or an Error to reject with
const mk = {
  storefrontId: "de",
  nowPlayingItem: null,
  listeners: {},
  addEventListener(ev, fn) { this.listeners[ev] = fn },
  api: {
    music(p) {
      calls.push(p)
      const r = responses[p]
      if (r === undefined) return Promise.reject(new Error("404"))
      return r instanceof Error ? Promise.reject(r) : Promise.resolve({ data: { data: [{ attributes: { ttml: r } }] } })
    }
  }
}
const win = { postMessage(msg, origin) { posts.push({ msg: JSON.parse(JSON.stringify(msg)), origin }) } }
let retry = null   // the last setTimeout: { fn, ms }
vm.runInContext(src, vm.createContext({ setTimeout: (fn, ms) => { retry = { fn, ms } }, window: win, location: { origin: "https://music.apple.com" }, setInterval: (fn) => { poll = fn; return 1 },
  clearInterval: () => { poll = null } }))
const flush = () => new Promise((r) => setTimeout(r, 0))
const change = async (item) => { mk.nowPlayingItem = item; mk.listeners.nowPlayingItemDidChange(); await flush() }
const last = () => posts[posts.length - 1].msg.asahiLyrics

;(async () => {
  poll()
  assert.ok(poll, "keeps polling until MusicKit shows up")
  win.MusicKit = { getInstance: () => mk }
  mk.nowPlayingItem = { id: "111", title: "Song A", artistName: "Band", attributes: { hasLyrics: true } }
  responses["/v1/catalog/de/songs/111/lyrics"] = lineTtml
  poll()
  assert.strictEqual(poll, null, "polling stops once attached")
  assert.strictEqual(typeof mk.listeners.nowPlayingItemDidChange, "function")
  await flush()
  assert.deepStrictEqual(calls, ["/v1/catalog/de/songs/111/syllable-lyrics", "/v1/catalog/de/songs/111/lyrics"],
    "the playing track at attach time: no syllable-lyrics, the line-timed lyrics")
  assert.strictEqual(posts.length, 1)
  assert.strictEqual(posts[0].origin, "https://music.apple.com")
  assert.deepStrictEqual(last(), { trackId: "111", title: "Song A", artist: "Band", synced: true, lines })

  mk.listeners.nowPlayingItemDidChange()
  await flush()
  assert.strictEqual(calls.length, 2, "once per track")
  assert.strictEqual(posts.length, 1)

  // A library song: the catalog id from playParams; syllable-lyrics answers with word timings, /lyrics is not asked.
  responses["/v1/catalog/de/songs/222/syllable-lyrics"] = sylTtml
  await change({ id: "i.AbC", title: "Song B", artistName: "Band", playParams: { id: "i.AbC", catalogId: "222", isLibrary: true } })
  assert.deepStrictEqual(calls.slice(2), ["/v1/catalog/de/songs/222/syllable-lyrics"])
  assert.strictEqual(last().trackId, "222")
  assert.deepStrictEqual(last().lines, syl)

  // syllable-lyrics without word timings (line-timed TTML there): the line-timed /lyrics.
  responses["/v1/catalog/de/songs/223/syllable-lyrics"] = lineTtml
  responses["/v1/catalog/de/songs/223/lyrics"] = lineTtml.replace("Second", "From lyrics")
  await change({ id: "223", title: "Song C", artistName: "Band" })
  assert.deepStrictEqual(calls.slice(3), ["/v1/catalog/de/songs/223/syllable-lyrics", "/v1/catalog/de/songs/223/lyrics"])
  assert.strictEqual(last().lines[1].text, "From lyrics line")

  // No lyrics: an empty record (the card says so), fetched only when the catalog does not rule it out.
  await change({ id: "333", title: "Instrumental", artistName: "Band", attributes: { hasLyrics: false } })
  assert.strictEqual(calls.length, 5, "hasLyrics false: no fetch")
  assert.deepStrictEqual(last(), { trackId: "333", title: "Instrumental", artist: "Band", synced: false, lines: [] })
  await change({ id: "i.upload", title: "Own upload", artistName: "Me", playParams: { id: "i.upload", isLibrary: true } })
  assert.strictEqual(calls.length, 5, "no catalog id: no fetch")
  assert.deepStrictEqual(last().lines, [])
  await change({ id: "444", title: "Gone", artistName: "Band" })
  assert.deepStrictEqual(calls.slice(5), ["/v1/catalog/de/songs/444/syllable-lyrics", "/v1/catalog/de/songs/444/lyrics"])
  assert.deepStrictEqual(last(), { trackId: "444", title: "Gone", artist: "Band", synced: false, lines: [] }, "both fail: empty")
  // … and asked again twice (10 s, 20 s): the network may be back; then the track stays without.
  assert.strictEqual(retry.ms, 10000)
  retry.fn(); await flush()
  assert.strictEqual(calls.length, 9, "first retry")
  assert.strictEqual(retry.ms, 20000)
  responses["/v1/catalog/de/songs/444/lyrics"] = lineTtml
  retry.fn(); await flush()
  assert.deepStrictEqual(last().lines, lines, "the second retry lands")
  retry = null
  await change({ id: "445", title: "Gone too", artistName: "Band" })
  for (let i = 0; i < 2; i++) { const r = retry; retry = null; r.fn(); await flush() }
  assert.strictEqual(retry, null, "no third retry")
  await change({ id: "446", title: "Skipped fast", artistName: "Band" })
  const old = retry
  await change({ id: "333", title: "Instrumental", artistName: "Band", attributes: { hasLyrics: false } })
  const asked = calls.length
  old.fn(); await flush()
  assert.strictEqual(calls.length, asked, "a retry for a track already gone does nothing")
  // syllable-lyrics without word timings and /lyrics fails: the syllable answer, line-timed.
  responses["/v1/catalog/de/songs/224/syllable-lyrics"] = lineTtml
  responses["/v1/catalog/de/songs/224/lyrics"] = new Error("404")
  await change({ id: "224", title: "Song D", artistName: "Band" })
  assert.strictEqual(last().trackId, "224")
  assert.strictEqual(last().lines[1].text, "Second line", "the syllable answer stands in")

  // A slow answer for a track already skipped is dropped.
  let answer = null
  mk.api.music = (p) => { calls.push(p); return new Promise((r) => { answer = r }) }
  mk.nowPlayingItem = { id: "555", title: "Skipped", artistName: "Band" }
  mk.listeners.nowPlayingItemDidChange()
  await flush()
  const n = posts.length
  mk.api.music = () => Promise.reject(new Error("404"))
  await change({ id: "666", title: "Next", artistName: "Band" })
  answer({ data: { data: [{ attributes: { ttml: lineTtml } }] } })
  await flush()
  assert.strictEqual(posts.length, n + 1, "only the newer track's record")
  assert.strictEqual(last().trackId, "666")

  // An API client that throws (other MusicKit build) gives an empty record, not an exception.
  mk.api = {}
  await change({ id: "777", title: "Odd", artistName: "Band" })
  assert.strictEqual(last().trackId, "777")

  console.log("lyrics_test: ok")
})().catch((e) => { console.error(e); process.exit(1) })
