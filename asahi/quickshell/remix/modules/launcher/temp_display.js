// Temperature grouping → one-number-per-row display model for the Quick pane.
// QML: import "temp_display.js" as TempDisplay
// Node: require("./temp_display.js")

var GROUP_NAME_MAP = {
  macsmc_hwmon: "SMC Sensors",
  tas2764: "Speaker Amps",
  macsmc_battery: "Battery",
  nvme: "NVMe SSD"
}

// The cards keep this order (other chips after them). By heat, chips a few tenths apart swapped places from poll to
// poll and every swap rebuilt the whole list.
var GROUP_ORDER = ["macsmc_hwmon", "tas2764", "macsmc_battery", "nvme"]
function groupRank(name) {
  const i = GROUP_ORDER.indexOf(name)
  return i < 0 ? GROUP_ORDER.length : i
}

// The average as a step (0 cool … 3 very hot), on the row colours' limits. Down again only 2 °C under a limit: right at
// one the headline would flip with every poll.
var HEAT_LIMITS = [45, 55, 70]
var HEAT_WORDS = ["Cool", "Warm", "Hot", "Very hot"]
function heatStep(value, prev) {
  let step = 0
  for (let i = 0; i < HEAT_LIMITS.length; i++) if (value >= HEAT_LIMITS[i]) step = i + 1
  return prev > step && value > HEAT_LIMITS[prev - 1] - 2 ? prev : step
}

function parseReading(line, unit) {
  const escaped = unit.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")
  const re = new RegExp("^\\s*(\\S+)\\s+(.+?)\\s+(-?\\d+(?:\\.\\d+)?) " + escaped + "\\s+(.+)$")
  const sm = String(line || "").match(re)
  if (!sm) return null
  return { name: sm[1], label: sm[2].trim(), value: Number(sm[3]), path: sm[4].trim() }
}

