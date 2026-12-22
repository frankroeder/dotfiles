local mod = mainMod
local scripts = dotfilesDir .. "/asahi/bin"

-- Described binds by desc, for the launcher's Keyboard Shortcuts list: Enter there runs one through
-- `hyprctl eval 'asahi_run_bind("Color picker")'` (idea: omarchy's keybindings menu dispatches the picked bind).
-- The first bind of a desc wins: the launcher shows a desc's binds as one row (Data.foldBinds) and runs that one.
asahi_binds = {}
asahi_raw_bind = asahi_raw_bind or hl.bind
hl.bind = function(keys, dsp, opts)
  local d = opts and opts.desc
  if d and asahi_binds[d] == nil then asahi_binds[d] = dsp end
  return asahi_raw_bind(keys, dsp, opts)
end
function asahi_run_bind(desc)
  local d = asahi_binds[desc]
  if type(d) == "function" then d() elseif d then hl.dispatch(d) end   -- some binds are Lua functions, not dispatchers
end

local function quick(key)
  return "qs -c remix ipc --any-display call launcher quick " .. key
end

local function focused_ghostty()
  local w = hl.get_active_window()
  if w and w.class == "com.mitchellh.ghostty" then return w end
end

-- Apps and windows
-- On a focused Ghostty, Super+T is its own new-window key (ctrl+shift+n): the window inherits the
-- cwd (window-inherit-working-directory). Anywhere else a fresh terminal.
hl.bind(mod .. " + T", function()
  local w = focused_ghostty()
  if w then
    hl.dispatch(hl.dsp.send_shortcut { mods = "CTRL + SHIFT", key = "N", window = "address:" .. w.address })
  else
    hl.dispatch(hl.dsp.exec_cmd(launch(terminal)))
  end
end, { desc = "Terminal (new window in the focused terminal's directory)" })
-- Thunar in the focused terminal's folder (Ghostty's prompt title), else at home.
hl.bind(mod .. " + Z", hl.dsp.exec_cmd(scripts .. "/asahi-files-here"), { desc = "Filemanager" })
hl.bind(mod .. " + SPACE", hl.dsp.global "quickshell:launcher-toggle", { desc = "Launcher" })
hl.bind(mod .. " + ALT + SPACE", hl.dsp.exec_cmd "qs -c remix ipc --any-display call launcher apps", { desc = "All apps (Launchpad grid)" })
hl.bind(
  mod .. " + SHIFT + W",
  hl.dsp.exec_cmd "qs -c remix ipc --any-display call wallpaper toggle",
  { desc = "Wallpaper picker" }
)
hl.bind(
  mod .. " + B",
  hl.dsp.exec_cmd "qs -c remix ipc --any-display call wallpaper next",
  { desc = "Next wallpaper" }
)
-- Writing tools on the selection (copied with Ctrl+C; primary in terminals): proofread / rewrite / concise.
hl.bind(mod .. " + SHIFT + E", hl.dsp.global "quickshell:writing-tools", { desc = "Writing tools" })
-- Look Up (macOS-style) on the same selection: short definition + translation, links out.
hl.bind(mod .. " + SHIFT + D", hl.dsp.global "quickshell:lookup", { desc = "Look up selection" })
-- The card never takes keyboard focus (QtQuick fields drop their selection on focus loss), so
-- its keys live in this submap; Quickshell enters it on open and resets it on close. No desc:
-- card-only keys stay out of the Keybindings panel. Escape also resets here, in case qs died.
hl.define_submap("writing", function()
  local keys = { ["1"] = "1", ["2"] = "2", ["3"] = "3", Up = "up", Down = "down", Return = "enter", R = "retry",
    ["CONTROL + C"] = "copy", W = "wiki", D = "dict", T = "dictcc", K = "kagi" }
  for k, name in pairs(keys) do
    hl.bind(k, hl.dsp.global("quickshell:writing-" .. name))
  end
  hl.bind(mod .. " + SHIFT + E", hl.dsp.global "quickshell:writing-tools")
  hl.bind(mod .. " + SHIFT + D", hl.dsp.global "quickshell:lookup")
  hl.bind("Escape", function()
    hl.dispatch(hl.dsp.global "quickshell:writing-escape")
    hl.dispatch(hl.dsp.submap "reset")
  end)
  -- Any other key is swallowed: it would otherwise type over the source selection. Left click passes
  -- (the catchall ate every click on the card: pills, click outside; the wheel was never caught).
  hl.bind("mouse:272", function() end, { non_consuming = true })
  hl.bind("catchall", function() end)
end)
-- Hyprland binds bypass layer keyboard focus: while a Quickshell overlay is up
-- (launcher, quick panes, wallpaper, pkgman, polkit) Super+Q is inert — only Esc closes it.
local overlays = { ["quickshell-launcher"] = true, ["quickshell-wallpaper"] = true, ["quickshell-pkgman"] = true, ["quickshell-polkit"] = true }
local function unless_overlay(dsp)
  return function()
    for _, l in ipairs(hl.get_layers()) do
      if overlays[l.namespace] and l.mapped then return end
    end
    hl.dispatch(dsp())
  end
