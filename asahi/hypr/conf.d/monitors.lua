-- Notch panel is 3024x1964 (1890 was the pre-notch crop). 1.5 is not a
-- legal 1/120 scale on 1964; Hyprland snaps it to 4/3.
hl.monitor {
  output = "eDP-1",
  mode = "3024x1964@120.000",
  position = "0x0",
  scale = 2.0,
  -- ProMotion: dormant until Aurora's kernel marks the j414s panel vrr_capable (2026-11: only J616s).
  vrr = 1,
  -- The panel is Display P3 (EDID primaries R .680/.320, G .265/.690) and DCP sends values as the panel's native
  -- gamut with no Colorspace to say sRGB: sRGB content showed oversaturated. Map through the EDID like the LG
  -- (omarchy wide-gamut.lua). Partial hl.monitor evals keep it; screenshots are taken before it (unchanged); power
  -- showed no consistent difference (2026-11-21, noise ±2 W).
  cm = "edid",
}

-- Known panels are desc:-keyed, so HDMI-A-1 and a USB-C DP-* share
-- geometry. asahi-hdmi reapplies the matching block after its settle
-- (and on sync if identity drifted). desc: is a prefix match:
-- make + model, no serial.
--
-- LG UltraFine: left of the laptop, 4K @ 1.875 (logical 2048x1152).
-- x must be -2048, not -2560 (that was 3840/1.5 and left a 512px cursor gap).
hl.monitor {
  output = "desc:LG Electronics LG ULTRAFINE",
  mode = "3840x2160@60.000",
  position = "-2048x-360",
  scale = 1.875,
  -- Wide gamut: Asahi never signals sRGB, so map through the EDID primaries (omarchy wide-gamut.lua).
  cm = "edid",
  -- edid = BT.2020 Colorspace; kernel 7.3.0-47+ refuses that at 8 bpc (EINVAL, retried every frame: lag).
  bitdepth = 10,
}

-- Dell P2723DE: left of the laptop, bottoms aligned, 1440p @ 1.25
-- (logical 2048x1152). eDP-1 at scale 2 is 982 tall, so y = -170.
-- asahi-hdmi recomputes y from the session eDP scale (4/3 → y = 321).
hl.monitor {
  output = "desc:Dell Inc. DELL P2723DE",
  mode = "2560x1440@59.95100",
  position = "-2048x-170",
  scale = 1.25,
}

