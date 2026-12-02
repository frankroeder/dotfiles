#!/usr/bin/env node
"use strict";

const assert = require("assert");
const P = require("./papers.js");

assert.strictEqual(P.cite("mnih2015human"), "\\cite{mnih2015human}");

// Zotero rows: subline, PDF first, else the item in Zotero; Shift+Enter hint only with a citekey.
const rows = P.zoteroRows(JSON.stringify([
  { key: "UUXJMNQ8", title: "Proximal Policy Optimization Algorithms", creators: "Schulman et al.", year: "2017",
    citekey: "Schulman_ProximalPolicy_2017", pdf: "/home/u/Zotero/storage/ABCD1234/ppo.pdf", type: "preprint",
    select: "zotero://select/library/items/UUXJMNQ8" },
  { key: "K2", title: "", creators: "", year: "", citekey: "", pdf: "", type: "book", select: "zotero://select/groups/7/items/K2" }
]));
assert.strictEqual(rows[0].comment, "Schulman et al. · 2017 · Schulman_ProximalPolicy_2017");
assert.strictEqual(rows[0].special, "zotero");
assert.strictEqual(rows[0].footer, "↩ opens the PDF  ·  ⇧↩ copies \\cite{Schulman_ProximalPolicy_2017}");
assert.strictEqual(rows[1].name, "(untitled)");
assert.strictEqual(rows[1].comment, "");
assert.strictEqual(rows[1].footer, "↩ opens it in Zotero");
assert.strictEqual(rows[1].id, "zot-zotero://select/groups/7/items/K2");
assert.deepStrictEqual(P.zoteroRows("[]"), []);

console.log("papers_test: ok");
