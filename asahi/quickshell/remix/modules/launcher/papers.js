// Papers in the launcher: `#` Zotero rows (asahi-zotero search JSON).
// QML: import "papers.js" as Papers
// Node: require("./papers.js") (papers_test.js)

function cite(key) {
  return "\\cite{" + key + "}"
}

// asahi-zotero's JSON → launcher rows: title, "Authors · year · citekey"; Enter opens the PDF, else the item in Zotero.
function zoteroRows(json) {
  const items = JSON.parse(json || "[]")
  return items.map(it => ({
    id: "zot-" + it.select,
    name: it.title || "(untitled)",
    comment: [it.creators, it.year, it.citekey].filter(Boolean).join(" · "),
    glyph: it.pdf ? "󰈦" : "󰈙",
    tint: "red",
    special: "zotero",
    pdf: it.pdf || "",
    select: it.select,
    citekey: it.citekey || "",
    footer: (it.pdf ? "↩ opens the PDF" : "↩ opens it in Zotero") + (it.citekey ? "  ·  ⇧↩ copies " + cite(it.citekey) : "")
  }))
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = { cite: cite, zoteroRows: zoteroRows }
}