end
hl.bind(mod .. " + Q", unless_overlay(hl.dsp.window.close), { desc = "Close window" })
hl.bind(mod .. " + SHIFT + Q", unless_overlay(hl.dsp.window.kill), { desc = "Kill process" })
hl.bind(mod .. " + F", hl.dsp.window.fullscreen { mode = "maximized" }, { desc = "Toggle maximized" })
hl.bind(mod .. " + SHIFT + F", hl.dsp.window.fullscreen(), { desc = "Toggle fullscreen" })
hl.bind(mod .. " + P", hl.dsp.window.pseudo(), { desc = "Toggle pseudo" })
hl.bind(mod .. " + R", hl.dsp.layout "togglesplit", { desc = "Toggle split" })
hl.bind(mod .. " + SHIFT + P", hl.dsp.exec_cmd(scripts .. "/asahi-window-gesture pin"), { desc = "Toggle pin window (always on top)" })
-- One window fully opaque, e.g. a video or photo in Firefox under inactive_opacity 0.9 (idea: omarchy).
hl.bind(mod .. " + BackSpace", hl.dsp.window.set_prop({ prop = "opaque", value = "toggle" }), { desc = "Toggle window opaque" })
hl.bind(mod .. " + W", hl.dsp.group.toggle(), { desc = "Toggle group" })
hl.bind(mod .. " + ALT + W", hl.dsp.window.move { out_of_group = true }, { desc = "Move window out of group" })
hl.bind(mod .. " + ALT + SHIFT + W", hl.dsp.group.lock(), { desc = "Lock active group" })
hl.bind(mod .. " + ALT + TAB", hl.dsp.group.next(), { desc = "Next window in group" })
hl.bind(mod .. " + ALT + SHIFT + TAB", hl.dsp.group.prev(), { desc = "Previous window in group" })
hl.bind(mod .. " + O", hl.dsp.exec_cmd(scripts .. "/asahi-window-pop"), { desc = "Pop window (float + center + pin)" })
-- Variants of fullscreen / move (omarchy): the app goes fullscreen inside its tile (a video fills it,
-- the layout stays), and Super+Alt+arrows join the neighbouring group.
hl.bind(mod .. " + ALT + F", function()
  local w = hl.get_active_window()
  if w then hl.dispatch(hl.dsp.window.fullscreen_state { internal = 0, client = w.fullscreen_client == 2 and 0 or 2 }) end
end, { desc = "Fullscreen inside the tile" })
for key, dir in pairs { left = "l", right = "r", up = "u", down = "d" } do
  hl.bind(mod .. " + ALT + " .. key, hl.dsp.window.move { into_group = dir }, { desc = "Move into group " .. key })
end
-- Alt+Tab cycles the windows on this workspace (Super+Tab is the workspace).
hl.bind("ALT + TAB", function()
  hl.dispatch(hl.dsp.window.cycle_next())
  hl.dispatch(hl.dsp.window.bring_to_top())
end, { desc = "Next window" })
hl.bind("ALT + SHIFT + TAB", function()
  hl.dispatch(hl.dsp.window.cycle_next { next = false })
  hl.dispatch(hl.dsp.window.bring_to_top())
end, { desc = "Previous window" })
hl.bind(mod .. " + ALT + P", hl.dsp.exec_cmd(scripts .. "/asahi-window-gesture pip"), { desc = "Toggle picture-in-picture" })
hl.bind(
  mod .. " + ALT + Return",
  hl.dsp.send_shortcut {
    mods = "SUPER + ALT",
    key = "Return",
    window = "class:^(com\\.mitchellh\\.ghostty)$",
  },
  { desc = "Quick terminal" }
)

