.pragma library

// Sentinels for category drills that pivot to special handling.
const fileCategory = "Files"
// Query prefix of each prefixed category: typing it enters the category, entering it types it.
const categoryPrefix = { Files: ">", Windows: ",", Actions: ":", Keys: "?", Websearch: "@", Emoji: ";", Zotero: "#" }

// fd excludes (same as launcher ref for build dirs).
const fdExcludes = [
  "node_modules", "target", "dist", "build", ".cache",
  ".venv", "__pycache__", ".tox", ".next", ".nuxt"
]

const imageExts = ["png", "jpg", "jpeg", "webp", "gif", "bmp", "ico", "avif", "svg"]
const videoExts = ["mp4", "mkv", "webm", "mov", "avi", "m4v"]
const audioExts = ["mp3", "flac", "ogg", "wav", "m4a", "opus"]
const textExts = [
  "md", "txt", "qml", "lua", "toml", "sh", "bash", "zsh", "fish",
  "py", "js", "mjs", "cjs", "ts", "tsx", "jsx", "json", "jsonc",
  "yaml", "yml", "rs", "go", "c", "h", "cpp", "hpp", "cc", "hh",
  "html", "css", "scss", "conf", "ini", "cfg", "log", "csv", "xml",
  "rb", "java", "kt", "swift", "php", "sql", "vim", "el", "tex",
  "gitignore", "gitconfig", "dockerfile", "makefile", "env"
]

const fileIcons = {
  "dir": "󰉋", "file": "󰈔",
  "png": "󰋩", "jpg": "󰋩", "jpeg": "󰋩", "webp": "󰋩", "gif": "󰋩",
  "bmp": "󰋩", "ico": "󰋩", "avif": "󰋩", "svg": "󰜡",
  "mp4": "󰕧", "mkv": "󰕧", "webm": "󰕧", "mov": "󰕧", "avi": "󰕧",
  "mp3": "󰝚", "flac": "󰝚", "ogg": "󰝚", "wav": "󰝚",
  "pdf": "󰈦", "zip": "󰗄", "tar": "󰗄", "gz": "󰗄", "bz2": "󰗄", "xz": "󰗄", "7z": "󰗄", "rar": "󰗄",
  "md": "󰍔", "txt": "󰈙", "json": "󰘦", "py": "󰌠", "sh": "󱆃",
  "lua": "󰢱", "qml": "󰢫",
  "ini": "󰒓", "conf": "󰒓", "cfg": "󰒓", "toml": "󰒓", "yaml": "󰒓", "yml": "󰒓",
  "c": "󰙱", "h": "󰙱", "cpp": "󰙲", "hpp": "󰙲", "cc": "󰙲", "hh": "󰙲",
  "rs": "󱘗", "go": "󰟓", "js": "󰌞", "ts": "󰛦", "jsx": "󰜈", "tsx": "󰜈",
  "html": "󰌝", "css": "󰌜", "scss": "󰌜", "log": "󰦪", "csv": "󰈛",
  "dockerfile": "󰡨", "makefile": "󰣪", "license": "󰿃", "readme": "󰋽",
  "code": "󰅩", "config": "󰒓", "archive": "󰀼"
}

const categoryTints = {
  Quick: "sky",
  App: "blue",
  Windows: "lavender",
  Files: "yellow",
  Actions: "peach",
  Keys: "mauve",
  Emoji: "pink",
  Websearch: "teal",
  Zotero: "red",
  System: "maroon"
}

const deckTints = {
  dashboard: "sky",
  wallpaper: "lavender",
  screenshots: "yellow",
  media: "pink",
  network: "teal",
  monitors: "sapphire",
  temp: "peach",
  battery: "green",
  bluetooth: "blue",
  storage: "yellow",
  backup: "teal",
  clipboard: "lavender",
  servers: "mauve",
  packages: "green",
  screensaver: "mauve",
  "saver-start": "mauve",
  record: "maroon",
  "record-webcam": "maroon",
  "record-camera": "maroon",
  ocr: "peach",
  qr: "teal",
  nightlight: "yellow",
  reload: "sapphire",
  hypr: "blue",
  lock: "maroon"
}