function parseTemperatures(out) {
  let sensors = []
  const power = []
  const fans = []
  let heatpipe = null
  let groupName = ""
  let groupPath = ""
  let groupKind = "temp"
  let last = null
  let summary = false
  // "Throttle: cpufreq-cpu0 0/5 cpufreq-cpu4 3/16": kernel cooling state per CPU cluster (0 = full clock).
  const throttle = []
  const lines = String(out || "").split("\n")
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i]
    // Trailing "Hottest:" / "Heatpipe:" blocks repeat a sensor on the next line.
    if (line.indexOf("Hottest:") === 0 || line.indexOf("Heatpipe:") === 0) { summary = true; continue }
    if (summary) continue
    if (line.indexOf("Throttle:") === 0) {
      const re = /(\S+) (\d+)\/(\d+)/g
      let m
      while ((m = re.exec(line.slice(9))) !== null) throttle.push({ type: m[1], cur: Number(m[2]), max: Number(m[3]) })
      continue
    }
    const gm = line.match(/^>>> (.+?) \((.+)\)$/)
    if (gm) {
      const rawName = gm[1]
      groupKind = / power$/.test(rawName) ? "power" : / fans$/.test(rawName) ? "fans" : "temp"
      groupName = rawName.replace(/ (power|fans)$/, "")
      groupPath = gm[2]
      last = null
      continue
    }
    if (groupKind === "power") {
      const rec = parseReading(line, "W")
      if (rec) {
        last = {
          group: groupName, groupPath: groupPath, name: rec.name, label: rec.label,
          displayLabel: rec.label, value: rec.value, unit: "W", path: rec.path, desc: ""
        }
        power.push(last)
        if (/heatpipe/i.test(rec.label)) heatpipe = last
        continue
      }
    }
    if (groupKind === "fans") {
      const rec = parseReading(line, "RPM")
      if (rec) {
        last = {
          group: groupName, groupPath: groupPath, name: rec.name, label: rec.label,
          displayLabel: rec.label, value: rec.value, unit: "RPM", path: rec.path,
          desc: "", min: NaN, max: NaN
        }
        fans.push(last)
        continue
      }
      const bounds = String(line).match(/^\s+(\d+)\s*[–-]\s*(\d+)\s*RPM/)
      if (bounds && last && last.unit === "RPM") {
        last.min = Number(bounds[1])
        last.max = Number(bounds[2])
        continue
      }
    }
    const sm = line.match(/^\s*(\S+)\s+(.+?)\s+(-?\d+(?:\.\d+)?)°C\s+(.+)$/)
    if (sm) {
      const keyName = groupName || sm[1]
      const keyPath = groupPath || sm[4].trim().replace(/\/temp[^/]+$/, "")
      last = {
        group: keyName,
        groupPath: keyPath,
        groupKey: keyName + "|" + keyPath,
        name: sm[1],
        label: sm[2].trim(),
        displayLabel: sm[2].trim(),
        value: Number(sm[3]),
        path: sm[4].trim(),
        desc: ""
      }
      sensors.push(last)
      continue
    }
    const dm = line.match(/^\s{4}(.+)$/)
    if (dm && last) last.desc = dm[1].trim()
  }

  // "Battery Hotspot" (SMC) and the battery driver read one sensor (≤ 0.1 °C apart in every sample): list and average it once.
  if (sensors.some(function (s) { return s.name === "macsmc_hwmon" && s.label === "Battery Hotspot" })) {
    sensors = sensors.filter(function (s) { return s.name !== "macsmc_battery" })
  }

  const groups = []
  for (let s = 0; s < sensors.length; s++) {
    const sensor = sensors[s]
    let g = null
    for (let gi = 0; gi < groups.length; gi++) {
      if (groups[gi].key === sensor.groupKey) {
        g = groups[gi]
        break
      }
    }
    if (!g) {
      g = { key: sensor.groupKey, name: sensor.group, path: sensor.groupPath, sensors: [], max: sensor.value }
      groups.push(g)
    }
    g.sensors.push(sensor)
    g.max = Math.max(g.max, sensor.value)
  }

  const sourceCounts = {}
  for (let gi = 0; gi < groups.length; gi++) {
    const n = groups[gi].name
    sourceCounts[n] = (sourceCounts[n] || 0) + 1
  }
  const sourceSeen = {}
  for (let gi = 0; gi < groups.length; gi++) {
    const g = groups[gi]
    const baseName = GROUP_NAME_MAP[g.name] || g.name
    sourceSeen[g.name] = (sourceSeen[g.name] || 0) + 1
    g.displayName = sourceCounts[g.name] > 1 ? (baseName + " " + sourceSeen[g.name]) : baseName
    const labelCounts = {}
    for (let si = 0; si < g.sensors.length; si++) {
      const lab = g.sensors[si].label
      labelCounts[lab] = (labelCounts[lab] || 0) + 1
    }
    const labelSeen = {}
    for (let si = 0; si < g.sensors.length; si++) {
      const s = g.sensors[si]
      labelSeen[s.label] = (labelSeen[s.label] || 0) + 1
      s.displayLabel = labelCounts[s.label] > 1 ? (s.label + " " + labelSeen[s.label]) : s.label
      s.groupDisplayName = g.displayName
    }
    let shared = null
    if (g.sensors.length > 0) {
      shared = g.sensors[0].desc || ""
      for (let si = 1; si < g.sensors.length; si++) {
        if ((g.sensors[si].desc || "") !== shared) {
          shared = null
          break
        }
      }
      if (shared === "") shared = null
    }
    g.sharedDesc = shared
    for (let si = 0; si < g.sensors.length; si++) g.sensors[si].sharedDesc = g.sharedDesc
  }
  groups.forEach(function (g, i) { g.at = i })   // the tie-break: V4's sort is not stable
  groups.sort(function (a, b) { return groupRank(a.name) - groupRank(b.name) || a.at - b.at })

  let hottest = null, coolest = null, sum = 0
  for (let s = 0; s < sensors.length; s++) {
    sum += sensors[s].value
    if (!hottest || sensors[s].value > hottest.value) hottest = sensors[s]
    if (!coolest || sensors[s].value < coolest.value) coolest = sensors[s]
  }
  const average = sensors.length ? sum / sensors.length : NaN
  return { sensors: sensors, groups: groups, hottest: hottest, coolest: coolest, average: average, power: power, fans: fans, heatpipe: heatpipe, throttle: throttle }
}

// hwmon globs list temp13_input before temp1_input: order rows by the input number instead.
function inputIndex(path) {
  const m = String(path || "").match(/(\d+)_input$/)
  return m ? Number(m[1]) : 0
}

