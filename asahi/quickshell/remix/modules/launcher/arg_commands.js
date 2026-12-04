// Argument-taking launcher shortcuts. Tab arms the prefix and the search
// field becomes the argument slot (dict, @engines, >, #, ;, !, =).
// QML: import "arg_commands.js" as ArgCommands
// Node: require("./arg_commands.js")

function placeholder(command, entry) {
  const cmd = String(command || "")
  if (cmd === "dict") return "Type a word to translate"
  if (cmd === ";") return "Type to filter emoji"
  if (cmd === ">") return "Search files in ~"
  if (cmd === "#") return "Search your Zotero library"
  if (cmd === "!") return "Search the web"
  if (cmd === "=") return "Type an expression"
  if (entry && entry.name) return "Search " + entry.name
  if (cmd.charAt(0) === "@" && cmd.length > 1) return "Type a search term"
  return "Type an argument"
}

function join(command, arg) {
  const cmd = String(command || "")
  const a = String(arg || "")
  if (!cmd) return a
  return a ? cmd + " " + a : cmd
}

function argFromQuery(query, command) {
  const q = String(query || "").trim()
  const cmd = String(command || "")
  if (!cmd) return q
  if (cmd === ">" || cmd === "#" || cmd === "!" || cmd === "=" || cmd === ";") {
    if (q.charAt(0) !== cmd) return ""
    return q.substring(1).replace(/^\s+/, "")
  }
  const low = q.toLowerCase()
  const head = cmd.toLowerCase()
  if (low === head) return ""
  if (low.indexOf(head + " ") === 0) return q.substring(cmd.length).replace(/^\s+/, "")
  return ""
}

function engineAfter(after, engines) {
  const raw = String(after || "").replace(/^\s+/, "")
  const low = raw.toLowerCase()
  const list = engines || []
  for (let i = 0; i < list.length; i++) {
    const p = String(list[i].prefix || "").toLowerCase()
    if (!p) continue
    if (low === p || low.indexOf(p + " ") === 0) {
      return {
        command: "@" + list[i].prefix,
        arg: raw.substring(p.length).replace(/^\s+/, ""),
        entry: list[i]
      }
    }
  }
  return null
}

function parse(query, engines) {
  const q = String(query || "").trim()
  if (!q) return null
  if (/^dict(?:\s|$)/i.test(q)) {
    return { command: "dict", arg: q.replace(/^dict\s*/i, "") }
  }
  if (q.charAt(0) === ">") return { command: ">", arg: q.substring(1).replace(/^\s+/, "") }
  if (q.charAt(0) === "#") return { command: "#", arg: q.substring(1).replace(/^\s+/, "") }
  if (q.charAt(0) === ";") return { command: ";", arg: q.substring(1).replace(/^\s+/, "") }
  if (q.charAt(0) === "!") return { command: "!", arg: q.substring(1).replace(/^\s+/, "") }
  if (q.charAt(0) === "=") return { command: "=", arg: q.substring(1).replace(/^\s+/, "") }
  if (q.charAt(0) === "@") {
    const after = q.substring(1)
    if (!String(after || "").trim()) return { command: "@", arg: "" }
    const hit = engineAfter(after, engines)
    if (hit) return { command: hit.command, arg: hit.arg }
    return null
  }
  return null
}

function uniqueEngine(query, engines) {
  let s = String(query || "").trim()
  if (s.charAt(0) !== "@") return null
  s = s.substring(1).replace(/^\s+/, "").toLowerCase()
  if (!s) return null
  const list = engines || []
  const hits = []
  for (let i = 0; i < list.length; i++) {
    const p = String(list[i].prefix || "").toLowerCase()
    if (!p) continue
    if (p === s || p.indexOf(s) === 0) hits.push(list[i])
  }
  return hits.length === 1 ? hits[0] : null
}

function entryCommand(entry) {
  if (!entry) return ""
  if (entry.prefix && (entry.special === "web" || entry.special === "doc")) {
    return "@" + entry.prefix
  }
  if (entry.id === "dict-prompt") return "dict"
  if (entry.special === "dict" && !entry.copy) return "dict"
  if (entry.special === "emoji" && !entry.copy) return ";"
  return ""
}

// Tab arms when the query or the selected row is a prefix with no argument yet.
// Already-filled arguments return null so Tab keeps walking the result list.
function tabArm(query, entry, engines) {
  const fromEntry = entryCommand(entry)
  if (fromEntry) {
    const arg = argFromQuery(query, fromEntry)
    if (arg) return null
    return { command: fromEntry, placeholder: placeholder(fromEntry, entry) }
  }
  const parsed = parse(query, engines)
  if (parsed) {
    if (parsed.command === "@") return null
    if (parsed.arg) return null
    return { command: parsed.command, placeholder: placeholder(parsed.command) }
  }
  const engine = uniqueEngine(query, engines)
  if (engine) {
    return { command: "@" + engine.prefix, placeholder: placeholder("@" + engine.prefix, engine) }
  }
  return null
}