-- Universal clipboard (omarchy 4.5): macOS muscle memory everywhere. Explicit mods, no window
-- target: reaches layer surfaces too (a wtype chord would merge the held Super). Down/up split:
-- send_shortcut sometimes leaves synthetic state stuck. No Super+C: Center owns it (needs sign-off).
local function send_shortcut_once(mods, key)
  return function()
    hl.dispatch(hl.dsp.send_key_state { mods = mods, key = key, state = "down" })
    hl.timer(function()
      hl.dispatch(hl.dsp.send_key_state { mods = mods, key = key, state = "up" })
    end, { timeout = 50, type = "oneshot" })
  end
end
hl.bind(mod .. " + A", send_shortcut_once("CTRL", "A"), { desc = "Select all" })
hl.bind(mod .. " + V", function()
  if focused_ghostty() then send_shortcut_once("CTRL SHIFT", "V")()
  else send_shortcut_once("CTRL", "V")() end
end, { desc = "Paste (terminal-aware)" })
hl.bind(mod .. " + X", send_shortcut_once("CTRL", "X"), { desc = "Cut" })

-- Floating
hl.bind(mod .. " + SHIFT + T", hl.dsp.exec_cmd(scripts .. "/asahi-window-gesture float"), { desc = "Toggle floating" })
hl.bind(mod .. " + C", hl.dsp.window.center(), { desc = "Center floating window" })

-- Resize: the Super+ALT variant of the Super+HJKL focus grammar. Tiled, this
-- pushes the shared border in that direction, so it grows the left/top window
-- and shrinks the right/bottom one — the direction is the constant, not "grow".
hl.bind(mod .. " + ALT + H", hl.dsp.window.resize { x = -100, y = 0, relative = true }, { repeating = true, desc = "Resize edge left" })
hl.bind(mod .. " + ALT + L", hl.dsp.window.resize { x = 100, y = 0, relative = true }, { repeating = true, desc = "Resize edge right" })
hl.bind(mod .. " + ALT + K", hl.dsp.window.resize { x = 0, y = -100, relative = true }, { repeating = true, desc = "Resize edge up" })
hl.bind(mod .. " + ALT + J", hl.dsp.window.resize { x = 0, y = 100, relative = true }, { repeating = true, desc = "Resize edge down" })

-- System panels and toggles: omarchy's Super+Ctrl+<letter> family.
hl.bind(mod .. " + CONTROL + A", hl.dsp.exec_cmd(quick "media"), { desc = "Audio" })
hl.bind(mod .. " + CONTROL + B", hl.dsp.exec_cmd(quick "bluetooth"), { desc = "Bluetooth" })
hl.bind(mod .. " + CONTROL + D", hl.dsp.exec_cmd(quick "monitors"), { desc = "Display" })
hl.bind(mod .. " + CONTROL + W", hl.dsp.exec_cmd(quick "network"), { desc = "Network" })
hl.bind(mod .. " + CONTROL + P", hl.dsp.exec_cmd(quick "battery"), { desc = "Power" })
hl.bind(mod .. " + CONTROL + S", hl.dsp.exec_cmd(quick "screenshots"), { desc = "Screenshot gallery" })
hl.bind(mod .. " + CONTROL + V", hl.dsp.exec_cmd(quick "clipboard"), { desc = "Clipboard history" })
hl.bind(mod .. " + CONTROL + R", hl.dsp.exec_cmd(quick "backup"), { desc = "Backup / restore" })
hl.bind(mod .. " + CONTROL + H", hl.dsp.exec_cmd(quick "hardware"), { desc = "Hardware" })
hl.bind(mod .. " + CONTROL + T", hl.dsp.exec_cmd(scripts .. "/asahi-sysmon"), { desc = "Activity monitor" })
hl.bind(mod .. " + CONTROL + I", hl.dsp.exec_cmd(scripts .. "/asahi-stay-awake toggle"), { desc = "Stay awake" })
-- Night light is menu-only (omarchy 4.5): Launcher > Actions > Night light toggle. No bind: N stays free for windows.
hl.bind(
  mod .. " + CONTROL + E",
  hl.dsp.exec_cmd "qs -c remix ipc --any-display call launcher openCategory Emoji",
  { desc = "Emoji picker" }
)
hl.bind(mod .. " + CONTROL + C", hl.dsp.global "quickshell:calendar-toggle", { desc = "Calendar" })
hl.bind(mod .. " + CONTROL + M", hl.dsp.global "quickshell:media-panel", { desc = "Media panel" })
hl.bind(mod .. " + CONTROL + plus", hl.dsp.exec_cmd(scripts .. "/asahi-monitor-scale up"), { desc = "Display scale up" })
hl.bind(mod .. " + CONTROL + minus", hl.dsp.exec_cmd(scripts .. "/asahi-monitor-scale down"), { desc = "Display scale down" })