// A family of sensors folds into one row (`members`: tap to list them): the SMC's "P0-cluster Tp00" … rows
// become "P0 cluster", and single-sensor groups of one chip (six tas2764 amps) become one "Speaker Amps" row.
function foldRow(title, members) {
  let max = members[0].value
  for (let i = 1; i < members.length; i++) max = Math.max(max, members[i].value)
  return { kind: "item", title: title, value: max, desc: "", path: "", sensors: [], members: members }
}

function tempDisplayRows(groups) {
  const rows = []
  const list = groups || []
  const chipCount = {}
  for (let gi = 0; gi < list.length; gi++) {
    if ((list[gi].sensors || []).length === 1) chipCount[list[gi].name] = (chipCount[list[gi].name] || 0) + 1
  }
  const chipRow = {}
  for (let gi = 0; gi < list.length; gi++) {
    const g = list[gi]
    const sensors = g.sensors || []
    if (sensors.length <= 1) {
      const s = sensors[0] || {}
      const item = { kind: "item", title: g.displayName || g.name || s.displayLabel || s.label || "", value: s.value,
        desc: s.desc || "", path: s.path || "", sensors: [] }
      if (sensors.length === 1 && chipCount[g.name] > 1) {
        const fold = chipRow[g.name]
        if (fold) {
          item.desc = ""
          fold.members.push(item)
          fold.value = Math.max(fold.value, item.value)
          continue
        }
        chipRow[g.name] = foldRow(GROUP_NAME_MAP[g.name] || g.name, [item])
        rows.push(chipRow[g.name])
        continue
      }
      rows.push(item)
      continue
    }
    const children = []
    const families = {}
    const ordered = sensors.slice().sort(function (a, b) { return inputIndex(a.path) - inputIndex(b.path) })
    for (let si = 0; si < ordered.length; si++) {
      const s = ordered[si]
      const child = { kind: "item", title: s.displayLabel || s.label || "", value: s.value,
        desc: (si === 0 || !s.sharedDesc) ? (s.desc || "") : "", path: s.path || "" }
      const fm = child.title.match(/^(\S+)-cluster\s+(.+)$/)
      if (!fm) {
        children.push(child)
        continue
      }
      child.title = fm[2]
      if (families[fm[1]]) {
        families[fm[1]].members.push(child)
        families[fm[1]].value = Math.max(families[fm[1]].value, child.value)
        continue
      }
      families[fm[1]] = foldRow(fm[1] + " cluster", [child])
      children.push(families[fm[1]])
    }
    rows.push({
      kind: "group",
      title: g.displayName || g.name || "",
      value: null,
      desc: "",
      sensors: children
    })
  }
  // Amps numbered by sensor path: #1 stays one amp, the fold its key.
  for (const k in chipRow) {
    chipRow[k].members.sort((a, b) => a.path < b.path ? -1 : 1)
    chipRow[k].members.forEach((m, i) => { m.title = "#" + (i + 1) })
  }
  return rows
}

function rowKey(row) {
  return String((row && (row.path || row.title)) || "")
}

function structureKey(rows) {
  const parts = []
  const list = rows || []
  for (let i = 0; i < list.length; i++) {
    const r = list[i]
    parts.push(r.kind || "", r.title || "", rowKey(r))
    const kids = (r.sensors || []).concat(r.members || [])
    for (let j = 0; j < kids.length; j++) {
      parts.push(rowKey(kids[j]), kids[j].title || "")
      const grand = kids[j].members || []
      for (let k = 0; k < grand.length; k++) parts.push(rowKey(grand[k]))
    }
  }
  // ASCII delimiter: QML's JS import treats a NUL join as a non-function, and
  // TempPane then never applies the parse (hero stuck on "No sensors parsed").
  return parts.join("|")
}

function valuesMap(rows) {
  const m = {}
  const add = function (list) {
    for (let i = 0; i < (list || []).length; i++) {
      const r = list[i]
      if (r.value !== null && r.value !== undefined) m[rowKey(r)] = r.value
      add(r.sensors)
      add(r.members)
    }
  }
  add(rows)
  return m
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    parseTemperatures: parseTemperatures,
    tempDisplayRows: tempDisplayRows,
    rowKey: rowKey,
    structureKey: structureKey,
    valuesMap: valuesMap,
    heatStep: heatStep,
    HEAT_WORDS: HEAT_WORDS,
    GROUP_NAME_MAP: GROUP_NAME_MAP
  }
}
