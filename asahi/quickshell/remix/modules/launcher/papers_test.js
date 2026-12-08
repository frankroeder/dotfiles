#!/usr/bin/env node
"use strict";

const assert = require("assert");
const P = require("./papers.js");

assert.strictEqual(P.cite("mnih2015human"), "\\cite{mnih2015human}");

// Zotero rows: subline, PDF first, else the item in Zotero; Shift+Enter hint only with a citekey.
const rows = P.zoteroRows(JSON.stringify([
  { key: "UUXJMNQ8", title: "Proximal Policy Optimization Algorithms", creators: "Schulman et al.", year: "2017",
    citekey: "Schulman_ProximalPolicy_2017", pdf: "/home/u/Zotero/storage/ABCD1234/ppo.pdf", type: "preprint",
    select: "zotero://select/library/items/UUXJMNQ8", authors: "John Schulman, Filip Wolski", venue: "arXiv", abstract: "We propose…",
    doi: "10.48550/arXiv.1707.06347", url: "http://arxiv.org/abs/1707.06347", tags: ["rl"] },
  { key: "K2", title: "", creators: "", year: "", citekey: "", pdf: "", type: "book", select: "zotero://select/groups/7/items/K2" }
]));
assert.strictEqual(rows[0].comment, "Schulman et al. · 2017 · Schulman_ProximalPolicy_2017");
assert.strictEqual(rows[0].special, "zotero");
assert.strictEqual(rows[0].footer, "↩ opens the PDF  ·  ⇧↩ copies \\cite{Schulman_ProximalPolicy_2017}");
assert.deepStrictEqual([rows[0].authors, rows[0].venue, rows[0].year, rows[0].abstract, rows[0].tags.join()],
  ["John Schulman, Filip Wolski", "arXiv", "2017", "We propose…", "rl"]);   // the side card's fields
assert.strictEqual(rows[0].link, "https://doi.org/10.48550/arXiv.1707.06347");   // DOI before the URL
assert.strictEqual(P.link({ url: "http://arxiv.org/abs/1707.06347" }), "http://arxiv.org/abs/1707.06347");
assert.deepStrictEqual([rows[1].authors, rows[1].abstract, rows[1].tags, rows[1].link], ["", "", [], ""]);
assert.strictEqual(rows[1].name, "(untitled)");
assert.strictEqual(rows[1].comment, "");
assert.strictEqual(rows[1].footer, "↩ opens it in Zotero");
assert.strictEqual(rows[1].id, "zot-zotero://select/groups/7/items/K2");
assert.deepStrictEqual(P.zoteroRows("[]"), []);
assert.deepStrictEqual([rows[0].inText, rows[0].accessory], [false, ""]);   // a title / author match: no mark

// A PDF text hit: its snippet is the subline, "in text" in the accessory slot; no snippet → the usual subline.
const text = P.zoteroRows(JSON.stringify([
  { title: "STORM", creators: "Zhang et al.", year: "2023", citekey: "", pdf: "/p.pdf", select: "zotero://select/library/items/S1",
    via: "text", snippet: "…a stochastic world model of the environment…" },
  { title: "No cache", creators: "Doe", year: "2020", citekey: "", pdf: "", select: "zotero://select/library/items/S2", via: "text", snippet: "" }
]));
assert.deepStrictEqual([text[0].comment, text[0].accessory, text[0].inText], ["…a stochastic world model of the environment…", "in text", true]);
assert.deepStrictEqual([text[1].comment, text[1].accessory], ["Doe · 2020", "in text"]);

// Header count: own matches ("50+" at the script's limit), then the text hits.
assert.strictEqual(P.zoteroCount(rows), "2 items in your library");
assert.strictEqual(P.zoteroCount(rows.slice(0, 1).concat(text)), "1 item in your library · 2 in PDF text");
assert.strictEqual(P.zoteroCount(text), "No title or author match · 2 in PDF text");
assert.strictEqual(P.zoteroCount(Array(50).fill(rows[0])), "50+ items in your library");
assert.strictEqual(P.zoteroCount([]), "Nothing in your library");

console.log("papers_test: ok");