const categoryNav = [
  { title: "Quick", icon: "󱎫", category: "Browse", isCategory: true, target: "Quick", tint: categoryTints.Quick },
  { title: "Apps", icon: "󰀻", category: "Browse", isCategory: true, target: "App", tint: categoryTints.App },
  { title: "Windows", icon: "󰖯", category: "Browse", isCategory: true, target: "Windows", tint: categoryTints.Windows, accessory: "," },
  { title: "Files", icon: "󰉋", category: "Browse", isCategory: true, target: fileCategory, tint: categoryTints.Files, accessory: ">" },
  { title: "Actions", icon: "󰜎", category: "Browse", isCategory: true, target: "Actions", tint: categoryTints.Actions, accessory: ":" },
  { title: "Keyboard Shortcuts", icon: "󰌌", category: "Browse", isCategory: true, target: "Keys", tint: categoryTints.Keys, accessory: "?" },
  { title: "Emoji", icon: "󰱨", category: "Browse", isCategory: true, target: "Emoji", tint: categoryTints.Emoji, accessory: ";" },
  { title: "Websearch", icon: "󰖟", category: "Browse", isCategory: true, target: "Websearch", tint: categoryTints.Websearch, accessory: "@" },
  { title: "Zotero", icon: "󱉟", category: "Browse", isCategory: true, target: "Zotero", tint: categoryTints.Zotero, accessory: "#" },
  { title: "System", icon: "󰐥", category: "Browse", isCategory: true, target: "System", tint: categoryTints.System }
]

// Launcher rows: the span each query term matched in the name, in `color`, for Text.StyledText (idea: end-4's
// SearchItem). Same places primaryScore looks: prefix, word start, anywhere; one span per term, overlaps merge. "" when no
// term sits in the name (keyword / typo-rescue rows stay plain).
function markMatch(name, tokens, color) {
  const s = String(name || ""), low = fold(s)   // the query terms are folded too ("scho" marks "Schö")
  if (low.length !== s.length) return ""   // a fold that alters the length (decomposed accents, rare case maps) would misplace the span
  const words = " " + low.replace(/[-_.]/g, " ")
  const esc = t => t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
  const spans = []
  for (const t of tokens || []) {
    if (!t) continue
    let at = words.indexOf(" " + t)   // the leading space: an index in `words` is the word's start in `low`
    if (at < 0) at = low.indexOf(t)
    if (at >= 0) spans.push([at, at + t.length])
  }
  if (spans.length === 0) return ""
  spans.sort((x, y) => x[0] - y[0])
  let out = "", pos = 0
  for (const [x, y] of spans) {
    const from = Math.max(x, pos)
    if (y <= from) continue
    out += esc(s.slice(pos, from)) + '<font color="' + color + '">' + esc(s.slice(from, y)) + "</font>"
    pos = y
  }
  return out + esc(s.slice(pos))
}

// At most one edit apart (a letter wrong, missing or extra): the launcher's typo rescue ("firfox" → Firefox; idea:
// end-4's levendist), tried only when nothing else matched a term of 4+ letters.
function oneEdit(a, b) {
  if (a === b) return true
  if (Math.abs(a.length - b.length) > 1) return false
  let i = 0, j = 0, edits = 0
  while (i < a.length && j < b.length) {
    if (a[i] === b[j]) { i++; j++; continue }
    if (++edits > 1) return false
    if (a.length > b.length) i++
    else if (a.length < b.length) j++
    else { i++; j++ }
  }
  return edits + (a.length - i) + (b.length - j) <= 1
}

function itemTint(item) {
  if (!item) return ""
  if (item.tint) return item.tint
  if (item.target && categoryTints[item.target]) return categoryTints[item.target]
  if (item.key && deckTints[item.key]) return deckTints[item.key]
  if (item.mode && deckTints[item.mode]) return deckTints[item.mode]
  if (item.special === "app") return ""
  if (item.category && categoryTints[item.category]) return categoryTints[item.category]
  return ""
}

// Actions list sections (`:`, LauncherWindow.groupActions), in this order; keys not listed are panes and pickers.
const actionGroupOrder = ["Capture", "Toggle", "Focus", "Window", "Session", "Panes"]
const actionGroups = {
  record: "Capture", "record-webcam": "Capture", "record-camera": "Capture", recorder: "Capture", ocr: "Capture", qr: "Capture",
  nightlight: "Toggle", airplane: "Toggle", "saver-start": "Toggle", "now-playing": "Toggle", "app-actions": "Toggle",
  timer: "Focus", dnd: "Focus", pop: "Window", scale: "Window", lock: "Session", reload: "Session", hypr: "Session"
}

function deckTint(key) {
  return deckTints[key] || ""
}