-- Cursor magnifier, not the display scale above.
hl.bind(mod .. " + CONTROL + Z", function()
  hl.config { cursor = { zoom_factor = hl.get_config "cursor.zoom_factor" + 1 } }
end, { desc = "Zoom in" })
hl.bind(mod .. " + CONTROL + SHIFT + Z", function()
  hl.config { cursor = { zoom_factor = math.max(1, hl.get_config "cursor.zoom_factor" - 1) } }
end, { desc = "Zoom out" })
hl.bind(mod .. " + CONTROL + ALT + Z", function()
  hl.config { cursor = { zoom_factor = 1 } }
end, { desc = "Zoom reset" })

-- Session and screenshots
-- submap_universal: the writing-tools submap's catchall must not swallow lock / media / lid.
-- `locked`: on Hyprland's lockdead screen (the lock gone, asahi-lock out of retries) the same key starts a
-- new lock that retakes the session, instead of a TTY. While locked asahi-lock exits at once (flock/pidof).
-- dont_inhibit: also while an app inhibits shortcuts (Chromium keyboard lock, a VM / remote viewer; idea: Ryoku).
hl.bind(mod .. " + Escape", hl.dsp.exec_cmd(scripts .. "/asahi-lock"),
  { locked = true, submap_universal = true, dont_inhibit = true, desc = "Lock" })
hl.bind(
  mod .. " + SHIFT + Escape",
  hl.dsp.exec_cmd "qs -c remix ipc --any-display call launcher openCategory System",
  { desc = "System menu" }
)
-- Suspend only (no disk hibernation); asahi-idle sleep refuses with an external display on (DCP hang
-- path). before_sleep_cmd locks.
hl.bind(mod .. " + CONTROL + ALT + S", hl.dsp.exec_cmd(scripts .. "/asahi-idle sleep"), { desc = "Suspend" })