// ":timer 10m tea" -> { duration: "10m", seconds: 600, label: "tea" }.
// Same grammar as asahi-timer: 90, 10m, 1h30m, 1:30 (= 90 s). ":timer at 14:30 standup" rings at that clock time
// (next occurrence; `now` is a Date, tests) -> { duration: "@14:30", at: "14:30", seconds, label }. null when incomplete.
function parseTimer(term, now) {
  const m = String(term || "").trim().match(/^timer(?:\s+(\S+))?(?:\s+(.*))?$/i)
  if (!m || !m[1]) return null
  if (m[1].toLowerCase() === "at") {
    const c = String(m[2] || "").match(/^(\d{1,2}):(\d{2})(?:\s+(.*))?$/)
    if (!c || Number(c[1]) > 23 || Number(c[2]) > 59) return null
    const n = now || new Date()
    const t = new Date(n.getTime())
    t.setHours(Number(c[1]), Number(c[2]), 0, 0)
    if (t.getTime() <= n.getTime()) t.setDate(t.getDate() + 1)
    const at = c[1].padStart(2, "0") + ":" + c[2]
    return { duration: "@" + at, at: at, seconds: Math.round((t.getTime() - n.getTime()) / 1000), label: (c[3] || "").trim() || "Timer" }
  }
  const dur = m[1]
  let secs = 0
  const clock = dur.match(/^(\d+):(\d{1,2})$/)
  if (clock) {
    secs = Number(clock[1]) * 60 + Number(clock[2])
  } else if (/^(?:\d+[hms])*\d+[hms]?$/.test(dur)) {
    // Only the last group may omit its unit: `(\d+[hms]?)+` backtracked exponentially.
    const re = /(\d+)([hms]?)/g
    let p
    while ((p = re.exec(dur)) !== null) {
      const n = Number(p[1])
      secs += p[2] === "h" ? n * 3600 : p[2] === "m" ? n * 60 : n
    }
  } else {
    return null
  }
  if (secs <= 0) return null
  return { duration: dur, seconds: secs, label: (m[2] || "").trim() || "Timer" }
}

// ":dnd 45m" / ":dnd 2h" / ":dnd 8:00" (until that clock time, next occurrence) / ":dnd off" ->
// { until: epoch ms, label } / { off: true }; null when not understood. `now` is a Date (tests).
function parseDnd(term, now) { return parseUntil("dnd", term, now) }
// ":awake 2h" / ":awake 18:00" / ":awake off": the same grammar for stay awake.
function parseAwake(term, now) { return parseUntil("awake", term, now) }
function parseUntil(word, term, now) {
  const m = String(term || "").trim().match(new RegExp("^" + word + "(?:\\s+(\\S+))?\\s*$", "i"))
  if (!m || !m[1]) return null
  const arg = m[1].toLowerCase()
  if (arg === "off") return { off: true }
  const clock = arg.match(/^(\d{1,2}):(\d{2})$/)
  if (clock) {
    const h = Number(clock[1]), min = Number(clock[2])
    if (h > 23 || min > 59) return null
    const t = new Date(now.getTime())
    t.setHours(h, min, 0, 0)
    if (t.getTime() <= now.getTime()) t.setDate(t.getDate() + 1)
    return { until: t.getTime(), label: "until " + clock[1].padStart(2, "0") + ":" + clock[2] }
  }
  const t = parseTimer("timer " + arg)
  if (!t || /^\d+:\d+$/.test(arg)) return null
  return { until: now.getTime() + t.seconds * 1000, label: "for " + formatShort(t.seconds) }
}

// ":night 21:00 7:00" -> { from: "21:00", to: "07:00" } (night-light schedule) / ":night off" -> { off: true } /
// ":night" -> {}; null when not understood (equal times would be a window of the whole day).
function parseNight(term) {
  const m = String(term || "").trim().match(/^night(?:\s+(.*))?$/i)
  if (!m) return null
  const arg = (m[1] || "").trim().toLowerCase()
  if (!arg) return {}
  if (arg === "off") return { off: true }
  const c = arg.match(/^(\d{1,2}):(\d{2})\s+(\d{1,2}):(\d{2})$/)
  if (!c || Number(c[1]) > 23 || Number(c[3]) > 23 || Number(c[2]) > 59 || Number(c[4]) > 59) return null
  const from = c[1].padStart(2, "0") + ":" + c[2], to = c[3].padStart(2, "0") + ":" + c[4]
  return from === to ? null : { from: from, to: to }
}

// ":def Fernweh" / ":lookup kick the bucket" -> the text for Look Up ("" while none is typed);
// null for any other action.
function parseLookup(term) {
  const m = String(term || "").trim().match(/^(?:def|lookup)(?:\s+([\s\S]*))?$/i)
  return m ? (m[1] || "").trim() : null
}

function formatSeconds(s) {
  s = Math.max(0, Math.floor(s))
  const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), r = s % 60
  const mm = h > 0 ? String(m).padStart(2, "0") : String(m)
  return (h > 0 ? h + ":" + mm : mm) + ":" + String(r).padStart(2, "0")
}

// Bar timer chip: "1h 5m" / "12m" / "45s" — "12:31" next to the clock read as a time of day.
function formatShort(s) {
  s = Math.max(0, Math.floor(s))
  const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60)
  if (h > 0) return h + "h " + m + "m"
  return m > 0 ? m + "m" : s + "s"
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    placeholder: placeholder,
    join: join,
    argFromQuery: argFromQuery,
    parse: parse,
    uniqueEngine: uniqueEngine,
    entryCommand: entryCommand,
    tabArm: tabArm,
    parseTimer: parseTimer,
    parseAwake: parseAwake,
    parseNight: parseNight,
    parseLookup: parseLookup,
    parseDnd: parseDnd,
    formatSeconds: formatSeconds,
    formatShort: formatShort
  }
}