const localItems = [
  // System / Session (reached via System category)
  { title: "Lock Screen", icon: "󰌾", category: "System", keywords: "lock screen security", comment: "Lock the current session", command: ["asahi-lock"] },
  // asahi-idle sleep refuses while an external display is on (the DCP hang path) and says so.
  { title: "Suspend", icon: "󰒲", category: "System", keywords: "suspend sleep", comment: "Sleep until next wake (suspend; no hibernate on Asahi)", command: ["asahi-idle", "sleep"] },
  { title: "Logout", icon: "󰍃", category: "System", keywords: "logout exit session", comment: "Close every app, then end the session", exec: "$HOME/.dotfiles/asahi/bin/asahi-session logout", confirm: true },
  { title: "Restart", icon: "󰜉", category: "System", keywords: "restart reboot", comment: "Close every app, then reboot", exec: "$HOME/.dotfiles/asahi/bin/asahi-session reboot", confirm: true },
  { title: "Restart into macOS", icon: "󰀵", category: "System", keywords: "restart reboot macos bless boot", comment: "Boot macOS once (asahi-bless --next), then Linux again", exec: "$HOME/.dotfiles/asahi/bin/asahi-session reboot-macos", confirm: true },
  { title: "Shutdown", icon: "󰐥", category: "System", keywords: "shutdown poweroff", comment: "Close every app, then power off", exec: "$HOME/.dotfiles/asahi/bin/asahi-session poweroff", confirm: true },

]