-- Mac capture row: Super+F10/F11/F12.
hl.bind(mod .. " + F10", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-screenshot windows"), { desc = "Screenshot window" })
hl.bind(mod .. " + F11", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-screenshot smart"), { desc = "Screenshot smart" })
hl.bind(mod .. " + F12", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-screenshot fullscreen"), { desc = "Screenshot display" })
-- Ctrl+Shift = clipboard only, nothing written to ~/screenshots.
hl.bind(mod .. " + CONTROL + SHIFT + F10", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-screenshot windows --clip"), { desc = "Screenshot window to clipboard" })
hl.bind(mod .. " + CONTROL + SHIFT + F11", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-screenshot smart --clip"), { desc = "Screenshot smart to clipboard" })
hl.bind(mod .. " + CONTROL + SHIFT + F12", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-screenshot fullscreen --clip"), { desc = "Screenshot display to clipboard" })
hl.bind(mod .. " + SHIFT + F11", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-ocr"), { desc = "OCR region" })
hl.bind(mod .. " + CONTROL + F11", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-qr"), { desc = "QR region" })
hl.bind(mod .. " + SHIFT + F12", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-colorpick"), { desc = "Color picker" })
hl.bind(mod .. " + ALT + F11", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-record region"), { desc = "Record region (toggle)" })
hl.bind(mod .. " + ALT + F12", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-record fullscreen"), { desc = "Record focused display (toggle)" })
hl.bind(mod .. " + ALT + R", hl.dsp.global "quickshell:recorder-panel", { desc = "Recorder panel" })
hl.bind(mod .. " + ALT + SHIFT + F12", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-record webcam"), { desc = "Record display with webcam" })
hl.bind(mod .. " + ALT + F10", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-record camera"), { desc = "Record camera only (toggle)" })
hl.bind(mod .. " + ALT + code:34", hl.dsp.exec_cmd(scripts .. "/asahi-webcam resize smaller"), { desc = "Webcam overlay smaller" })
hl.bind(mod .. " + ALT + code:35", hl.dsp.exec_cmd(scripts .. "/asahi-webcam resize larger"), { desc = "Webcam overlay larger" })
hl.bind(mod .. " + XF86AudioMute", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-screenshot windows"), { desc = "Screenshot window (top row)" })
hl.bind(mod .. " + XF86AudioLowerVolume", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-screenshot smart"), { desc = "Screenshot smart (top row)" })
hl.bind(mod .. " + XF86AudioRaiseVolume", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-screenshot fullscreen"), { desc = "Screenshot display (top row)" })
hl.bind(mod .. " + CONTROL + SHIFT + XF86AudioMute", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-screenshot windows --clip"), { desc = "Screenshot window to clipboard (top row)" })
hl.bind(mod .. " + CONTROL + SHIFT + XF86AudioLowerVolume", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-screenshot smart --clip"), { desc = "Screenshot smart to clipboard (top row)" })
hl.bind(mod .. " + CONTROL + SHIFT + XF86AudioRaiseVolume", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-screenshot fullscreen --clip"), { desc = "Screenshot display to clipboard (top row)" })
hl.bind(mod .. " + SHIFT + XF86AudioRaiseVolume", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-colorpick"), { desc = "Color picker (top row)" })
hl.bind(mod .. " + ALT + XF86AudioLowerVolume", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-record region"), { desc = "Record region (top row)" })
hl.bind(mod .. " + ALT + XF86AudioRaiseVolume", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-record fullscreen"), { desc = "Record display (top row)" })
hl.bind(mod .. " + ALT + SHIFT + XF86AudioRaiseVolume", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-record webcam"), { desc = "Record display with webcam (top row)" })
hl.bind(mod .. " + ALT + XF86AudioMute", hl.dsp.exec_cmd(scripts .. "/asahi-cmd-record camera"), { desc = "Record camera only (top row)" })

-- Notifications: the whole family lives on comma.
hl.bind(
  mod .. " + comma",
  hl.dsp.exec_cmd "qs -c remix ipc --any-display call notifications act",
  { desc = "Act on newest notification" }
)
hl.bind(
  mod .. " + ALT + comma",
  hl.dsp.exec_cmd "qs -c remix ipc --any-display call notifications dismissOne",
  { desc = "Dismiss last notification" }
)
hl.bind(
  mod .. " + SHIFT + comma",
  hl.dsp.exec_cmd "qs -c remix ipc --any-display call notifications dismissAll",
  { desc = "Dismiss all notifications" }
)
hl.bind(
  mod .. " + CONTROL + comma",
  hl.dsp.global "quickshell:notifications-dnd",
  { desc = "Toggle notification DND" }
)
hl.bind(
  mod .. " + CONTROL + ALT + comma",
  hl.dsp.exec_cmd "qs -c remix ipc --any-display call notifications toggleHistory",
  { desc = "Notification history" }
)
-- Reloads
hl.bind(
  mod .. " + CONTROL + ALT + R",
  hl.dsp.exec_cmd(scripts .. "/asahi-reload-hyprland"),
  { desc = "Reload Hyprland" }
)
hl.bind(
  mod .. " + CONTROL + ALT + W",
  hl.dsp.exec_cmd(scripts .. "/asahi-restart-quickshell"),
  { desc = "Restart Quickshell" }
)
hl.bind(
  mod .. " + CONTROL + ALT + P",
  -- hyprpaper restarts on the current wallpaper (lock-wallpaper link): sync re-cuts it while spanning.
  hl.dsp.exec_cmd(scripts .. "/asahi-restart-app hyprpaper; sleep 2; " .. scripts .. "/asahi-wallpaper-span sync"),
  { desc = "Restart hyprpaper" }
)
hl.bind(
  mod .. " + CONTROL + ALT + I",
  hl.dsp.exec_cmd(scripts .. "/asahi-restart-app hypridle"),
  { desc = "Restart hypridle" }
)

-- Focus
hl.bind(mod .. " + H", hl.dsp.focus { direction = "l" }, { desc = "Focus left" })
hl.bind(mod .. " + L", hl.dsp.focus { direction = "r" }, { desc = "Focus right" })
hl.bind(mod .. " + K", hl.dsp.focus { direction = "u" }, { desc = "Focus up" })
-- Held past the key-repeat delay: the keybinding overview (omarchy's Super+K, "whenever you blank on a binding"; his
-- pick 2026-11-09, the only overview bind); a tap stays focus up (HJKL).
hl.bind(mod .. " + K", hl.dsp.exec_cmd "qs -c remix ipc --any-display call launcher openCategory Keys", { long_press = true, desc = "Keybindings (hold)" })
hl.bind(mod .. " + J", hl.dsp.focus { direction = "d" }, { desc = "Focus down" })

-- Move windows
hl.bind(mod .. " + SHIFT + H", hl.dsp.window.move { direction = "l" }, { desc = "Move left" })
hl.bind(mod .. " + SHIFT + L", hl.dsp.window.move { direction = "r" }, { desc = "Move right" })
hl.bind(mod .. " + SHIFT + K", hl.dsp.window.move { direction = "u" }, { desc = "Move up" })
hl.bind(mod .. " + SHIFT + J", hl.dsp.window.move { direction = "d" }, { desc = "Move down" })

-- Monitors. Unguarded, a direction with no display raises "monitor doesn't
-- exist" (an error toast for move, a log warning for focus) — laptop-only is
-- the normal case here, so both check first and no-op.
local dirs = { l = "left", r = "right", u = "up", d = "down" }
local keys = { l = "H", r = "L", u = "K", d = "J" }
local arrows = { l = "left", r = "right", u = "up", d = "down" }

for dir, name in pairs(dirs) do
  hl.bind(mod .. " + CONTROL + " .. arrows[dir], function()
    if hl.get_monitor(dir) then hl.dispatch(hl.dsp.focus { monitor = dir }) end
  end, { desc = "Focus monitor " .. name })
  hl.bind(mod .. " + SHIFT + CONTROL + " .. keys[dir], function()
    if hl.get_monitor(dir) then hl.dispatch(hl.dsp.window.move { monitor = dir }) end
  end, { desc = "Move to monitor " .. name })
end

-- Workspaces
for i = 1, 10 do
  local key = tostring(i % 10)
  hl.bind(mod .. " + " .. key, hl.dsp.focus { workspace = i }, { desc = "Workspace " .. i })
  hl.bind(
    mod .. " + CONTROL + " .. key,
    hl.dsp.window.move { workspace = i },
    { desc = "Move to workspace " .. i }
  )
  hl.bind(mod .. " + ALT + " .. key, hl.dsp.window.move { workspace = i, follow = false }, { desc = "Send to workspace " .. i })
end
hl.bind(mod .. " + Y", hl.dsp.focus { workspace = "previous_per_monitor" }, { desc = "Last workspace (back and forth)" })
hl.bind(mod .. " + TAB", hl.dsp.focus { workspace = "e+1" }, { desc = "Next workspace" })
hl.bind(mod .. " + SHIFT + TAB", hl.dsp.focus { workspace = "e-1" }, { desc = "Previous workspace" })

hl.bind(mod .. " + I", hl.dsp.focus { workspace = "e-1" }, { desc = "Previous workspace" })
hl.bind(mod .. " + U", hl.dsp.focus { workspace = "e+1" }, { desc = "Next workspace" })
hl.bind(mod .. " + Page_Up", hl.dsp.focus { workspace = "e-1" }, { desc = "Previous workspace" })
hl.bind(mod .. " + Page_Down", hl.dsp.focus { workspace = "e+1" }, { desc = "Next workspace" })
hl.bind(
  mod .. " + SHIFT + I",
  hl.dsp.window.move { workspace = "e-1" },
  { desc = "Move to previous workspace" }
)
hl.bind(
  mod .. " + SHIFT + U",
  hl.dsp.window.move { workspace = "e+1" },
  { desc = "Move to next workspace" }
)
hl.bind(
  mod .. " + SHIFT + Page_Up",
  hl.dsp.window.move { workspace = "e-1" },
  { desc = "Move to previous workspace" }
)
hl.bind(
  mod .. " + SHIFT + Page_Down",
  hl.dsp.window.move { workspace = "e+1" },
  { desc = "Move to next workspace" }
)

-- Mouse
hl.bind(mod .. " + mouse_down", hl.dsp.focus { workspace = "e+1" }, { desc = "Next workspace" })
hl.bind(mod .. " + mouse_up", hl.dsp.focus { workspace = "e-1" }, { desc = "Previous workspace" })
hl.bind(
  mod .. " + CONTROL + mouse_down",
  hl.dsp.window.move { workspace = "e+1" },
  { desc = "Move to next workspace" }
)
hl.bind(
  mod .. " + CONTROL + mouse_up",
  hl.dsp.window.move { workspace = "e-1" },
  { desc = "Move to previous workspace" }
)
hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true, desc = "Drag window" })
hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true, desc = "Resize window" })

-- Media
local function media_bind(key, action, opts)
  opts.locked = true
  opts.submap_universal = true
  hl.bind(key, hl.dsp.exec_cmd(scripts .. "/asahi-media-control " .. action), opts)
end

media_bind("XF86AudioRaiseVolume", "output-volume raise", { repeating = true, desc = "Volume up" })
media_bind(
  "XF86AudioLowerVolume",
  "output-volume lower",
  { repeating = true, desc = "Volume down" }
)
media_bind(
  "SHIFT + XF86AudioRaiseVolume",
  "output-volume +1",
  { repeating = true, desc = "Volume up 1%" }
)
media_bind(
  "SHIFT + XF86AudioLowerVolume",
  "output-volume -1",
  { repeating = true, desc = "Volume down 1%" }
)

media_bind("XF86AudioMute", "output-volume mute-toggle", { desc = "Mute" })
-- F6 (moon) sends XF86Sleep; logind leaves it alone (HandleSuspendKey=ignore, 90-asahi-sleep.conf): Do Not Disturb.
hl.bind("XF86Sleep", hl.dsp.global "quickshell:notifications-dnd", { submap_universal = true, desc = "Do not disturb" })
media_bind("SHIFT + XF86AudioMute", "output-switch", { desc = "Switch audio output" })
media_bind("XF86AudioMicMute", "input-volume mute-toggle", { desc = "Mic mute" })

media_bind("XF86AudioPlay", "playerctl play-pause", { desc = "Play pause" })
media_bind("XF86AudioPause", "playerctl play-pause", { desc = "Play pause" })
media_bind("XF86AudioNext", "playerctl next", { desc = "Next track" })
media_bind("XF86AudioPrev", "playerctl previous", { desc = "Previous track" })

hl.bind(
  "Caps_Lock",
  hl.dsp.exec_cmd("sleep 0.08; " .. scripts .. "/asahi-media-control caps-lock show"),
  { locked = true, submap_universal = true, desc = "Caps lock OSD" }
)

-- Display Brightness
media_bind("XF86MonBrightnessUp", "brightness raise", { repeating = true, desc = "Brightness up" })
media_bind(
  "XF86MonBrightnessDown",
  "brightness lower",
  { repeating = true, desc = "Brightness down" }
)
-- Fine display brightness on Shift, same as volume. Keyboard backlight is Search/LaunchA.
media_bind(
  "SHIFT + XF86MonBrightnessUp",
  "brightness +1",
  { repeating = true, desc = "Brightness fine up" }
)
media_bind(
  "SHIFT + XF86MonBrightnessDown",
  "brightness -1",
  { repeating = true, desc = "Brightness fine down" }
)

-- Keyboard Brightness
media_bind(
  "XF86Search",
  "keyboard-brightness raise",
  { repeating = true, desc = "Keyboard brightness up" }
)
media_bind(
  "XF86LaunchA",
  "keyboard-brightness lower",
  { repeating = true, desc = "Keyboard brightness down" }
)
media_bind(
  "SHIFT + XF86Search",
  "keyboard-brightness +1",
  { repeating = true, desc = "Keyboard brightness fine up" }
)
media_bind(
  "SHIFT + XF86LaunchA",
  "keyboard-brightness -1",
  { repeating = true, desc = "Keyboard brightness fine down" }
)
