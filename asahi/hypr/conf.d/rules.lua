local function window_rule(match, props)
  local spec = { match = match }
  for key, value in pairs(props) do
    spec[key] = value
  end
  hl.window_rule(spec)
end

local function layer_rule(namespace, props)
  local spec = { match = { namespace = namespace } }
  for key, value in pairs(props) do
    spec[key] = value
  end
  hl.layer_rule(spec)
end

-- Named + global: asahi-compositor-saver turns it off with the low-battery saver (hyprctl eval
-- `asahi_translucency:set_enabled(false)`): no see-through windows over the unblurred wallpaper.
asahi_translucency = hl.window_rule({ name = "asahi-translucency", match = { class = ".*" }, opacity = "0.97 0.9" })
-- Apps asking to maximize themselves (Firefox, LibreOffice, Electron) stay in their tile; Super+F still
-- maximizes (omarchy / Ryoku do the same). Maximized windows refuse resize and pin.
window_rule({ class = ".*" }, { suppress_event = "maximize" })

-- Video stays fully opaque; the global 0.97/0.9 wash tints it.
-- `opaque`, not opacity 1: rule opacity multiplies with inactive_opacity.
window_rule({ class = "^(mpv)$" }, { opaque = true })

-- PiP: pin a 16:9 tile to the top-right. Title match only — a bare
-- "Meet - …" rule would also float the main meeting window.
window_rule({ title = "(Picture.?in.?[Pp]icture)" }, {
  float = true,
  pin = true,
  size = { 600, 338 },
  keep_aspect_ratio = true,
  border_size = 0,
  opaque = true,
  move = { "(monitor_w-window_w-40)", "(monitor_h*0.04)" },
})

-- Empty XWayland floaters (drag-and-drop helpers) must not steal focus mid-drag (omarchy, Ryoku).
window_rule({ class = "^$", title = "^$", xwayland = true, float = true, fullscreen = false, pin = false }, { no_focus = true })

window_rule({ class = "^(blueman-manager|nm-connection-editor|org\\.pulseaudio\\.pavucontrol)$" }, { float = true, center = true })
window_rule({ class = "^(gcr-prompter)$" }, { float = true, center = true })
-- Screenshot annotation (Screenshots pane).
window_rule({ class = "^(swappy)$" }, { float = true, center = true })
window_rule({ class = "^(xdg-desktop-portal-gtk)$" }, { float = true, center = true })

-- Recording face-cam. Class is WebcamOverlay-medium so this
-- does not inherit mpv's generic rules.
window_rule({ class = "^WebcamOverlay-medium$" }, {
  size = { "(monitor_h*2/9)", "(monitor_h/4)" },
  move = { "(monitor_w-monitor_h*2/9-40)", "(monitor_h-monitor_h/4-40)" },
})
window_rule({ class = "^WebcamOverlay-medium$", title = "^WebcamOverlay$" }, {
  float = true,
  pin = true,
  no_initial_focus = true,
  no_focus = true,
  no_follow_mouse = true,
  opaque = true,
})

-- ghostty scrolls by lines rather than pixels. Pin the terminal at 0.2
-- (now also the global scroll_factor) so a later global bump cannot re-speed it.
-- Bell attention and single-instance present() are xdg-activation requests; do not follow them.
window_rule({ class = "^(com\\.mitchellh\\.ghostty)$" }, {
  scroll_touchpad = 0.2,
  focus_on_activate = false,
})

-- Quickshell popups, OSD and notification toasts (the bar is `asahi-bar`: clear, no blur)
layer_rule("^(quickshell.*)$", { blur = true, ignore_alpha = 0.3 })
-- Launcher / wallpaper overlays: blur only under the card (the scrim is ~0.12 alpha
-- and stays below ignore_alpha), so the desktop behind stays readable.
layer_rule("^(quickshell-launcher|quickshell-wallpaper|quickshell-pkgman)$", { blur = true, ignore_alpha = 0.5, xray = false })
-- App grid: its scrim (crust@0.5, 128/255 > 0.5) dims the desktop without blurring it; only the card blurs.
layer_rule("^quickshell-appgrid$", { blur = true, ignore_alpha = 0.6, xray = false })
-- The bar's mist shares the Bottom layer with the wallpaper cut and the intro clips, which map later and covered it.
-- Highest order is drawn first: below 0 = over them.
layer_rule("^asahi-bar-mist$", { order = -1 })
layer_rule("^asahi-dim$", { no_anim = true, animation = "none" })
-- Shutdown cover: its own 0.4 s fade to the boot logo only (no layer fade on top; omarchy's rule).
layer_rule("^asahi-shutdown$", { no_anim = true, animation = "none" })
-- Login codes, messages and admin prompts never reach a screen share or recording (screencopy draws them black; idea:
-- omarchy apps/1password.lua). Our own screenshots too: grim is screencopy.
layer_rule("^(quickshell-notifications|quickshell-notification-center|quickshell-polkit|quickshell-touchid)$", { no_screen_share = true })
-- Screensaver: shows and goes at once (omarchy's native saver); a fade-out kept it over the desktop after the motion.
layer_rule("^screensaver$", { no_anim = true, animation = "none" })
-- slurp and the shell's region picker (region screenshots, OCR, QR, recordings): the selection must vanish at once; faded
-- out over 0.5 s, grim caught its border as a 1–2 px grey frame on every region shot (omarchy screenshot-selection.lua).
-- `asahi-region` is no quickshell-* namespace on purpose: no blur behind its dim.
layer_rule("^(selection|asahi-region)$", { no_anim = true, animation = "none" })

window_rule({ class = "^(org\\.kde\\.okular|org\\.gnome\\.Evince)$" }, { opacity = "0.98 0.92" })
-- File choosers outside the portal (Chromium) and bare Preferences / Properties windows. Rules match the whole
-- title, so a browser page titled "Choose …" or "Preferences" stays tiled.
window_rule({ class = ".*", title = "^(Open Files?|Save File|Save As|Select Folder|Preferences|Properties)$" }, { float = true, center = true })
-- Thunar's copy / move progress (no parent window: it tiled on long copies; idea: shell-ninja, surface-dots).
window_rule({ class = "^(thunar|Thunar)$", title = "^(File Operation Progress)$" }, { float = true, center = true })
window_rule({ class = "^(hyprland-share-picker)$" }, { float = true, center = true, opaque = true })

layer_rule("^(ghostty-quick-terminal)$", { blur = true, ignore_alpha = 0.05, xray = false })
