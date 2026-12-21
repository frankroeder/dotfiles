// Synced lyrics for the shell's media card. On a track change MusicKit's own API client (the page's developer and
// user tokens) fetches the song's TTML once; the parsed lines go out as one record per track (empty without lyrics):
// window.postMessage → relay.js (isolated world) → background.js → native host asahi-apple-music-lyrics → a JSON file.
(function () {
  // TTML clock values: "12.345", "1:02.345", "0:01:02.345" (an "s" suffix too) → seconds, null otherwise.
  function seconds(s) {
    s = String(s == null ? "" : s).trim().replace(/s$/, "")
    if (!/^\d+(:\d+){0,2}(\.\d+)?$/.test(s)) return null
    return Math.round(s.split(":").reduce(function (t, p) { return t * 60 + Number(p) }, 0) * 1000) / 1000
  }

  var ENT = { amp: "&", lt: "<", gt: ">", quot: "\"", apos: "'" }
  function decode(s) {
    return s.replace(/&(#x[0-9a-f]+|#\d+|\w+);/gi, function (m, e) {
      if (e[0] === "#") return String.fromCodePoint(e[1] === "x" || e[1] === "X" ? parseInt(e.slice(2), 16) : Number(e.slice(1)))
      return ENT[e] !== undefined ? ENT[e] : m
    })
  }

  // Markup → plain text, whitespace collapsed (not trimmed).
  function plain(s) { return decode(s.replace(/<br\s*\/?>/g, " ").replace(/<[^>]*>/g, "")).replace(/\s+/g, " ") }

  // Word-timed <p> (syllable-lyrics): one {t, e, text} per timed <span> (Apple splits a word into syllable spans), a
  // space after the text where one follows it, so the texts joined give the line. The shell fills the line from these.
  function words(p) {
    var out = [], re = /<span\b([^>]*)>([^<]*)<\/span>/g, m, from = 0
    while ((m = re.exec(p))) {
      var b = /\sbegin="([^"]*)"/.exec(m[1]), e = /\send="([^"]*)"/.exec(m[1])
      if (!b || !e || seconds(b[1]) === null || seconds(e[1]) === null) continue
      var prev = out[out.length - 1]
      if (prev && / /.test(plain(p.slice(from, m.index))) && !/ $/.test(prev.text)) prev.text += " "
      out.push({ t: seconds(b[1]), e: seconds(e[1]), text: plain(m[2]) })
      from = re.lastIndex
    }
    return out
  }

  // One line per <p> (word-timed spans joined, kept as `words` too), sorted by start, with its end `e` where the TTML
  // has one (the shell marks instrumental breaks from it). Synced = every line has a begin time; Apple's untimed TTML
  // (itunes:timing="None") has none.
  function parse(ttml) {
    var lines = [], re = /<p\b([^>]*)>([\s\S]*?)<\/p>/g, m
    while ((m = re.exec(String(ttml || "")))) {
      var b = /\sbegin="([^"]*)"/.exec(m[1]), e = /\send="([^"]*)"/.exec(m[1]), w = words(m[2])
      var text = plain(m[2]).trim()
      var line = { t: b ? seconds(b[1]) : null, text: text }
      if (e && seconds(e[1]) !== null) line.e = seconds(e[1])
      if (w.length) line.words = w
      if (text) lines.push(line)
    }
    var synced = lines.length > 0 && lines.every(function (l) { return l.t !== null })
    if (synced) lines.sort(function (a, b) { return a.t - b.t })
    return { synced: synced, lines: lines }
  }

  if (typeof window === "undefined") { module.exports = { seconds: seconds, parse: parse }; return }

  var mk = null
  var last = null   // track id of the last record
  var tried = null, tries = 0   // retries of the track's failed fetch

  // MusicKit v3: api.music(path) resolves to { data: <response body> }; a throw becomes a rejection.
  function lyrics(id, kind) {
    return Promise.resolve().then(function () {
      return mk.api.music("/v1/catalog/" + mk.storefrontId + "/songs/" + id + "/" + kind)
    }).then(function (r) {
      var a = r.data.data[0].attributes
      return parse(a.ttml || a.ttmlLocalizations)
    })
  }

  function check() {
    var item = mk.nowPlayingItem
    if (!item) return
    // Library songs carry their catalog id in playParams.
    var pp = item.playParams || (item.attributes && item.attributes.playParams) || {}
    var id = String(pp.catalogId || item.id || "")
    if (id === last) return
    last = id
    if (id !== tried) { tried = id; tries = 0 }
    var rec = { trackId: id, title: item.title || "", artist: item.artistName || "", synced: false, lines: [] }
    function post(l) {
      if (id !== last) return   // a newer track won meanwhile
      if (l && l.lines.length) { rec.synced = l.synced; rec.lines = l.lines }
      window.postMessage({ asahiLyrics: rec }, location.origin)
    }
    if (!/^\d+$/.test(id) || (item.attributes && item.attributes.hasLyrics === false)) return post(null)
    // Word timings first (the line fills as it is sung); without them the line-timed /lyrics (the syllable answer
    // stands in when /lyrics fails).
    lyrics(id, "syllable-lyrics").then(function (l) {
      return l.lines.some(function (x) { return x.words }) ? l : lyrics(id, "lyrics").catch(function () { return l })
    }, function () { return lyrics(id, "lyrics") }).then(post, function () {
      post(null)
      // The fetch failed (the network right after a resume): asked again after 10 and 20 s, else the track stayed without
      // lyrics until another one played.
      if (id !== last || tries >= 2) return
      tries++
      setTimeout(function () { if (id === last) { last = null; check() } }, tries * 10000)
    })
  }

  var poll = setInterval(function () {
    try { mk = window.MusicKit && window.MusicKit.getInstance() } catch (e) { mk = null }
    if (!mk) return
    clearInterval(poll)
    mk.addEventListener("nowPlayingItemDidChange", check)
    check()
  }, 1000)
})()