// Lowercase without accents (idea: omarchy #22660): "deja" finds Déjà; ß / ø / ł stay as they are (asahi-zotero folds `#` itself).
function fold(s) {
  return String(s || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase()
}

function annotate(items) {
  const out = new Array(items.length)
  for (let i = 0; i < items.length; i++) {
    const it = items[i]
    out[i] = Object.assign({}, it, {
      _t: fold(it.title),
      _k: fold(it.keywords),
      _c: (it.category || "").toLowerCase()
    })
  }
  return out
}

function basename(p) {
  const s = p.lastIndexOf("/")
  return s >= 0 ? p.substring(s + 1) : p
}
function dirname(p) {
  const s = p.lastIndexOf("/")
  return s >= 0 ? p.substring(0, s) : ""
}
function tildify(p, homeDir) {
  if (!homeDir || !p) return p || ""
  return p === homeDir || p.indexOf(homeDir + "/") === 0 ? "~" + p.substring(homeDir.length) : p
}
function fileExt(path) {
  const name = basename(path)
  const dot = name.lastIndexOf(".")
  if (dot <= 0) return name.toLowerCase()
  return name.substring(dot + 1).toLowerCase()
}
// "today 15:27" · "yesterday 09:05" · "12 Oct" · "12 Oct 2024" (epoch seconds).
function fileWhen(sec, now) {
  const d = new Date(sec * 1000), n = new Date(now * 1000)
  const two = function (v) { return (v < 10 ? "0" : "") + v }
  const days = Math.round((new Date(n.getFullYear(), n.getMonth(), n.getDate()) - new Date(d.getFullYear(), d.getMonth(), d.getDate())) / 86400000)
  if (days === 0 || days === 1) return (days ? "yesterday " : "today ") + two(d.getHours()) + ":" + two(d.getMinutes())
  const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
  return d.getDate() + " " + months[d.getMonth()] + (d.getFullYear() === n.getFullYear() ? "" : " " + d.getFullYear())
}
// The file side card's facts. `text`: `stat -c '%s %Y'`, `file -b`, then the kind's own lines (PDF: pdfinfo's
// "Pages:", video / audio: ffprobe width, height, seconds, text: `wc -l`).
// → { kind: "MP4 video", bytes, mtime, extra: ["1280 × 720", "0:12"] }, or null while there is no answer.
function fileFacts(text, path) {
  const lines = String(text || "").trim().split("\n")
  const st = /^(\d+) (\d+)$/.exec(lines[0] || "")
  if (!st) return null
  const ext = fileExt(path), desc = lines[1] || "", rest = lines.slice(2)
  const media = videoExts.indexOf(ext) >= 0 ? "video" : audioExts.indexOf(ext) >= 0 ? "audio" : ""
  const image = imageExts.indexOf(ext) >= 0
  const extra = []
  const size = function (w, h) { extra.push(w + " × " + h) }
  if (image) {
    // The last "W x H" of `file -b`: a JPEG names its density ("72x72") first.
    const dims = desc.match(/\d+ ?x ?\d+/g)
    if (dims) size.apply(null, dims[dims.length - 1].split(/ ?x ?/))
  } else if (ext === "pdf") {
    const pages = /^Pages:\s+(\d+)/.exec(rest[0] || "")
    if (pages) extra.push(pages[1] + (pages[1] === "1" ? " page" : " pages"))
  } else if (media) {
    const nums = rest.map(Number).filter(function (v) { return isFinite(v) && v > 0 })
    if (media === "video" && nums.length >= 2) size(nums[0], nums[1])   // audio: that stream is the cover art
    const secs = nums.length === 2 ? 0 : Math.round(nums[nums.length - 1] || 0)   // two numbers = a size, no duration
    if (secs) extra.push((secs >= 3600 ? Math.floor(secs / 3600) + ":" + ("0" + Math.floor(secs / 60) % 60).slice(-2) : Math.floor(secs / 60))
      + ":" + ("0" + secs % 60).slice(-2))
  // `wc -l` is one number; ffprobe of a video in an extension not listed above prints width, height, length.
  } else if (rest.length === 1 && /^\d+$/.test(rest[0])) extra.push(rest[0] + (rest[0] === "1" ? " line" : " lines"))
  return {
    kind: ext === "pdf" ? "PDF" : image || media ? ext.toUpperCase() + " " + (media || "image") : desc.split(",")[0].substring(0, 34),
    bytes: Number(st[1]), mtime: Number(st[2]), extra: extra
  }
}
// "Open with": the file's content type (`gio info`) on the first line, then `gio mime <type>`.
// → { type, def, ids }: desktop ids without ".desktop", the default first, each once (the recommended list repeats the
// registered one). Only the ids are read, not gio's words (translated in another locale).
function parseOpenWith(text) {
  const lines = String(text || "").split("\n")
  const def = /:\s*(\S+)\.desktop$/.exec(lines[1] || "")
  const ids = def ? [def[1]] : []
  for (let i = 2; i < lines.length; i++) {
    const m = /^\s+(\S+)\.desktop$/.exec(lines[i])
    if (m && ids.indexOf(m[1]) < 0) ids.push(m[1])
  }
  return { type: (lines[0] || "").trim(), def: def ? def[1] : "", ids: ids }
}
// Acronym of a text: first letters of camelCase/word-split tokens.
// "Visual Studio Code" / "code-oss" -> "vsc" / "co", so "ff" hits Firefox.
function acronym(text) {
  const norm = String(text || "")
    .replace(/([a-z0-9])([A-Z])/g, "$1 $2")
    .replace(/[._:/\\-]+/g, " ")
    .toLowerCase()
  const parts = norm.split(/[^a-z0-9]+/)
  let out = ""
  for (let i = 0; i < parts.length; i++) {
    if (parts[i]) out += parts[i].charAt(0)
  }
  return out
}

function desktopKeywords(entry) {
  try {
    if (entry && entry.keywords && typeof entry.keywords.join === "function") return entry.keywords.join(" ")
  } catch (e) {}
  return ""
}

// `hyprctl binds` (text) → [{ combo, desc }] for the Keys panel. Descless binds are dropped (card-only
// submap keys); labels follow de(mac_nodeadkeys).
function bindCombo(b) {
  let key = String(b.key || "")
  // Lua binds may report "SUPER + <key>"; mods are carried in modmask.
  const plus = key.lastIndexOf(" + ")
  if (plus >= 0) key = key.slice(plus + 3)
  if (!key && b.keycode && b.keycode !== "0") key = "code:" + b.keycode
  if (!key || key.indexOf("switch:") === 0) return ""
  const mouseNames = {
    "mouse:272": "LeftClick", "mouse:273": "RightClick", "mouse:274": "MiddleClick",
    "mouse_down": "ScrollDown", "mouse_up": "ScrollUp"
  }
  if (mouseNames[key]) key = mouseNames[key]
  // Binds given as raw keycodes would otherwise read "code:12".
  // Labels follow de(mac_nodeadkeys): AD11 is "ü", AD12 is "+".
  const codeNames = {
    "code:12": "3", "code:13": "4", "code:14": "5",
    "code:34": "ü", "code:35": "+"
  }
  if (codeNames[key]) key = codeNames[key]
  // Media / brightness keysyms: "XF86AudioLowerVolume" → "LowerVolume", "XF86MonBrightnessUp" → "BrightnessUp".
  key = key.replace(/^XF86(Audio|Mon)?/, "")
  const mask = Number(b.modmask) || 0
  const parts = []
  if (mask & 64) parts.push("Super")
  if (mask & 4) parts.push("Ctrl")
  if (mask & 8) parts.push("Alt")
  if (mask & 1) parts.push("Shift")
  parts.push(key)
  return parts.join("+")
}

function parseHyprBinds(text) {
  const rows = []
  const seen = {}
  const lines = String(text || "").split("\n")
  let cur = null
  const flush = function() {
    if (!cur) return
    const desc = (cur.description || "").trim()
    const combo = bindCombo(cur)
    // Repeat variants (binde) duplicate their base bind; keep the first.
    const dedup = combo + "|" + desc
    if (desc && combo && !seen[dedup]) {
      seen[dedup] = true
      rows.push({ combo: combo, desc: desc })
    }
    cur = null
  }
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i]
    if (line.indexOf("bind") === 0) { flush(); cur = {}; continue }
    if (!cur) continue
    const m = line.match(/^\t([a-z]+): ?(.*)$/)
    if (m) cur[m[1]] = m[2]
  }
  flush()
  return rows
}

