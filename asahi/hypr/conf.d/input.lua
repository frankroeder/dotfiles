hl.config {
  input = {
    kb_layout = "de",
    kb_variant = "mac_nodeadkeys",
    kb_model = "apple",
    repeat_delay = 300,
    repeat_rate = 40,
    natural_scroll = true,

    -- macOS defaults: press to click (no tap-to-click: light touches misclicked), two-finger
    -- clickfinger, slower scroll. Custom accel is device-only below.
    touchpad = {
      natural_scroll = true,
      tap_to_click = false,
      clickfinger_behavior = true,
      scroll_factor = 0.2,
    },
  },

  -- Commit a workspace swipe after 25% travel.
  gestures = {
    workspace_swipe_cancel_ratio = 0.25,
  },
}

-- Built-in Asahi MTP pad (Intel Macs are apple-spi-trackpad): macOS's own curve at the default
-- tracking speed (0.6875), fitted from IOHIDFamily HIDAccelCurves (omarchy PR #19647).
-- Input = raw device units/ms (98.65 units/mm, not 1000 dpi), one point every 11 mm/s; output = px/ms,
-- at scale 2 a px is a macOS point. Gain: ~4 px/mm crawling, 13 at 150 mm/s, 22 at 300, 33 flicks.
-- Keep this rule even on a stock profile: hyprctl reload does not reset a device, it only stops overriding it.
local macos_curve = {
  0, 0.04425, 0.10053, 0.19062, 0.28687, 0.39515, 0.51815, 0.65609, 0.80915, 0.97743, 1.161, 1.3598, 1.574, 1.8035,
  2.0482, 2.3082, 2.5833, 2.8736, 3.179, 3.4993, 3.8344, 4.1838, 4.547, 4.9234, 5.3124, 5.7132, 6.1251, 6.5475, 6.9798,
  7.4211, 7.8708, 8.3283, 8.7928, 9.2636, 9.7401, 10.222, 10.707, 11.197, 11.689, 12.183, 12.679, 13.176, 13.673,
  14.169, 14.664, 15.157, 15.648, 16.135, 16.618, 17.096, 17.569, 18.036, 18.495, 18.948, 19.392, 19.827, 20.252,
  20.668, 21.072, 21.464, 21.844, 22.211, 22.564, 22.903,
}
hl.device {
  name = "apple-mtp-multi-touch",
  accel_profile = "custom 1.078 " .. table.concat(macos_curve, " "),
  scroll_points = "1.0 0.0 0.02 0.07 0.2 0.6 1.0",
}
