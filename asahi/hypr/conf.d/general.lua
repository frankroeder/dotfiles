hl.config {
  general = {
    gaps_in = 4,
    gaps_out = 10,
    float_gaps = 6,
    border_size = 2,
    resize_on_border = true,
    extend_border_grab_area = 30,
    -- A dragged floating window sticks to window and screen edges, keeping the gaps (idea: end-4).
    snap = { enabled = true, window_gap = 4, monitor_gap = 5, respect_gaps = true },
    ["col.active_border"] = { colors = { "rgb(89b4fa)", "rgb(cba6f7)" }, angle = 45 },
    ["col.inactive_border"] = "rgb(45475a)",
  },

  decoration = {
    rounding = 10,
    inactive_opacity = 0.9,

    shadow = {
      enabled = false,
    },

    blur = {
      passes = 2,
    },
  },

  dwindle = {
    preserve_split = true,
    -- New windows always open right/below instead of following the mouse
    -- quadrant, so where a split lands stops depending on cursor position.
    force_split = 2,
  },

  -- No donation / update-news windows at login (monthly nag, every new version; idea: omarchy envs.lua): updates come
  -- through dnf, release notes are a click away.
  ecosystem = { no_update_news = true, no_donation_nag = true },

  misc = {
    disable_hyprland_logo = true,
    disable_splash_rendering = true,
    disable_scale_notification = true,
    focus_on_activate = true,
    key_press_enables_dpms = true,
    mouse_move_enables_dpms = true,
    -- Lets a fresh lock (asahi-lock's retry) re-acquire the session lock if
    -- the previous one died. Without it a crashed locker leaves the session
    -- stuck rather than recoverable — the lock is the only screen gate.
    allow_session_lock_restore = true,
    -- A window focused under a fullscreen or maximized one takes over that
    -- state (default 2 un-fullscreens instead).
    on_focus_under_fullscreen = 1,
    -- Do not follow an app to whatever workspace it was launched from.
    initial_workspace_tracking = 0,
  },

  cursor = {
    -- no_hardware_cursors lives in asahi.lua; these two are taste, not Asahi.
    hide_on_key_press = true,
    warp_on_change_workspace = 1,
  },

  -- SUPER+W groups windows into tabs. Without this block the groupbar renders
  -- in Hyprland's stock colors and clashes with the Catppuccin borders above.
  group = {
    col = {
      border_active = { colors = { "rgb(89b4fa)", "rgb(cba6f7)" }, angle = 45 },
      border_inactive = "rgb(45475a)",
      border_locked_active = { colors = { "rgb(f9e2af)", "rgb(fab387)" }, angle = 45 },
      border_locked_inactive = "rgb(45475a)",
    },

    groupbar = {
      font_family = "Cascadia Mono NF",
      font_size = 11,
      font_weight_active = "bold",
      font_weight_inactive = "normal",
      height = 20,
      indicator_height = 2,
      indicator_gap = 4,
      gaps_in = 4,
      gaps_out = 0,
      text_color = "rgb(cdd6f4)",
      text_color_inactive = "rgba(cdd6f490)",
      col = {
        active = "rgba(1e1e2edd)",
        inactive = "rgba(1e1e2e88)",
      },
      gradients = true,
      gradient_rounding = 6,
    },
  },
  -- Asahi note: blur + animations tuned; test perf on Apple GPU (reverse-eng driver limits, aquamarine history)
}

-- Wallpaper-adaptive borders from asahi-autotheme (overrides col.* when present).
do
  local adaptive = (os.getenv "XDG_STATE_HOME" or (os.getenv "HOME" .. "/.local/state"))
    .. "/asahi-theme/hyprland.lua"
  local f = io.open(adaptive, "r")
  if f then
    f:close()
    dofile(adaptive)
  end
end

hl.gesture {
  fingers = 3,
  direction = "horizontal",
  action = "workspace",
  scale = 0.75,
}

-- One finger more than the workspace swipe takes the focused window along (idea: omarchy).
for dir, ws in pairs({ left = "r+1", right = "r-1" }) do
  hl.gesture { fingers = 4, direction = dir, action = function() hl.dispatch(hl.dsp.window.move { workspace = ws }) end }
end

-- Super + pinch zooms the magnifier live (Super+Ctrl+Z / +Shift+Z / +Alt+Z stay the keys; idea: Gren-95).
hl.gesture {
  fingers = 2,
  direction = "pinch",
  mods = "SUPER",
  action = "cursorZoom",
  zoom_level = 1,
  mode = "live",
}