// Keys list families fold into one row (idea: end-4's cheatsheet): a desc on several combos ("Super+TAB/U/PgDn";
// Enter runs its first bind, as asahi_run_bind does), "Workspace 1"…"Workspace 10" on Super+1…0 ("Workspace 1–10")
// and descs that differ only in left / down / up / right ("Focus ←↓↑→" on "Super+H/J/K/L"). Those two are `info` rows
// (no one bind to run), like mouse binds; `keywords` keeps every member searchable ("workspace 7").
const dirArrows = { left: "←", down: "↓", up: "↑", right: "→" }
const dirOrder = Object.keys(dirArrows)   // H J K L
const dirWord = /\b(left|down|up|right)\b/
const keyShort = { Page_Down: "PgDn", Page_Up: "PgUp", ScrollDown: "Scroll↓", ScrollUp: "Scroll↑" }   // joined keycaps stay short
function splitCombo(combo) {
  const parts = combo.split(/\+(?=.)/), key = parts.pop()
  return { mods: parts.join("+"), key: dirArrows[key] || keyShort[key] || key }
}
// Alternatives grouped by modifiers: "Super+Shift+U/PgDn · Super+Ctrl+ScrollDown".
function joinCombos(combos) {
  const groups = []
  for (const c of combos) {
    const s = splitCombo(c), g = groups.find(x => x.mods === s.mods)
    if (g) g.keys.push(s.key)
    else groups.push({ mods: s.mods, keys: [s.key] })
  }
  return groups.map(g => (g.mods ? g.mods + "+" : "") + g.keys.join("/")).join(" · ")
}
function foldBinds(rows) {
  const fams = []
  for (const r of rows) {
    const s = splitCombo(r.combo), num = /^(.+) (\d+)$/.exec(r.desc), dir = dirWord.exec(r.desc)
    const kind = num && /^\d$/.test(s.key) ? "num" : dir ? "dir" : "alias"
    const stem = kind === "num" ? num[1] : kind === "dir" ? r.desc.replace(dirWord, "*") : r.desc
    const key = kind === "alias" ? stem : kind + "|" + s.mods + "|" + stem
    let f = fams.find(x => x.key === key)
    if (!f) fams.push(f = { key: key, kind: kind, stem: stem, rows: [] })
    f.rows.push({ combo: r.combo, desc: r.desc, n: num && num[2], dir: dir && dir[0] })
  }
  return fams.map(f => {
    const m = f.rows
    if (f.kind === "dir") m.sort((a, b) => dirOrder.indexOf(a.dir) - dirOrder.indexOf(b.dir))
    const first = m[0], last = m[m.length - 1]
    if (m.length === 1) return { combo: first.combo, desc: first.desc, info: /Click|Scroll/.test(first.combo) }
    const row = { combo: joinCombos(m.map(x => x.combo)), desc: f.stem, keywords: m.map(x => x.desc + " " + x.combo).join(" "), info: true }
    if (f.kind === "alias") row.info = /Click|Scroll/.test(first.combo)
    if (f.kind === "dir") row.desc = f.stem.replace("*", m.map(x => dirArrows[x.dir]).join(""))
    if (f.kind === "num") {
      row.combo = first.combo + "…" + splitCombo(last.combo).key
      row.desc = f.stem + " " + first.n + "–" + last.n
    }
    return row
  })
}
