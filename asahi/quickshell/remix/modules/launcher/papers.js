// Papers in the launcher: `#` Zotero rows (asahi-zotero search JSON).
// QML: import "papers.js" as Papers
// Node: require("./papers.js") (papers_test.js)

function cite(key) {
  return "\\cite{" + key + "}"
}

// "https://doi.org/…" of a row, else its URL.
function link(it) {
  return it.doi ? "https://doi.org/" + it.doi : (it.url || "")
}

// asahi-zotero's JSON → launcher rows: title, "Authors · year · citekey"; Enter opens the PDF, else the item in Zotero.
// authors / venue / abstract / tags / link feed the side card. A PDF text hit (via "text") shows its snippet instead,
// with "in text" in the accessory slot.
function zoteroRows(json) {
  const items = JSON.parse(json || "[]")
  return items.map(it => ({
    id: "zot-" + it.select,
    name: it.title || "(untitled)",
    comment: it.snippet || [it.creators, it.year, it.citekey].filter(Boolean).join(" · "),
    inText: it.via === "text",
    accessory: it.via === "text" ? "in text" : "",
    glyph: it.pdf ? "󰈦" : "󰈙",
    tint: "red",
    special: "zotero",
    pdf: it.pdf || "",
    select: it.select,
    citekey: it.citekey || "",
    authors: it.authors || "", venue: it.venue || "", year: it.year || "", abstract: it.abstract || "", tags: it.tags || [], link: link(it),
    footer: (it.pdf ? "↩ opens the PDF" : "↩ opens it in Zotero") + (it.citekey ? "  ·  ⇧↩ copies " + cite(it.citekey) : "")
  }))
}

// Header count line: "12 items in your library" ("50+" at asahi-zotero's limit), then the PDF text hits.
function zoteroCount(rows) {
  const t = rows.filter(r => r.inText).length
  const n = rows.length - t
  if (n + t === 0) return "Nothing in your library"
  const own = n ? n + (n === 50 ? "+" : "") + " item" + (n !== 1 ? "s" : "") + " in your library" : "No title or author match"
  return t ? own + " · " + t + " in PDF text" : own
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = { cite: cite, zoteroRows: zoteroRows, link: link, zoteroCount: zoteroCount }
}
