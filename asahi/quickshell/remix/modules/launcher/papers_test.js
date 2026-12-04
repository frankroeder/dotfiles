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

console.log("papers_test: ok");
