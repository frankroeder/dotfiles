// Projects (`~` in the launcher): git repos from `asahi-projects --json` ({path, name, branch, dirty, ahead, behind,
// last}), row subline and search order.
// Conservative ES2018 — QML JS and node tests both load this file.

function term(query) {
  const q = String(query || "").trim()
  if (q.charAt(0) !== "~") return null
  return q.substring(1).trim()
}

function ago(sec) {
  if (sec < 60) return "just now"
  if (sec < 3600) return Math.floor(sec / 60) + " min ago"
  if (sec < 48 * 3600) return Math.floor(sec / 3600) + " h ago"
  if (sec < 60 * 86400) return Math.floor(sec / 86400) + " d ago"
  if (sec < 730 * 86400) return Math.floor(sec / (30 * 86400)) + " mo ago"
  return Math.floor(sec / (365 * 86400)) + " y ago"
}

function tildify(p, home) {
  return home && (p === home || p.indexOf(home + "/") === 0) ? "~" + p.substring(home.length) : p
}

// "master ↑2 · ● changed · 2 h ago · ~/.dotfiles"
function subline(p, now, home) {
  const parts = [p.branch + (p.ahead > 0 ? " ↑" + p.ahead : "") + (p.behind > 0 ? " ↓" + p.behind : "")]
  if (p.dirty) parts.push("● changed")
  parts.push(p.last > 0 ? ago(Math.max(0, now - p.last)) : "no commits")
  parts.push(tildify(p.path, home))
  return parts.join(" · ")
}

// Empty: every repo, newest commit first. Else every word in the name or path; name start > name word start
// ("dot" → .dotfiles, "wham" → wham-rl) > name contains > path only, newest first within each.
function search(list, query, home) {
  const toks = String(query || "").toLowerCase().split(/\s+/).filter(function (t) { return t.length > 0 })
  const hits = []
  for (let i = 0; i < (list || []).length; i++) {
    const p = list[i]
    const name = String(p.name).toLowerCase()
    const hay = name + " " + tildify(p.path, home).toLowerCase()
    if (!toks.every(function (t) { return hay.indexOf(t) >= 0 })) continue
    const t = toks[0] || ""
    const r = !t || name.indexOf(t) === 0 ? 0
      : name.split(/[^a-z0-9]+/).some(function (w) { return w.indexOf(t) === 0 }) ? 1
      : name.indexOf(t) >= 0 ? 2 : 3
    hits.push({ p: p, r: r })
  }
  hits.sort(function (a, b) { return a.r - b.r || b.p.last - a.p.last })
  return hits.map(function (h) { return h.p })
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = { term: term, ago: ago, subline: subline, search: search }
}