-- Last named rule per external (reverse scan returns the first hit). Hyprland never
-- modesets them itself: asahi-hdmi enables after a settle (HDMI on the udev tick
-- froze DCP). That eval must set disabled = false or this rule stays. Aurora's DT
-- gives each USB-C port its own DP-n (DP-1..3; DP-4..6 = a dock's second stream).
local gated = { "HDMI-A-1", "DP-1", "DP-2", "DP-3", "DP-4", "DP-5", "DP-6" }
for _, n in ipairs(gated) do
  hl.monitor { output = n, disabled = true }
end

hl.monitor {
  output = "",
  mode = "preferred",
  position = "auto",
  scale = 1.5,
}

-- Workspaces 1-5 follow the external that is actually up, 6-10 stay on eDP-1. A static
-- HDMI-A-1 name misses USB-C (DP-n). Retarget on add, remove, and reload.

-- Lid: asahi-clamshell disables eDP-1 while an external is enabled (clamshell,
-- persisted for the session). Without an external it is a no-op — logind
-- suspends; do not DPMS-blank here (races s2idle, hangs DCP). Only when a block
-- inhibitor stops that suspend does close blank + lock itself. Apple Silicon names
-- this switch "Apple SMC power/lid events", not "Lid Switch".
-- locked = true so the bind still fires on the lock screen; submap_universal so the writing-tools
-- submap (catchall) cannot swallow it.
local clamshell = dotfilesDir .. "/asahi/bin/asahi-clamshell"
local lid_opts = { locked = true, submap_universal = true }
hl.bind("switch:on:Apple SMC power/lid events", hl.dsp.exec_cmd(clamshell .. " close"), lid_opts)
hl.bind("switch:off:Apple SMC power/lid events", hl.dsp.exec_cmd(clamshell .. " open"), lid_opts)

local hdmi = dotfilesDir .. "/asahi/bin/asahi-hdmi"
local scale = dotfilesDir .. "/asahi/bin/asahi-monitor-scale"

-- monitor.added/removed hand an HL.Monitor *userdata*, not a table.
local function monitor_name(m)
  if type(m) == "string" then
    return m
  end
  if type(m) == "table" or type(m) == "userdata" then
    return type(m.name) == "string" and m.name or ""
  end
  return ""
end

-- An unknown name must be a no-op: `asahi-hdmi <action>` without an argument
-- defaults to HDMI-A-1, so disabling eDP-1 used to switch off the external.
local function hdmi_cmd(action, m)
  local n = monitor_name(m)
  for _, g in ipairs(gated) do
    if n == g then
      hl.exec_cmd(hdmi .. " " .. action .. " " .. n)
    end
  end
end

-- 0.57 fires no monitor.added for an output its last rule disables (onConnect returns first), so an
-- HDMI-A-1 / DP-1 plug shows up only as monitor.layout_changed. Start asahi-hdmi's settle on the
-- connector's disconnected -> connected edge: one turned off in the Monitors pane keeps its cable in
-- and stays off. monitor.removed samples too (an unplug while disabled).
local plugged = {}
-- Connector status; nil when this DT has no such connector.
local function drm_status(n)
  for card = 0, 3 do
    local f = io.open("/sys/class/drm/card" .. card .. "-" .. n .. "/status", "r")
    if f then
      local s = f:read "l"
      f:close()
      return s
    end
  end
end
local function gated_plugs()
  for _, n in ipairs(gated) do
    local up = drm_status(n) == "connected"
    if up and not plugged[n] then
      hl.exec_cmd(hdmi .. " added " .. n)
    end
    plugged[n] = up
  end
end

-- prefer is the output that just appeared. A name not yet in the layout
-- (HDMI still disabled) is remembered so the next switch creates 1-5 there.
local function external_target(prefer)
  local monitors = hl.get_monitors()
  local function listed(name)
    if type(monitors) ~= "table" or name == "" then
      return false
    end
    for _, m in ipairs(monitors) do
      if monitor_name(m) == name then
        return true
      end
    end
    return false
  end

  -- FALLBACK is Hyprland's placeholder once no real output is left: never an external.
  local want = monitor_name(prefer)
  if want == "eDP-1" or want == "FALLBACK" then
    want = ""
  end
  if listed(want) then
    return want, true
  end
  if type(monitors) == "table" then
    for _, m in ipairs(monitors) do
      local n = monitor_name(m)
      if n ~= "" and n ~= "eDP-1" and n ~= "FALLBACK" then
        return n, true
      end
    end
  end
  if want ~= "" then
    return want, false
  end
  return "", false
end

local function pin_external_workspaces(prefer)
  local n, live = external_target(prefer)
  if n == "" then
    return
  end
  -- eDP-1 is off in clamshell: leave 6-10 where they are.
  local edp = hl.get_monitor "eDP-1" ~= nil
  for i = 1, 10 do
    local id = tostring(i)
    local target = i <= 5 and n or (edp and "eDP-1" or nil)
    if target then
      local first = i == 1 or i == 6
      hl.workspace_rule { workspace = id, monitor = target, default = first, persistent = first }
      if live then
        local ws = hl.get_workspace(id)
        if ws and monitor_name(ws.monitor) ~= target then
          hl.dispatch(hl.dsp.workspace.move { workspace = id, monitor = target })
        end
      end
    end
  end
  -- Off an empty stray workspace (a fresh external gets 11) onto 1 / 6; set_workspace needs them to exist.
  if live then
    for name, first in pairs { [n] = 1, ["eDP-1"] = 6 } do
      local m = hl.get_monitor(name)
      local ws = m and m.active_workspace
      if ws and ws.id ~= first and ws.windows == 0 and hl.get_workspace(tostring(first)) then
        m:set_workspace { workspace = first }
      end
    end
  end
end

hl.on("monitor.added", pin_external_workspaces)
hl.on("monitor.layout_changed", gated_plugs)
hl.on("monitor.removed", function(m)
  hdmi_cmd("removed", m)
  gated_plugs()
  -- External gone while in clamshell: bring eDP-1 back, never zero outputs.
  hl.exec_cmd(clamshell .. " apply")
  pin_external_workspaces()
end)
-- A reload re-applies the static rules above; restore the session overrides.
hl.on("config.reloaded", function()
  -- `update` checks a new Hyprland with --verify-config, which fires this too: no output changes from a check.
  if os.getenv "ASAHI_VERIFY" then return end
  for _, n in ipairs(gated) do
    if drm_status(n) then
      hl.exec_cmd(hdmi .. " sync " .. n)
    end
  end
  hl.exec_cmd(scale .. " apply")
  hl.exec_cmd(clamshell .. " apply")
  pin_external_workspaces()
  -- The low-battery saver's blur / animation overrides (no-op while it is off).
  hl.exec_cmd(dotfilesDir .. "/asahi/bin/asahi-compositor-saver reload")
end)
