# Apple Silicon Linux: Aurora Fedora Remix (aarch64)

Loaded when a session works under `asahi/`; shared rules live in the root `CLAUDE.md`.
Default OS = **Aurora Fedora Remix** (this Mac converted in place from Fedora Asahi Remix 44 on 2026-11-09; next fresh
install = Aurora Fedora Minimal). Install: `make aurora` (= `make asahi`, `./install.sh aurora`). The `asahi` names
(dirs, scripts, components) stay; Fedora Asahi Remix keeps working, with gaps (untested since the move): power key tap =
logind's default poweroff (no `50-aurora-sep.conf`; our drop-in no longer sets `ignore`), no keyboard ALS daemon, no mic
relabel filter.

## Documentation
- Aurora Fedora Remix: https://aurorasilicon.org, https://github.com/aurora-silicon/fedora-aurora; local docs in
  `/usr/share/doc/aurora-*` (`aurora-sep`: Touch ID, power button, authselect)
- Fedora Asahi Remix (legacy): https://asahilinux.org/fedora/
- Reference ports: omarchy (https://github.com/omacom/omarchy, branch `quattro`), omarchy-mac
  (https://github.com/omacom/omarchy-mac-pkgs, runs the Aurora kernel)
- Hyprland: https://wiki.hypr.land/
- hyprpaper / hypridle: https://wiki.hypr.land/Hypr-Ecosystem/ (hyprlock: removed 2026-11-22)
- Quickshell: https://quickshell.org/docs/

## Notes
- **QML singletons**: need `qmldir` (`singleton Name File.qml`) + module import, by name — else `pragma Singleton` is
  ignored and `import "File.qml" as X` silently falls back to white/black. Prefer Quickshell `Singleton` (reloadable);
  never `Foo {}` construct. One added while qs runs stays `undefined` across hot reloads: restart qs
  (Super+Ctrl+Alt+W).
- **Lock on boot**: tty1 getty = auth gate; no lock at Hyprland start, no `agetty --autologin` (zprofile can fall
  through unauthenticated). `./install.sh asahi-getty` (also `comp_asahi_system`) removes leftover
  `/etc/systemd/system/getty@tty1.service.d/10-asahi-autologin.conf`. Never restart `getty@tty1` live (kills
  Hyprland). No display manager; Super+Escape / hypridle lock. Fedora 45 presets **kmscon** as `autovt@` (getty@
  disabled): it holds the display's DRM master (Hyprland: `Could not take device /dev/dri/card1: busy`, crash before
  any log line) and logs in on `pts/0` (zprofile's tty1 check skips Hyprland). `asahi-getty` disables + masks
  `kmsconvt@`, enables `getty@` (next boot; never stop kmscon live — it may host the shell).
- **Console**: `asahi/vconsole.conf` (`comp_asahi_system`): `KEYMAP="de-latin1-nodeadkeys"` (≙ `input.lua`
  `de`/`mac_nodeadkeys`), `FONT="ter-v32n"`. xkb-converted maps (`/usr/lib/kbd/keymaps/xkb/`) fail
  (`lk_add_key … keycode -1`); `mac-*` = ADB keycodes, scramble `hid_apple`. Check
  `loadkeys --mktable <name> >/dev/null`. Font here, not a setfont unit (loses to `systemd-vconsole-setup`).
- **Sleep / lid / HDMI**: no hibernate (zram is no resume image, no `/sys/power/disk`): no Hibernate row, no
  drop-ins (kernel has none); `systemctl suspend` = `mem` in the kernel's mode (Aurora `20-aurora-suspend.conf`; deep on 7.3.0-57+,
  else s2idle — never set `MemorySleepMode`). Power key (= Touch ID) = Aurora's `/usr/lib/systemd/logind.conf.d/50-aurora-sep.conf`: press =
  suspend, 5 s = poweroff, ~10 s = SMC force-reset (was `ignore` until 2026-11-09; Aurora suspend tested OK). It
  bypasses `asahi-idle sleep`'s external-display guard; touching the sensor is no press. Our
  `asahi/systemd/logind.conf.d/90-asahi-sleep.conf` sorts after it (the old `10-` name lost). Critical battery = UPower's default
  (`CriticalPowerAction=Auto` at 2 % = logind `Sleep()` = suspend; our `PowerOff` override retired 2026-12-10, his call;
  only acts while awake). gsettings `power-button-action` is a no-op. F6 = KEY_SLEEP (tap bypassed
  idle guards): `HandleSuspendKey=ignore` + `HandleSuspendKeyLongPress=ignore` (default hibernate) in our logind drop-in
  (idea: omarchy-mac; was a session `systemd-inhibit`); `XF86Sleep` → Do Not Disturb.
  `./install.sh asahi-logind` also installs the HDMI lid inhibit udev rule + inhibit unit; HUP logind, never
  restart it; never `udevadm trigger` drm (hotplugs HDMI). `InhibitDelayMaxSec=15` = the lock's time on lid close.
  Lid = `Apple SMC power/lid events` (`locked = true` in `monitors.lua`). Never set `HandleLidSwitch*` (laptop-only =
  logind `suspend`). Docked: on a deep-sleep kernel Aurora's `aurora-m5-sleep-policy.service` writes
  `/run/systemd/logind.conf.d/90-aurora-m5-lid.conf` (all three = `suspend`, Docked too; sorts after ours), so a docked
  lid close stays awake only through the `handle-lid-switch` block inhibitors (`asahi-hdmi-lid-inhibit`,
  `asahi-clamshell`, which also turns eDP-1 off). Without a lit
  external (`external_up`: Hyprland-enabled **and** DRM `enabled` or DPMS-off — 2026-11-02 an unmodeset DP-1 hotplug
  under lock left zero lit outputs; `asahi/bin/asahi_clamshell_test.sh`) close only starts `asahi-lock` (2026-11-22, omarchy-system-lid-close: a lid sleep locks even without hypridle's
  before_sleep_cmd; with it, `inhibit_sleep = 3` releases at once for an already locked session — lid close → suspend
  entry stays ~1.3 s; the 15–17 s waits seen 2026-11-17 / 11-22 were logind's 30 s `HoldoffTimeoutSec` after a
  resume, not the lock) —
  never DPMS-blank eDP there (races s2idle, `8000000a`, hangs) — unless a block inhibitor (`asahi-hdmi`: cable in, output off) stops suspend:
  wait 5 s for the external, else blank + lock (block gone within the wait, lid still shut: lock, as above).
  HDMI-A-1 / DP-1..6 stay `disabled = true` (`monitors.lua`) until `asahi-hdmi` enables one; logind doesn't count it docked
  → `asahi-hdmi-lid-inhibit.service` holds `handle-lid-switch` while HDMI/DP reads `connected` (udev: the **card's**
  `HOTPLUG=1`, connectors get none; `systemd-run` re-check after 3 s, sysfs `status` stale until Hyprland probes;
  start/stop, never restart: gap lets logind suspend); drop-in sets `LidSwitchIgnoreInhibited=no`. `asahi-dpms` only
  flips Hyprland-enabled outputs in the other state (redundant enable flashes).
  Hangs (laptop-only close stuck in s2idle; live HDMI plug freezing DCP: `valid_mode:0` + eDP flip, then **do not
  close the lid**): hold power ~10s, wait ~15s, tap power. `after_sleep_cmd` also runs after a refused suspend. Never
  add `asahi-hdmi sync` to resume. Diagnose `journalctl -b -1` (`Lid closed.` → `Suspending...` → `PM: suspend entry`,
  no `suspend exit`), `-t asahi-clamshell` (each lid decision + output states), `-t hyprland` (autostart's
  `/run/…/hyprland.log` mirror; it waits for `hyprland.lock`: the start hook ran ~80 ms before the lock existed, tail
  quit on the empty `--pid` and the 2026-11-09 session had no mirror — check `pgrep -x tail` after the next start).
  Test: `asahi/bin/asahi_hdmi_test.sh`.
- **Sleep drain (AsahiLinux/linux#262)**: s2idle ~3 %/h (`slept …` in `idle.log`) = kernel floor; don't chase it in
  userspace. Gauge stale-high 30–90 s post-resume → logged ~90 s after wake minus awake draw (AC sleeps uncorrected).
  Deep sleep (suspend-to-RAM, `mem_sleep` `s2idle [deep]`): Aurora kernel ≥ 7.3.0-55, whose j414s tree has `apple,sleep-tested`
  (= deep is the default; `apple_sleep.deep` only offers it on an untested chip: leave it N, no `mem_sleep_default=`). Default
  since the 2026-12-09 reinstall (7.3.0-57 / -58: `s2idle [deep]`). First deep sleep 2026-12-10: 5 h on battery at
  0.36 W (s2idle before: ~1.1 W), resume clean; one sample. No hibernate (kernel without `CONFIG_HIBERNATION`); `rtc0`
  has a `wakealarm` (unused).
  AOP ALS wakes ~3.6/s (#638): blacklist / PM notifier no help; lid-angle stream
  unstoppable. j314s #262 hangs = out-of-tree SEP Touch ID + `fprintd` (SEP is on since Aurora: suspect it if s2idle hangs
  return); ours were DCP.
- **Failed suspend**: fairydust: `apple-drm … failed to suspend: error -22` ← USB-C unplug with DP-1 on (clear-swap
  timeout set `dcp->crashed`). Aurora: the timeout only warns (`iomfb_poweroff_*: clear swap timed out`), the -22 path
  is untested there; Aurora's `thunderbolt_apple` also refuses sleep with a display on a TB tunnel. A key press /
  trackpad click while suspending aborts the entry with `-16` (EBUSY, `/sys/power/suspend_stats/last_failed_errno`):
  no fault. The failed-suspend guard (`asahi-suspend-failed.service`, `asahi-idle` `suspend_failed`) was removed
  2026-12-10 (his call: new kernel): after a refused suspend logind retries every `HoldoffTimeoutSec` (30 s) while the lid is shut.
  `asahi-idle wake` (after_sleep) keeps panel dark under a closed lid
  (outside clamshell; `asahi-clamshell open` relights). Stay-awake doesn't gate lid suspend.
- **Locker = the Quickshell lock**, the only one (2026-11-20 his pick after a nested prototype; Touch ID and password
  unlocks verified live; **hyprlock removed 2026-11-22**, his call — omarchy quattro dropped it too: no fallback, no
  conf, no `asahi-lock-touchid`, not installed by `dnf.sh` (he uninstalls it by hand), the installer drops its state files). `quickshell/remix/lock.qml`
  run by `asahi-lock` (`qs -p`, a separate instance; no `-n`: it exits 0 while any instance of the path runs, a nested
  preview's too, which the guard read as done; a crash of the shell never unlocks). Layout = the old hyprlock screen
  (hostname under the cutout; bottom row uptime / battery · Touch ID orb over the password pill · clock with accent
  seconds / date; the theme's `lock-fade-{top,bottom}.png`, from `write_lock_fades`): **nothing attaches to the
  notch** (his call: the notch-island card was rejected). Rises in, hyprconf's shake on a wrong password. Unlock =
  **lift-off** (2026-11-22, his pick): the orb's check lands (250 ms), the UI drops out, then the wallpaper fades and
  grows 3 % over 380 ms onto the live desktop, then the lock lets go. `misc:session_lock_xray` draws the desktop under
  the lock surface: switched on by `hyprctl eval` only after PAM said yes, off again at release and at every lock's
  start (nested: a live toggle takes effect; Hyprland's crashed-lock screen stays opaque with it on). Rejected unlock
  styles: video over windows, blur, the notch island. PAM from `quickshell/lockpam` — `fingerprint` (pam_fprintd
  max-tries 3, **timeout 50**, re-armed 1 s after a timeout, backed off after suspend / lid close; never longer than
  60 s: the enclave re-arms a long verify's capture every 60 s and about every other re-armed capture never sees a
  touch — kernel `apple_sep` log, "finger off … status … 11 02 21 80 04 …; arming the capture" → 0 of 49 matches
  2026-12-09..15; with 600 s the lock looked ready and ignored the finger; a fresh verify always reads) beside `password` (pam_unix
  `requisite`, then `-auth optional pam_aurora_touchid.so` as system-auth runs it: a password ends a Touch ID
  lockout — review 2026-11-23, without it a lockout outlived the unlock; not the whole system stack: its pam_fprintd
  would hold a typed password 30 s). Aurora's lockout lines ("Too many failed fingerprint attempts…", "Your password
  is required…") end Touch ID for that lock (red orb). It prints "Session locked" once Hyprland confirmed the lock
  (`secureStateChanged`; 0.4 s nested, displays on or off) and "Unlocked, exiting!" when PAM says yes (the guard and
  the intro key on them). No hot reload while it locks
  (`settings.watchFiles: lock.demo`: a merge that touched an imported file reloaded the running lock). State IPC only with
  `LOCK_DEMO=1` (screenshots); `LOCK_IPC_SUBMIT=1` =
  a test submit that still needs PAM. Never test wrong passwords against the real finger context (a touch in between
  unlocks: it did once). The orb does not breathe on the lock (`breathe: false`; measured nested 50 + 37 → 3 + 1 ms/s
  qs + compositor): states change colour and shape, results pop; keys add printable text only (Delete, Tab, Ctrl
  combos sent control chars); `PamResult.MaxTries` ends Touch ID; a failed fingerprint run restarts fprintd once per
  lock (the wedged-reader fix; seen working 2026-11-20 after a suspend). Touch ID pacing (2026-11-22, after omarchy
  quattro's lock): an attempt that never reached the reader (lid shut: libfprint drops it; a refused claim) backs
  off 5 → 10 → 20 → 40 s (was every 5 s all lock long, e.g. docked with the lid shut); one that ran out waiting for a
  finger re-arms after 1 s; a key (once per long backoff), the end of the blank (motion / key) or a display arriving
  (`Quickshell.screens`: lid open while docked) tries again at once. Nested with a fake PAM stack (`pam_exec` logging +
  `pam_deny`): attempts at 0 / 5 / 15 / 35 s, a display added at 38 s → 38 / 43 s. Dark displays: nothing re-arms; a key /
  motion, an arriving display or `asahi-idle wake` (a lid-open wake lights the panel without input: the 2026-11-23 try missed
  it) starts it again. Displays off 30 s after the last input on the
  lock (`IdleMonitor`, `respectInhibitors: false`, `asahi-dpms off`; idea: omarchy quattro; a key / motion relights, a
  Touch ID unlock in the dark runs `asahi-dpms on`; `LOCK_BLANK_S` for tests; off in demo mode); lit again without input (lid
  opened after a dark lock slept, a display arriving) it goes dark after the same 30 s: no new idle period starts by itself.
  Look rules kept from the 2026-11-18 redesign (his ask: vibrant + see Touch ID work): background = the clip's first
  frame, sharp (a blurred / saturated copy was rejected); **no glow** ("blurry green fog"); accents =
  `lock_accents()` (the wallpaper accent pushed vivid: dark L ≥ 0.74, light ≤ 0.55, + its +40° neighbour) →
  colors.json `lock_accent` / `lock_accent2` = `Style.vivid` / `vivid2`; the orb = a hairline ring + glyph in the
  state's colour, a **solid** disc once something happens (his pick of nine styles; a bold ring "looks cheap", a
  rounded square was rejected: "I like it round").
- **Lock guard**: every lock path (hypridle `lock_cmd`, Super+Escape, launcher Lock, `asahi-clamshell` lid close
  without a lit external — direct, not `loginctl lock-session`: works without hypridle) runs `asahi-lock` = lock restart loop
  (flock, 30 tries, output → `~/.local/state/asahi/lock.log`): exit 0 only on release / `finished` after `locked`;
  crash / `kill -9` → retry (else lockdead, no way in), `allow_session_lock_restore` retakes. A crash **after** the
  `Unlocked, exiting!` line counts as unlocked (a retry would lock right after the password); if it came before the
  release Hyprland stays locked (fails closed). The reader writes `unlocked` / `eof` to
  `$XDG_RUNTIME_DIR/asahi-lock.reader`; the guard waits ≤ 1 s for either (`$!` is empty for an output process
  substitution after an external command). A lock that runs but sends no "Session locked" within 10 s
  (`ASAHI_LOCK_SECURE_TICKS`) is killed, and any attempt that ends without ever engaging (that, or a crash at start: a
  QML error makes `qs -p` exit at once, rc 255) warns once ("Lock screen failed", critical) while the loop retries —
  before, 30 silent retries and an open session. Never auto-run `hl.clear_crashed_lockscreen()` (unlocks without
  password). hypridle `inhibit_sleep = 3` explicit; logind caps the wait at `InhibitDelayMaxSec`. Super+Escape must be
  a `locked` bind (others are dead on lockdead; `dont_inhibit`: it also fires while an app inhibits shortcuts,
  Chromium keyboard lock / a VM viewer): a fresh lock once the guard is out of retries; asahi-lock exits if one runs
  (flock / `lock_running`: the `qs -p …/remix/lock.qml` process of this session only, by `WAYLAND_DISPLAY`, never a
  nested preview's, and never a loose pattern: it matched an editor with lock.qml open; asahi-idle and keyboard auto
  use it too). `asahi-lock` holds `$XDG_RUNTIME_DIR/asahi-locked` while it runs (EXIT trap drops it): the bar pauses
  its polling (`BarData.locked`). Touch ID under the lock: `asahi-touchid-monitor` classifies the lock's `qs -p`
  process as kind `lock` (suppress: the notch card stays hidden; it only knew hyprlock until 2026-11-22). TTY escape
  (`Fn+Ctrl+Alt+F3`): `pkill -f asahi-lock; pkill -f remix/lock.qml`, then (a killed lock leaves Hyprland's
  crashed-lock screen) `hyprctl --instance 0 eval 'hl.clear_crashed_lockscreen()'` typed on the TTY.
- **Lock preview without locking**: nested `Hyprland -c <min.lua>` + `hyprctl output create headless` + disable the
  nested `WAYLAND-1` output (`hl.monitor { output = "WAYLAND-1", disabled = true }`: its window sits on a hidden live
  workspace and presents nothing — frame swaps never come). `LOCK_DEMO=1 qs -n -p remix/lock.qml` (no PAM), states
  via `qs -p <lock.qml> ipc call lock state typing|reading|wrong|unlock|caps`, `hyprctl dismissnotify` before shots.
  Motion (the lift-off): `wf-recorder -o <output>` + `ffmpeg -vf fps=30` frames (grim takes ~200 ms a shot); a
  stand-in desktop = a Background-layer `Image` + two `FloatingWindow`s + a top `PanelWindow` as bar. Whole
  `asahi-lock` nested: own `XDG_RUNTIME_DIR` (else it holds the live session's flock: a real lock is skipped) +
  absolute `WAYLAND_DISPLAY=/run/user/$UID/wayland-N`. A `kill -9`ed nested lock leaves its crashed-lock screen:
  `hyprctl eval 'hl.clear_crashed_lockscreen()'` there. Never `pkill -x wf-recorder` for a nested recording (it stops
  a live take too): kill its pid. Nested Hyprland: `send_shortcut` drops modifiers, test with a plain key.
- **Lid + DPMS**: Hyprland DPMS off = aquamarine output disable → sysfs `enabled` reads `disabled`; logind counts a
  closed lid docked only while an external reads `enabled` (re-checked every event-loop wakeup) → DPMS-blanked
  external in clamshell = laptop-only lid → suspend (no new `Lid closed.`; lockdead on open, hang on re-close).
  Guards: `asahi-clamshell` holds a `handle-lid-switch` block inhibitor while its flag lives;
  `asahi-hdmi-lid-inhibit.service` enabled at boot behind `ExecCondition` on HDMI/DP `status` (`--why` one token:
  `--why=HDMI connected` ran `connected`, no inhibitor). External may DPMS off in clamshell (HPD survives).
  `./install.sh asahi-logind` after touching the unit.
- **Clamshell / outputs**: never zero outputs — enable the external (`disabled = false`) before eDP-1 goes dark.
  `asahi-clamshell apply` (`config.reloaded` / `monitor.removed`) relights eDP if the external vanishes; 10 s later
  drops the flag (→ logind suspends) unless external back or lid open. `external_on` must not count Hyprland's enabled
  `FALLBACK` (kept a closed lid awake for hours). `hl.on("monitor.added"/"removed")` passes **userdata**: read
  `.name`; unknown name = no-op (`asahi-hdmi` no-arg = HDMI-A-1). Mirroring `HDMI-A-1` strands workspaces 1–5. Mirror
  eval **only** `mirror = <source>` (no `mode` / `position`); source must be enabled. Hyprland 0.57 reports `mirrorOf`
  as the source's **id** ("1"), not its name (`quick_models.js` `mirrorSourceName`; scripts only test `none`); the pane
  draws a mirror as a card tucked behind its source. Tiles are titled by EDID model (`monitorTitle`), connector below. Undo: Mirror pill, Extend,
  `Super+Ctrl+Alt+R`, Monitors pane 15 s auto-revert (unless Keep). Mode pill icons white + alpha (`panes/icons/`;
  `MultiEffect` tints one color); greyed laptop-only (Extend's reload blinks eDP-1), not for a plugged disabled
  external. Drag-arrange: **position-only** `hl.monitor` (partial rules merge with live mode/scale); revert
  re-evaluates old positions (reload re-modesets HDMI / DP). Drop snap (omarchy v4.6 `dropDisplay`, 2026-11-27):
  flush against a side of another output, start / centre / end within 8 map px, overlapping spots skipped, no free
  spot = back to the drag start (`quick_models.js` `dropPosition`). Resolution pills stay W×H with every rate (his call
  2026-11-27: omarchy's 1080p / 4K labels and ≥ 59.5 Hz filter were built and rejected) and list only the preferred
  mode's shape at ≥ 1080 lines plus the live mode (`resolutionOptions`, omarchy #19583); a mode pick goes on the 15 s
  Keep / Revert (undo = its old mode + scale, every enabled non-mirror output's position; refused while one is armed).
  An eDP-1 scale change from the pane runs `asahi-monitor-scale place` (externals re-placed like Super+Ctrl+±; before,
  DP-1 kept its old x and overlapped). Keep → `asahi-hdmi save` →
  `~/.local/state/asahi/monitor-layout.json` (per sink desc + scales; `layout_fields` prefers it); Keep on a mode pick →
  `asahi-hdmi keep` (`res` beside it: used at any eDP scale while the sink offers that size **and** rate ± 1 Hz — another
  cable: 4K at 60 only —, else the entry's scale and position are ignored with it: applied to the panel's own mode they
  overlapped eDP-1; before, only the new scale survived a reload, on the default mode; eDP-1's pick lasts until the
  reload); Extend → `asahi-hdmi reset` (drops a kept mode's session scale too) + reload. No primary display; eDP-1 = mirror source + 0,0 anchor. USB-C `DP-n` are gated like
  HDMI-A-1 (`gated` list in `monitors.lua`; last named rule wins: reverse scan). Aurora's DTB gives each USB-C port its
  own output: DP-1..3 (expected Left Back / Left Front / Right — check per port), DP-4..6 = a dock's second stream;
  fairydust's DTB had one (DP-1, Left Front). `asahi-hdmi added`/`sync` enable after the settle (gen file per
  output); `place` re-derives position (desc rules assume eDP at its `monitors.lua` scale, 2 since 2026-11-09; the scripts'
  fallback is `edp_scale` in `lib/common.sh` — one value, `asahi_hdmi_test.sh` keeps both in step: a stale 4/3 brought
  eDP back at 4/3 after clamshell and put the Dell 491 px low) only on an eDP scale change (HDMI too, not
  mirrors). `config.reloaded` runs `asahi-hdmi sync <n>` for each gated connector the DT has. Hyprland 0.57 fires no
  `monitor.added` for an output its rule disables (`onConnect` returns first): `gated_plugs` starts `asahi-hdmi added` on
  `monitor.layout_changed` from the connector's sysfs disconnected → connected edge (a Monitors-pane disable keeps the
  cable in, stays off; test `asahi/hypr/monitors_test.lua`, run by `asahi_hdmi_test.sh`). `asahi-hdmi removed` writes
  `disabled = true`, re-arming the gate (the enable eval replaced the rule: same name). fairydust's crashed-DCP guard
  (`dcp_crashed`, journal parsing) is gone: on Aurora a crashed DCP ("DCP has crashed" / "a reboot is required")
  reads `disconnected` and the settle's sysfs check keeps it off; a clear-swap timeout only warns. Thunderbolt: DT
  machines get security `user` — DP and USB3 tunnels need no approval, a TB3 dock's USB / Ethernet (PCIe) does: `bolt`
  (dnf.sh) — new device once: `boltctl list`, `boltctl enroll --policy auto <uuid>` (boltd then authorizes it on every
  plug); sleep with a display on a TB tunnel is refused by the kernel.
- **New-display prompt** (2026-11-25, idea: surface-dots MonitorPrompt): `modules/system/DisplayPrompt.qml`. `asahi-hdmi
  added` (after its enable) calls `qs ipc call display plugged <n>` once per plug: `$XDG_RUNTIME_DIR/asahi-hdmi.seen.<n>`,
  dropped by `off_hdmi` only while sysfs reads disconnected (then `display unplugged`) — a reload's fresh Lua state
  runs `added` again for every connected output, a Monitors-pane disable keeps the cable in: neither counts.
  `asahi-hdmi recall <n>` → `{name, label (EDID model), mode}`; no mode = four tiles on eDP-1 (else the external),
  Overlay, exclusive keys: Extend · Mirror · Laptop only · External only (1–4, ←/→ + Enter, click; Esc / 30 s idle
  close, nothing saved). A pick runs `asahi-hdmi mode <n> <m>` on 10 s Keep / Revert (silence / Revert = `mode extend`);
  Keep → `asahi-hdmi remember` = `"mode"` in the screen's `monitor-layout.json` entry (key = Hyprland `description`:
  make + model + serial, beside `key` / `pos`; `save` / `reset` keep it). Extend needs no probation. Known mode: applied
  at once + 5 s card "<model> · Mirror  change ▸" (click = tiles). Not remembered: Monitors-pane changes, reloads
  (`added` re-runs but never re-announces). `mode`: extend = clamshell `open` (lid open) + unmirror by reload (the
  pane's) or `on_hdmi`, waits for it; the others only from extend (the card runs extend first): mirror / laptop need
  eDP-1 enabled (never zero outputs), external waits ≤ 6 s for DRM `enabled` then `asahi-clamshell close` (an unlit
  external takes close's lid-shut lock path). Test: `asahi_hdmi_test.sh` (fake `qs` / clamshell: never the live shell).
- **Notch / fnmode**: kernel default `fnmode=3` (auto = media keys first on Apple keyboards); our `fnmode=1` conf retired
  12-10 (`comp_asahi_system` removes it, `dracut -f`). Live:
  `/sys/module/hid_apple/parameters/fnmode`. `asahi-notch.conf` (`show_notch=1`) only where appledrm has that
  parameter (Fedora Asahi); Aurora's has none (full 3024x1964 panel by default; the option logged "unknown parameter"
  at boot): the installer removes it there. dracut hostonly copies every `/etc/udev/rules.d` rule into the initramfs:
  a rule calling a unit / script that lives only on the root needs `TEST!="/etc/initrd-release"` (lid-inhibit:
  "Failed to find and pin callout binary" at boot). `comp_asahi_system` rebuilds the initramfs while one of
  its listed files is newer than the image: install those with `cmp -s … ||` (a plain reinstall = dracut on every run).
- **Fresh Aurora install**: speakerguardd v2 needs `sudo aurora-speaker-upgrade` once (no
  `/var/lib/speakerguardd/provision.json` = gate skips the daemon, speakers quiet on the kernel limit; `asahi-system` runs
  it). Time zone defaults to UTC (`sudo timedatectl set-timezone Europe/Berlin`). A restic restore leaves uv tool links
  but not their envs (`CACHEDIR.TAG` → `--exclude-caches`): `comp_python` force-reinstalls tools that do not run.
- **Charge limit**: UPower's (Aurora: the only writer; his call 2026-12-10, `asahi-charge-limit` + udev rule + oneshot
  retired, `comp_asahi_charge_limit` removes them and hands a saved hold over). Battery pane pills Hold 80% / Full 100% =
  `EnableChargeThreshold b true|false` on the battery's `org.freedesktop.UPower.Device` (no password in the active
  session; state in `/var/lib/upower/charging-threshold-status`); on = sysfs 75/80 (hwdb `CHARGE_LIMIT`), off = 100/100.
  Read on open / after a change, never polled. Another end = udev `ENV{CHARGE_LIMIT}="start,end"` on `macsmc-battery`
  (see `/usr/libexec/aurora/upower-charge-limit-migrate`); no stepper. SMC is CHLS (end 10–99 holds, start = end − 5).
  CHLS only stops charging: above the end it stays ("Not charging" at 99 % for hours, 2026-12-10). Hold also writes
  `charge_behaviour` `auto-discharge` (Aurora macsmc, out of tree: drains on the charger to the end, then holds), Full
  `auto`; the pane reads the mode on open ("Draining to 80% on the charger"). The kernel forgets the mode at a reboot while UPower keeps the limit (2026-12-20: 75/80
  with `[auto]`): `BatteryAlerts.qml` sets it again 3 s after a shell start and on every plug-in (`DRAIN_SH`). Root-only on add:
  `asahi/udev/99-asahi-charge-behaviour.rules` (`./install.sh asahi-charge-limit`, sudo) gives wheel write; doctor checks it.
- **Keyboard / display brightness**: kbd `XF86Search` / `XF86LaunchA`, display `XF86MonBrightness*` (Shift = fine).
  Display % is perceptual, `(level / max)^(1/2)` (`BRIGHTNESS_EXP` in `lib/common.sh`; `brightnessctl -e2` in the Displays
  slider; level 79 of 500 = 40 %): keys `perceptual_step` from the shown % and move ≥ 1 level per press (level 1 = 4 %;
  1–3 % round to level 0 = dark: slider floor 4 %, `clampBrightness`). Saved idle levels and aurora-display-light (nits
  via logind) stay raw. The keyboard light stays linear (aurora-kbd-light's 10–50 % are linear).
  Ambient light = Aurora's `aurora-kbd-light.service` (root; `asahi-system` unmasks + enables it; our old
  `asahi-brightness-keyboard-auto` is gone): brightest at ≤ 2 lux, on below 60, off above 120, 10–50 %; tunables in
  `/etc/default/aurora-kbd-light` (README `/usr/share/doc/aurora-kbd-light`; ours = `asahi/default/aurora-kbd-light`,
  installed by `comp_asahi_system`, restarts the unit on change: `IDLE_SECONDS=0` — its 30 s idle timer counts key
  presses only, so trackpad / mouse never relit the keys; hypridle's 30 s keys listener dims instead, any input relights). Any other writer wins (keys, idle-off holds
  until turned on; restoring the last auto level resumes auto); off with the lid closed / all displays off. Any 0 it
  did not write latches it off until a manual change: `asahi-idle-brightness` never saves keys already at 0 (its call:
  bright room, displays asleep) — a saved 0 written back after it relit them left the keys dark after unlock. Run by hand
  as a user it can't open evdev ("lid switch not found" is harmless). Idle off/restore and keys share
  `$XDG_RUNTIME_DIR/asahi-idle-brightness.lock` (`brightness_lock` in `lib/common.sh`); a key while idled off / dimmed
  steps from the saved level. hypridle 30 s listener (`ignore_inhibit`) fades keys off; `asahi-idle keys` relights
  (not on the lock's fake motion / under a closed lid).
- **Keybinding grammar**: Super = window / navigate (+A/V/X universal clipboard: select-all, terminal-aware paste,
  cut — `send_key_state` down/up split, explicit mods, no window target so layer surfaces get it; Super+C stays Center);
  Super+B = next wallpaper; +Shift = inverse (move vs focus); +Alt = variant (focus→resize,
  capture→record). `Super+Alt+HJKL` moves the **shared split border** — label by direction, never grow/shrink.
  `Super+Ctrl+<letter>` = panel (A audio, B bluetooth, C calendar, D display, W network, P power, R backup, S
  screenshot gallery, T activity, I stay-awake, E emoji, V clipboard, M media, H hardware; night light is menu-only;
  keybinding overview = Super+K **held**, his pick). M = the bar's media popup, or the launcher's Media pane while
  no player shows its chip (it did nothing). T = btop in Ghostty (`asahi-sysmon` → `asahi-launch-or-focus-tui`: an open
  one is focused; two same-class launches in quick succession were seen to close each other after 2–8 s). `Super+Ctrl+Alt`:
  R reload Hyprland, W/P/I restart Quickshell / hyprpaper / hypridle, S suspend, Z magnifier reset.
  `Super+Ctrl+plus/minus` = display scale; `Super+Ctrl+Z` / `+Shift+Z` / `+Alt+Z` = magnifier in / out / reset
  (`hl.config { cursor = { zoom_factor } }`, not `hyprctl keyword`). Panels: `quick()` in `bindings.lua`
  (`quickActions` in `LauncherWindow.qml`); same combo again closes (`openQuick`/`openCategory`). Esc peels one layer
  (Quick pane → home → close); shortcut-opened → closes (`openedByShortcut`). Workspaces: Super+N go, Super+Ctrl+N
  move, Super+Alt+N send w/o following, Super+Y back-and-forth. Super+Alt+F = fullscreen in tile (`fullscreen_state`
  client 2); Super+BackSpace = this window opaque (toggle; inactive_opacity 0.9 washed out photos / video); Super +
  pinch = live magnifier zoom; Super+Z = Thunar in the focused Ghostty's folder (`asahi-files-here`: Ghostty's
  shell-integration title at the prompt, else home); Thunar's "File Operation Progress" floats; Super+Alt+arrows join neighbour group; Alt+Tab cycles. Lock / media / lid binds in `submap_universal`
  (writing-tools submap's catchall swallowed them). Super+N/S free. **Every bind needs a `desc`**
  (`Data.parseHyprBinds` drops descless ones; `data_test.js`) — except lid switches + writing submap. `code:NN` needs
  `bindCombo` `codeNames`; labels are **de(mac_nodeadkeys)** (`code:34/35` = `ü`/`+`, not `[]`).
- **Monitor direction binds**: `Super+Ctrl+arrows` and `Super+Shift+Ctrl+HJKL` must `hl.get_monitor(dir)` first (nil
  laptop-only). Generated in `bindings.lua`.
- **Clipboard secrets**: `asahi-cliphist` watchers run `wl-paste --watch <self> store` so `store_unless_sensitive`
  drops `x-kde-passwordManagerHint` (`wl-copy --sensitive`; check with `asahi-cliphist types`). Every read under
  `timeout` (a never-closed pipe hung watcher + history). `start_watcher` pkills the old `--watch cliphist store`
  form. Proton Pass (extensions) sets no hint: password-shaped copies with Firefox focused are dropped; a 0-byte copy
  (auto-clear `""`) deletes the newest entry only if the previous copy was a *stored* browser copy
  (`$XDG_RUNTIME_DIR/asahi-cliphist/last-store`). `asahi-writing-tools` touches `$XDG_RUNTIME_DIR/asahi-cliphist/skip`
  before its Ctrl+C: store skips while < 2 s old. Tests: scratch `CLIPHIST_DB_PATH` + runtime dir, fake
  `wl-paste`/`hyprctl`.
- **Screenshots**: region picks = the shell's picker (`modules/system/RegionPicker.qml`, idea: pass-5 F13): `asahi-capture-region`
  (not `windows` / `fullscreen`) → `asahi-region-pick` → `qs ipc --any-display call region pick <chip> <fifo>` (returns at once;
  the geometry goes to the FIFO 50 ms after the `asahi-region` layer unmapped, so grim never sees it; the key again =
  cancel, a window / display shot key too); Tab or another chip's key = that chip: it answers empty and runs its capture
  with `ASAHI_SHOT_GEOMETRY`; no `ok` within 2 s = `region cancel <fifo>` (that pick only) + slurp. Over a fullscreen
  window only it, pinned floating ones (PiP, webcam) and dialogs opened over it (`allowedOverFullscreen`) are pickable. No hyprpicker freeze. Toasts, the notification
  sheet, polkit and Touch ID cards are `no_screen_share` (rules.lua, 2026-12-01: a share / recording sees a black box,
  no login code): grim is screencopy, so they are black in our own screenshots too. Super+F10/F11/F12 (window / smart / display),
  Super+mute/vol-/vol+; own keys only, no macOS Cmd+Shift+3/4/5 copies. Clipboard only
  (`asahi-cmd-screenshot <mode> --clip`, nothing in ~/screenshots): Super+Ctrl+Shift+F10/F11/F12 + top row, gallery
  "Copy". OCR/QR Super+Shift/Ctrl+F11 (OCR English only: his call 2026-12-22, German data not wanted; a QR web link gets an "Open link" button, the
  card names only its host); color Super+Shift+F12. Record: Super+Alt+F11 region, Super+Alt+F12 display,
  Super+Alt+F10 / Super+Alt+mute = camera only (`asahi-cmd-record camera` runs `asahi-webcam record-args`: ffmpeg from
  the same camera, libopenh264 1080p30 + mic, `recording-*-camera.mp4`; panel tile "Camera only"; pid = ffmpeg naming
  our file, SIGINT stop; the pinned overlay = preview only, started once the MP4 header exists — the denoised node is
  shared, a raw exclusive V4L2 device loses the preview, not the take; a watcher drops the overlay + REC chip when the
  recorder dies on its own, else the next toggle started a new take — only while `asahi-webcam.pid` still names its
  overlay: a quick new take restarts it before its recorder is up; its args are read before `&`, a child reads them
  late; ffmpeg fails late (inputs open after the 0.4 s check): `settle` waits for the header or its exit, then retries),
  Super+Alt+Shift+F12 + webcam (`asahi-webcam`: Aurora's denoised PipeWire camera via `pw-v4l2` +
  `PIPEWIRE_V4L2_TARGET` = its `object.serial`, shareable with a browser call; raw `/dev/videoN` without
  `aurora-camera-denoise` (user service); `/dev/video0` = AVD decoder, skipped; Super+Alt+ü/+ resize = `code:34/35`).
  slurp's `selection` and the picker's `asahi-region` layers have `no_anim`: faded out over 0.5 s, grim caught slurp's
  border as a 1–2 px grey frame on every region shot (measured, omarchy's rule); `asahi-region` stays outside the
  `quickshell*` blur rule (no blur behind its dim). Colour pick (Super+Shift+F12) = `asahi-cmd-colorpick`: copies the hex, a
  `screenshot` card with a swatch (`$XDG_RUNTIME_DIR/asahi-colorpick-<HEX>.png`: named by colour, Qt caches by path)
  + rgb() / hsl() re-copy; Esc = nothing (idea: serpantinum; test `asahi_colorpick_test.sh`).
  Annotate (tile pencil / preview pill) = `asahi-screenshot-annotate` = `swappy -f shot` (satty not in Fedora; class `swappy` floats). Only Save
  (Ctrl+S / button) counts: `asahi/swappy/config` → `~/screenshots/annotated-*.png` + `early_exit`; script moves it
  over the shot if `magick compare -metric AE` sees changes (else drops it), re-copies. No `-o` (swappy writes it on
  Esc / q / close too). Thumbs regenerate when older (`-nt`); tile + preview Images `cache: false` (same path).
  `screenshot` toasts (also OCR / QR) show silently under Do Not Disturb. Test: `asahi/bin/asahi_webcam_test.sh`.
- **Browser screenshare**: Chromium needs `CHROMIUM_USER_FLAGS=--enable-features=WebRTCPipeWireCapturer` in
  `env.lua` + `environment.d/90-asahi.conf` (Fedora ignores `chromium-flags.conf`). No Google Chrome; Fedora ships
  `hyprland-share-picker`. xdph never reconnects to PipeWire (after a restart `Start` spins, shares hang) — drop-in
  `xdg-desktop-portal-hyprland.service.d/10-asahi-pipewire.conf` (`PartOf=pipewire.service`).
- **asahi-debug**: Aurora / Fedora Asahi health (`asahi/bin/asahi-debug [--json]`; speaker protection = Aurora's
  `speakerguardd-v2` since 2026-11-28 (package, `sgv2.voicing.*` DSP sink, service, per-playback amp lease; speakersafetyd
  checks gave 3 false FAILs), plus upkeep rows (idea: omarchy-rollcall): failed system / user units (not
  `dnf-makecache`: fails offline, passes on the next run), / ≥ 90 % full, btrfs device errors; coredumps counted from the
  journal's records, skipping test runs / harnesses (command line under /tmp, or cgroup `app-ghostty-*.scope` /
  `tmux-spawn-*.scope`: started in a Ghostty tab or an agent's tmux pane, e.g. a nested rig's portal; they kept the
  WARN on; the lock test fakes a crash with `exit 139`, a real SIGSEGV left a bash core per run; `setsid` keeps the
  cgroup, so a live qs restarted from a terminal is skipped too: restart it with Super+Ctrl+Alt+W); also root on LUKS, no disk key / header
  copy on `/boot`, xART guard on with SEP `matching` not `blocked` (`unverified` = steady state under the guard: PASS),
  no Thunderbolt device awaiting bolt approval; dnf, `wpa_supplicant`, not
  pacman/iwd/SDDM; Wi-Fi radio off on purpose = PASS). Live session rows (idea: dms doctor): secrets owner = gnome-keyring +
  a `default` alias, settings portal `color-scheme` = gsettings, `hyprctl configerrors` / `deprecated-config` empty (SKIP
  outside Hyprland); busctl calls use `--auto-start=no` (a check must not start a daemon). Test:
  `asahi/bin/asahi_debug_test.sh` (stubs; the test sets a dead session bus). Not in `make doctor`; must not flag
  Hyprland on generic Linux.
- **Night light**: menu-only (Launcher > Actions → `asahi-nightlight`, hyprsunset); on = the last temperature (else
  `hyprsunset.conf`'s), off = `hyprctl hyprsunset identity`; **schedule** (round 6): `asahi-nightlight schedule HH:MM HH:MM | sun | off`
  writes `~/.local/state/asahi/nightlight-schedule` (`from to`, plus a third field `sun`: today's sunset → sunrise from the
  zone's zone1970.tab city, offline, moved by each `auto`; none for UTC / polar night) + one user timer (`~/.config/systemd/user/asahi-nightlight.timer`, both
  times in one `OnCalendar` list, `Persistent=true`: missed while asleep → on resume) running `auto` (on inside the window
  with the last temperature, off outside; skips without a live Hyprland); autostart runs `auto` 1 s after hyprsunset; a
  manual toggle holds until the next boundary (`schedule` itself only turns it on, inside the window: it fell into `auto`
  and turned the light off at every popup step). The popup's Schedule switch + From / To steppers (30 min a click, 15 min a
  wheel notch, sent 600 ms after the last step; the popup only exists while the light is on); the bar chip's wheel = `warmer` / `cooler [n]` (250 K a
  notch, 1000–6000 K, kept while off): the chip sums a gesture and sends one run 250 ms after the wheel stops, and the
  script holds a flock (`flock -w 10`; a hyprsunset it starts gets `9>&-`, else the daemon held the lock for good —
  review 2026-11-23, test checks fd 9) (2026-11-23: a run per notch raced — the runs set their own temperature in turns, the screen
  flickered and each run's check saw the other's value: a "Night light failed" card each; test runs three at once). `hyprsunset -i` and no profile
  (hyprsunset applies one itself every day at its time: 07:00 identity ended a later schedule early) so autostart tints
  nothing; autostart resets a stale `"on"` in place (chip showed on, no tint), the warmth stays.
- **Bar notch**: cutout is a hole (`BarModel.notchRegionInset`), not a spacer; height from geometry (3024x1964 →
  **74**), width = real cutout; overflow clipped at the wall. Right side: bell, usage ring, mic + volume, network, BT,
  battery, clock always; the rest is granted while it fits, whole or not at all (`BarModel.rightGrants` →
  `BarHost.grants`, `bar_model_test.js`): REC → screen share → timer → stay awake on → night light → tray's one icon / `+N` pill →
  idle cup → updates box → more tray icons → words (usage countdown → VPN name → VPN uptime → network name; VPN name+
  only without notch; never past the first misfit; external gets all). A width fed to the budget is what the part
  costs shown or not, from `Text` / metrics: a hidden layout keeps its last width (the hidden bell twin counted no
  badge: 22 px too much room, the tray icon was cut at the bell). Left side the same idea: icons on every workspace
  only while the block fits `WorkspacesBlock.maxWidth` (10 workspaces pushed the CPU chip under the wall), media chip
  → thumb only under 104 px → hidden. Row `add` + `move`: `chipMove` also animates opacity to 1 (a chip displaced
  while fading in stayed at 0: an empty slot). Clock always weekday + date, same size/colour.
  Usage chip: fixed width, text centred (text-following width shifted the bar; right-aligned hit mic). Glyphs:
  `barFontGlyph` / `barFontGlyphTall` (tall ones), same ink. Right-cluster additions eat the notch budget. Bar =
  `max(Style.barHeight 40, notch)` (40 fits two-line media chip). Media chip gets the left leftover (`maxChipWidth`);
  notched panel: title runs to the cutout wall. Bell (`Notifications.qml`): notched panel = cutout's right wall
  (`notifNotch`), else first right chip (`notifBlock`); in `rightBase`; clock rightmost (bell at left starved media).
  No trays ("strip, spaced"): groups by spacing, chips touch inside — right: `[tray · status]` `[usage]`
  `[mic · volume]` `[Wi-Fi · BT · battery]` `[clock]`; `rightBase` excludes tray + grants. SysChip temp =
  the SoC die (`BarData.tempIsDie`: macsmc "SoC Die Temperature", Aurora kernels; one read per 3 s) else the SMC
  average (`tempAvg`) only while it fits (`showTemp`: media
  keeps ≥ 200 px; from `baseWidth` / `naturalWidth`, never capped widths). Vol / mic: click mute, wheel step,
  right-click Media pane.
- **Workspaces**: `monitors.lua` pins 1–5 to external, 6–10 to eDP-1 (clamshell: 1–5); 1 / 6 `default` + `persistent`
  so `Monitor:set_workspace` (existing only) can move a monitor off a stray id (fresh external comes up on 11). No
  scratchpad / special workspaces. `WorkspacesBlock`: own monitor only (`Hyprland.monitorFor`); active = sliding
  capsule with state glyph (`activeToplevel`, else lowest `focusHistoryID`). Widths computed, not measured (capsule,
  items, `chipMove` share one curve); `implicitWidth` = final width. Click active = icons on all workspaces (flag
  `~/.local/state/asahi/bar-workspace-icons`). `ScriptModel`s keep items alive (JS-array Repeater rebuilds, kills
  animations). `refreshWorkspaceIcons` calls `Hyprland.refreshMonitors()` (Quickshell applies `workspace` before
  `focusedmon`: stale `activeWorkspace`).
- **Bar ink**: the bar is clear; `services/BarInk.qml` asks `asahi-bar-ink` for light ink, dark ink or `mist` (any failure =
  mist) from the strip under the bar of the leader output (its slice while wallpaper span is on). ~0.3 s CPU a sample:
  a chip change re-samples only when a stretch moves ≥ 4 % (`BarModel.inkSpansMoved`). Everything drawn on the bar takes
  `barHost.barForeground` (muted = 0.72 alpha), never `Style.text*`: dark ink on 14 of his 30 wallpapers. The mist
  (`asahi-bar-mist`, Bottom layer) needs its `order = -1` rule: later-mapped cuts and intros covered it.
- **Bar tray**: ≤ 3 inline while they fit (`BarHost.trayInline`, from `rightGrants`), rest `+N` → `TrayPanel.qml`.
  Pins / hides = `services/TrayPrefs.qml` (`~/.local/state/asahi/tray.json`, one copy for all bars; `FileView.text` is a
  method: `JSON.parse(text)` threw silently). The list opens from `+N` or the last row of an icon's menu; no modifier
  clicks on the bar (no keyboard focus = Hyprland sends no modifiers). Electron icons share one SNI id: pinned / hidden together.
  Attention = `Status.NeedsAttention` (`SystemTrayItem.NeedsAttention` / `SystemTrayStatus` undefined). Popups need
  `screen:` + `exclusionMode: ExclusionMode.Ignore`. One bar popup at a time (`BarHost.openPanel`; launcher, calendar,
  notification sheet clear it); keybind / IPC opens reach the focused bar's `requestPanel` via shell signals — no
  second flag, no counters (later bars replayed them). Every bar popup (calendar, RecordPanel too) closes on Esc /
  click-outside: `HyprlandFocusGrab` whitelists popup **and bar window** (else the opening click is outside);
  `QsWindow.window` needs `import Quickshell` (else tray menus silently break); Items are dropped. Esc =
  `Qt.ApplicationShortcut` (grab may focus the bar). App menus = `TrayMenu.qml` (idea: caelestia), one per bar in
  `SystemTray`: the app's DBusMenu drawn in our look (rows, hairline separators, check column, app icons, submenus in
  place with Back; Esc backs out, then closes — TrayPanel's own Escape is off meanwhile: two enabled Escape
  shortcuts are ambiguous and Qt fires neither), opened by the inline icons (right-click / menu-only items) and
  TrayPanel's menu button (TrayPanel pauses its grab until `menuClosed`). One `QsMenuOpener` per level (three):
  re-pointing a single opener at a submenu released the parent menu and with it the submenu entry (empty list).
  `entry.triggered()` clicks. Tested on a private bus with a fake SNI + dbusmenu (check, separator, submenu, disabled). `HyprlandFocusGrab` dies on `focusable: false`. Attention dot static (pulse = per-frame redraw).
  Menu positions are window coords (`mapToItem(null, …)`). Icons = `TrayIcon.qml`: Papirus panel / symbolic icons are
  white / grey for a dark panel (Telegram, Nextcloud, Grok Bot) and Qt never recolours them, so
  `shaders/tray_mono.frag` (`.qsb`: `qsb --glsl 300es,330 --hlsl 50 --msl 12`) inks an icon whose coloured share of its
  12×12 samples is ≤ 0.5 with the bar's ink (red badges stay); colourful icons are untouched. No layer: the Image is the
  texture. Offscreen QPA renders no ShaderEffect: check in a nested Hyprland.
- **Bar = click to act, event-driven**: chips answer a press at once (`HoverTint { down: …pressed }`,
  `Style.barStripPress`); CPU / RAM / temp / mic / volume / battery values carry a 2 px level bar (his pick from the
  2026-11-20 variants Terminal / Dots / Levels: Levels only, layout kept; renders in
  `~/screenshots/quickshell-bar-variants-*-2026-11-20.png`); left-cluster chips slide neighbours (Row `move`/`add`, off first second);
  right cluster only fades in (`add`; `move` made the clock side jump). Hover = `HoverTint`; tooltips only on tray
  icons (+ BT battery list); night-light chip only while on. REC dot blinks on the elapsed tick (no animation). Mic
  orange while recorded (`PwNodeLinkTracker`). Screen-share chip (red 󰹑, nothing to click) while a PipeWire node
  `xdph-streaming-*` exists (xdph's stream: an app shares a screen / window; the camera has its LED, our recorder and
  screenshots use screencopy, not xdph; bound to `Pipewire.nodes`). While locked or under the saver (`BarData.paused`) the 3 s stats,
  30 s network tick, the 5 min `asahi-ccu` refresh and 30 s chip roll pause (under the lock Hyprland still sends frame callbacks:
  a looping test layer cost 17 ms/s; `QT_WAYLAND_FRAME_CALLBACK_TIMEOUT=0` measured no change, not used). The bar clock
  is no poller, but Qt timers stand still through s2idle: `SystemClock` showed the time from before a sleep for up to
  a minute after wake. `BarData.clockEpoch` (the unlock, and `asahi-idle wake` touching `$XDG_RUNTIME_DIR/asahi-idle-wake`
  at every resume / return from idle) re-enables it: re-reads the time at once (offscreen-tested). A clock step / time
  zone change: user `asahi-clock-resync.timer` (OnClockChange / OnTimezoneChange, no schedule) touches `asahi-clock`, not
  the wake file (asahi-idle reads that as a wake). JS `Date` follows a zone change in a running qs by itself (rig:
  /etc/localtime bound in a user + mount namespace); only `Qt.formatDateTime`'s `t` (zone name) stays stale. Low / critical
  battery cards = `modules/system/BatteryAlerts.qml` on UPower signals; the level everywhere (chip, pane, rail, cards) =
  `BarData.batteryPct`, the SMC's `capacity` read on those signals (UPower's own percent is 3–4 points lower: 56 beside 59) (`battery_alerts.js` + test; replaced the
  `asahi-battery-alertd` bash loop waking every 30 s; same `notify-send` cards; the installer stops and removes the
  old unit); the charger chimes on plug / unplug (freedesktop power-plug / -unplug, `paplay`; the first reading only
  sets the baseline). Sources bind, not poll: Pipewire (`AudioChip` + `PwObjectTracker`),
  BlueZ, `UPower.displayDevice`, `nmcli monitor` (each event runs `asahi-network`; the 30 s tick only re-reads the
  Wi-Fi level from `/proc/net/wireless` → `BarModel.wifiGlyph`, NM's dBm → % mapping, and runs the script only after a
  pause; it acts while `netText` is one of `BarModel.wifiGlyphs` = `asahi-network`'s four, test-linked), in-process
  `FileView`; `asahi-cpu` / `-memory` only while SysPanel open; stay-awake / night-light / timer files watched (dir watch
  sees create/delete; a `FileView` sees a file appear only in a folder that exists: `DimOverlay` creates
  `$XDG_RUNTIME_DIR/asahi-brightness` for the Monitors pane's shade). Long-lived
  children get `setpriv --pdeathsig TERM` (SIGTERMed qs orphans them). Chip clicks → `barHost.quickRequested(key)` →
  shell.qml (no `qs ipc` per click). Wheel accumulates to 120, horizontal ignored. One cava (`services/Cava.qml`,
  `hold()`); hidden bound items still repaint, so visualizers exist only while shown. All bars bind one
  `services/BarData.qml` (stats, network, updates, `hyprctl clients`, agent usage `asahi-ccu`; no per-bar polling); BarHost re-exports it.
- **Media chip / popup**: title slides only on hover (no marquee). Click = `MediaPanel` (serpantinum `MusicPopup`,
  checked against source), middle = play/pause, right = next. Card = `MediaCard.qml`, shared with launcher Media pane
  (`fontScale`); imports `WavySeekBar` qualified (`import "." as Components`; via the pane's Loader bare = "not a
  type"). `Players.pinned` = source pill cycle. Length = `Players.length` (0 = `WavySeekBar.indeterminate`). Chromium
  sends INT64_MAX µs for Infinity; Apple Music web (gapless MSE) the growing buffered end, position from album start.
  So: < 1e6 s for all; Chromium's (`.chromium.` bus name) only once held still 12 s of playback (`lengthHeld`) and the
  clock restarted at the track change (`clockRanOn`); others at once. Firefox usually lacks length → placeholder. Seek
  holds target 1 s (no jump back). Items stay `visible` in a hidden PopupWindow: gate per-frame work on the window
  (`WavySeekBar.live: root.visible`; else repainted while closed, +1.4 % CPU). Title / artist / album / cover come from
  `Players.shown*` (held ≤ 1.5 s: Chromium blanks its metadata between tracks), never from `active` directly. IPC `media panel` → focused screen
  (`mediaPanelRequested` → `BarHost.requestPanel`). Rounded content needs `ClippingRectangle` (`clip` is rectangular).
  Lyrics strip (`services/Lyrics.qml`; Apple Music player, record title + artist = MPRIS ones): 3 fixed rows under the
  row, kept through a track change (no jump), gone for a track without lyrics; opens / closes on the 200 ms effects curve
  (`MediaCard.lyricsT`: card height + strip fade; the bar popup keeps the strip's room while lyrics are available,
  masked to the card, so its window never resizes); tick 250 ms while synced; click = seek; a > 5 s gap before a
  line is a break row with a ring filling over it (`withBreaks`, needs line ends `e`); a word-timed line fills word by
  word (`sungShare`: an accent copy clipped at the sung share of the drawn width, the edge glides one tick ahead);
  corner toggle → `~/.local/state/asahi/media-lyrics` (`on|off`).
- **Apple Music app**: `asahi-apple-music` = Chromium `--app`, own profile (→ own MPRIS player, named via
  `/proc/<pid>/cmdline`, space-joined). Widevine: copies main profile's CDM hint (else previews only).
  `extension/clock.js` feeds MusicKit's per-track clock to Media Session. Linked into `~/.local/bin` (session PATH
  lacks `asahi/bin`). Shuffle / love / library bridge dropped (too much code). Lyrics: `extension/lyrics.js` (MAIN)
  fetches once per track through MusicKit's own client (`mk.api.music` `/v1/catalog/<sf>/songs/<catalog id>/syllable-lyrics`
  first for word timings, else `lyrics`; the syllable answer stands in when `lyrics` fails; both failed = again after 10 and 20 s), TTML → `{t, e, text, words}`
  lines (the host must pass `e` + `words`: without `e` only the intro break shows) → `relay.js` → `background.js` (`sendNativeMessage`, one-shot) →
  `asahi-apple-music-lyrics` → `$XDG_RUNTIME_DIR/asahi-apple-music-lyrics.json` (a record per track, no lines = none).
  The launcher rewrites `<profile>/NativeMessagingHosts/asahi.apple_music_lyrics.json` each run; manifest `key` pins
  the extension id. E2E-checked headless (fake music.apple.com via `--host-resolver-rules`); the real fetch is not.
- **Look tokens** (`Style.qml`, 2026-11-20 polish pass): fonts in one block — `fontUi` Adwaita Sans (launcher, panes,
  bar popups, sheet, toasts, OSD), `fontBar` Noto Sans (bar strip only, converged), `fontMono` Cascadia NF (glyphs);
  digits that tick add `font.features: Style.fontTabular` (Adwaita has `tnum`; Noto is tabular by default). Light
  palettes run crust > mantle > base, so there `m3surface(Solid)` = mantle and cards step down (`m3container` = mantle
  tinted by base@0.8, `m3containerHigh` = base); dark unchanged; `popupBorder` stays 0.6 (≈ 3:1 on a light window;
  0.3 measured 1.6:1). Motion: every popup card (bar popups, calendar, tray panel + menu, notification sheet, OSD,
  Touch ID, now playing, display prompt, tooltip; 2026-11-27 his ask: one behaviour) enters with `Menu.MenuPopIn` (fade
  + 0.96 → 1 spring from the edge it hangs from) and leaves with `Menu.MenuPopOut` (150 ms, `menuExit`); app grid
  enters with MenuPopIn too. Surface = `Menu.MenuPopupCard` (fill, `menuRadiusLg`, `popupBorder`, starts at opacity 0;
  SysPanel's ClippingRectangle repeats it). `visible: open || card.opacity > 0` — never `|| popOut.running`: started
  from a `Connections` handler or after the open flag was cleared, that unmapped for a frame and Hyprland's layer fade
  ghosted a second card (Touch ID showed it on every approval; videos `~/Downloads/quickshell-align/`). Global knobs:
  `look.json` `motionScale` / `radiusScale`, `Style` tokens, the two MenuPop files; Hyprland's `layers` fade runs on
  top. The focus grab, its arm timer and Esc follow `open`, never `visible` (a
  closing popup must not grab; real-click tested: inside keeps, outside closes, reopen mid-exit ends open). App grid
  unmaps at once. Launcher / `MenuCard` / backdrop leave on `MenuAnim { exit }`; a pane switch
  slides 16 px, no fade (none under reduceMotion; from opacity 0 each swap blanked the pane for a frame). Hover on a filled button = `Qt.tint(fill, Style.m3stateHover)`, never `Qt.lighter`. Section
  captions = tracked caps (`fontPx(8)` DemiBold, 1.2). Floating cards radius Lg, nested cards Md; `MenuCard` has a
  `menuHairline` rim. No `Text.NativeRendering` in the bar (SysChip's drew thinner than its neighbours at 1.875×).
  Popup text sizes = `Style.type{Caption 10, Body 11, Lead 12, Title 13, Display 22}` (bar popups, calendar, sheet,
  toasts, OSD; glyphs keep their own). Card headers = `Menu.MenuGlyphTile` (22 px tinted square); pane hero tiles 36 ×
  `uiFontScale`; pane roots `spacing: 12`; scrolling lists stop short of the scrollbar (`width: … - (bar.overflow ?
  bar.implicitWidth + 4 : 0)`); charging = green everywhere. `Style.reduceMotion` (UPower: on battery < 20 %): spring
  0, fades 100 ms, no bell swing / usage-chip roll / readout fades; Hyprland's blur, animations and inactive
  translucency go off too (`asahi-compositor-saver on|off|reload`, from `shell.qml`; restores the values it saved;
  monitors.lua's `config.reloaded` re-applies it; measured nested with an inactive window redrawing −1.3 to −1.7 W,
  idle no difference). Theme change: `BarHost.barForeground` /
  `barBackground` ease 300 ms (one Behavior each; every chip binds them). Big readouts that tick (SysPanel tiles,
  Battery / Temps heroes) = `Menu.MenuFadeText` (fade on text change, only while its window is shown — SysPanel
  lives in every bar and faded its closed tiles every 3 s; never in the bar; the owner must not bind
  `opacity`). Polish 2 (2026-11-23): `fontData` = Adwaita Mono for machine strings (IPs, BSSID, kernel, serial, paths,
  the launcher's `$ command` line, versions; not where it elides real data: the Hardware System card stays sans);
  `fontTabular` on numbers only (Adwaita's `tnum` widens `-` `:` `.`: "firefox - bin", "Session (5 - hour)").
  Overflowing lists get `Menu.MenuEdgeFade` (gradient in the surface under the list, top / bottom, only while more lies
  past that edge; `parent:` the flickable so it does not scroll; no layer). Shared pills / icon buttons / chips: pressed
  layer `m3statePress` + scale 0.97 (0.92 icon buttons; none under reduced motion). Card shadows = `RectangularShadow`
  (`cached`), not a MultiEffect blur (re-rendered every frame of a size animation). Quick rail: one selection pill
  slides between entries (snaps while the card opens); tiles tint only their disc. Glyph ≈ 0.6 of its tile (fact /
  device tiles were 0.45). Launcher nav rows: prefix keys as keycaps (`fontData`), chevron in the same slot. Layout
  gotchas: a RowLayout never re-reads an explicit `width` (launcher icon slot: rows built before a screen change kept
  the old size) — use `Layout.preferred*`; a nested ColumnLayout with `Layout.fillWidth` grows only through a filling
  child, else the row centres it (writing tools titles staggered); a row whose tile fills height needs
  `Layout.fillHeight: false` on itself (Backup tiles). His picks from the ideas (2026-11-23; declined: slider value in
  the handle — the % is shown already —, all-mono UI, port watts): **rail status dots** (`LauncherWindow.railBadges`
  → `MenuHudTile.badge`; VPN green / portal orange, die ≥ 75 °C red = the bar's red, charging green / < 20 % red,
  BT connected blue / BtMonitor low-critical, playing, recording red, backup running / a day past due orange — the
  state file is replaced by rename, so it is read on every open, not watched); **E / P per-core groups** in SysPanel
  (`asahi-cpu` cores carry `kind` from the lowest `cpuinfo_max_freq`; `Sys.coreGroups`; no kind = one row);
  **notification progress** (`value` hint → `Model.progressHint`, slim bar + % on live toasts; `hintsChanged` joins the
  replace update so `notify-send -r` moves it; history drops it). App grid: the desktop is dimmed, not blurred
  (`rules.lua` `quickshell-appgrid` ignore_alpha 0.6 over its crust@0.5 scrim = 128/255).
  Reference / motion rounds (2026-11-23, picked from before / after sheets and videos in `~/screenshots/`): notification
  **pictures fill the icon tile** (image-path hints arrive as `image://icon//<path>`; `localImage` still guards them) with
  the sender's icon as a badge (`appIconFor`: senders without an icon get their desktop entry's via `heuristicLookup`
  of the app name — not our own `-a` senders (`NotificationModel.SENDER_GLYPHS`: the lookup found icon-theme look-alikes):
  they get `senderGlyph`; a new own sender needs its entry there). Declined: meters with a gap + stop
  dot, OSD pill, see-through launcher panels, date-picker calendar, slider value in the handle, all-mono, port watts.
  Motion (each once per open, off under `reduceMotion`, nothing loops): SysPanel enters / leaves like every bar popup
  (`MenuPopIn` / `MenuPopOut`, his ask 2026-11-27: same as usage + calendar; the chip-wide unfold was dropped);
  launcher **open cascade** (result rows and rail entries rise in
  12 / 10 ms apart, 200 ms each, no lead pause; `openGen` / `cascadeNow()`: only within 250 ms of the open, never while typing; selection pill and
  highlight follow their item's `enterT`); **shared-axis** pane switch (`paneDir` from `selectDeckIndex`: 16 px from the
  direction of travel on the 200 ms effects curve, no fade; panes build in a background slot); app grid **ripple** from the centre
  (25 ms per cell step, 200 ms OutCubic, no bounce; cells rebuilt by typing just appear); Dashboard gauges **sweep**
  together, on the launcher's open only (a pane switch shows values at once).
  Motion review (2026-11-26, his ask "snappy, no fluff"; sheets + clips `~/Downloads/quickshell-pass5/motion/`): a
  Behavior picks `exit` from its own `targetValue` (bound to the owner's state, e.g. `chromeReveal < 1`, it was read
  stale: the launcher opened on the exit curve, <10 % visible after 110 ms); `MenuSpring` spring 12 / damping 0.7
  (90 % ~110 ms, trailing ~180 ms, settled ~320 ms; was 225 / 352 / 650);
  ripple 300 + 200 ms; bar workspace icons 15 ms apart, no OutBack. Quick pane keyboard steps froze ~0.4 s under load
  (the pane was built in one frame, pill + fade ran out inside it): two Loader slots, the next pane builds
  asynchronously in the hidden one and they swap in one frame (one async Loader blanked the pane while it built: a
  flicker per step, his report); the first pane after entering Quick loads at once, in place (no body fade: the growing
  card reveals it; card width / height on the effects curve — the spring overshot ~4 px and settled for ~0.45 s);
  `MenuHudDial` values landing in its first 0.4 s snap (gauges swept 0 → value on every Dashboard build).
  A pane builds hidden: never `forceActiveFocus()` at construction (it takes focus while invisible); `quickPaneComp` is
  null until `quickPaneKey` is set (entering Quick built the placeholder first, then swapped).
  It also sees `visibleChanged` false at build and true at the swap: no `onVisibleChanged: refresh()` in a pane (it
  would refresh on every switch). A value assigned in `Component.onCompleted` of an inline delegate animates (the
  Behavior is live): seed through a binding or gate it; `released` fires before `pressedChanged`.
  Flicker rules (2026-11-26 hunts): an animation's curve / duration / direction never binds to the state that moves the
  property (its anim is built on the first write, bindings then read stale): use `<behaviorId>.targetValue` or latch
  in `on<Target>Changed` (handlers run before bindings); a Behavior on data runs only while its window / `live` shows
  and its first value snaps (`primed`: MenuMeter, MenuSlider, Ccu ring, MenuHudDial's first 0.4 s); an Image whose
  source changes keeps the old frame (`retainWhileLoading`); ticking digits are tabular with a fixed box; bar
  animations skip the first second (`BarHost.chipAnim`, tray too); shared derived data (cover colours) lives in the
  service, not per card. Quick panes keep their last data (`LauncherWindow.paneCache`, `paneKeep` in a pane's
  `onDestruction`, `paneSeed` first in its `onCompleted`): a revisit arrives complete, the fresh read only updates
  (Temps, Battery, Backup from `tmStatus`, Displays,
  Hardware, Network LAN); lines that wait for data stay laid out with " "; `MenuFadeText` snaps while hidden. Left: rows built when data
  lands (Temps / Servers 50–85 ms, Hardware 30–50 ms).
  Polish 3 (2026-11-24, refs caelestia / end-4 / Gren-95 / surface-dots; sheets `~/screenshots/quickshell-all-windows-
  2026-11-24.png`, `…-polish3-…`): **optical size** — Adwaita Sans is variable (`opsz` 14–32, Inter Display at 32) and
  Qt draws every size with the 14 cut; big readouts / titles take `font.variableAxes: Style.opsz(<size expr>)` (never
  `font.pixelSize`: binding loop). Selection pills (launcher results, Quick rail) = `Menu.MenuStretchPill`: leading
  edge on the spring, trailing 1.5× (stretches toward the target). `MenuSwitch` handle 10 off / 14 on / 16 held;
  `MenuPill` / `MenuChip` / `MenuIconBtn` square off while held (radius `menuRadiusSm` / Md). Scrollbars hide at rest
  (show while scrolling / hovered, fade 0.6 s after); lists without `MenuEdgeFade` set `autoHide: false`.
  `MenuFadeText` rises 3 px with its fade. Battery: the launcher caret blinks by Timer (a looping sine fade kept the
  animation driver running while the launcher sat open), `WavySeekBar` repaints at 30 fps, SysPanel history = `Shape`
  `PathPolyline` + gradient fill (no Canvas raster per sample). Tried and dropped: hiding the empty LAN card (the
  Wi-Fi card then stretched with an empty half). His picks from the ideas sheet (`~/screenshots/quickshell-ideas-
  2026-11-24.png`; declined: per-process net, reading-mode shader, Material Symbols): `MediaCard.accent` from the cover
  (`ColorQuantizer` depth 2, once per track in `Services.Players.artColors` for every card, most vivid of 4, HSL lightness 0.72 dark / 0.34 light; theme accent without art); lock
  password dots spring in, accent → ink (fixed 24-slot Repeater: a count model rebuilt every dot on each key);
  `Menu.MenuRipple` on pill / chip / icon button (declared under the label; built only while it runs); **hold to
  confirm** on `confirm` rows (Enter, keypad Enter or the pointer, 1.2 s; early release drains and says "Hold to
  confirm"; Ctrl+L still takes the old two-press arm); Clipboard kind chips (All / Text / Links / Code / Paths /
  Colours / Images, counts; "All" holds the total) + per-kind glyph + colour swatch (Qt parses no `rgb()` / `hsl()`
  strings, and CSS `#rrggbbaa` is Qt `#aarrggbb`); OSD speaker glyph by level, display sun turns 0–180° and grows.
  Harness copies patch the System rows to `exec: "true <verb>"` so a hold can never restart the Mac.
  Pass 5 (2026-11-25, his picks, sheets `~/screenshots/quickshell-pass5-*`): **look knobs** `Style.uiScale` (type tokens,
  launcher geometry `launcherLayout({ look })`, menu widgets' `fontScale` default) / `radiusScale` (menu radii, Full stays) /
  `motionScale` / `fontFeatures` + the three families, live from an optional `~/.config/asahi/look.json` (`ASAHI_LOOK` path;
  no file / not an object = defaults; `Style.knob` clamps uiScale 0.5–2, radiusScale 0.25–3, motionScale 0.25–4, and
  `MenuSpring` stops at 0.75: a stiffer spring overshoots at its damping, a tiny one never settled); tokens `typeHeadline 16`, `typeHero 28`, `menuRadiusXs 4`. **Concentric radii** `Style.inset(outer,
  pad)` = max(Sm, outer − pad): launcher 28 → pane cards / heroes / gauges `menuPaneRadius` 16 → nested 12 → rows
  `menuRowRadius` 8 (a thumb / tile in a row ≤ 8); results, rail pill, calc legend `menuSelRadius` 12. Pane metrics
  `menuHeroPad 14` / `menuHeroGap 16` / `menuCardPad 12` (Hardware + Servers keep their tight hero: 767 × 636, no scroll).
  Lists: `LauncherWindow.listSlot` (one leading slot) / `listRowH`, values right-aligned tabular with `Layout.minimumWidth`
  (preferredWidth elided "100%"); clipboard image rows keep the thumbnail first (his pick). Pane fields `fieldH` / `fieldHSm`
  (= `Style.fieldHeight 40` / `fieldHeightSm 30` on the laptop, scaled on the 4K); one focus ring (`focusRing`, width 2).
  Popups `popupPad 14` / `popupGap 12`, header `MenuGlyphTile` + DemiBold title (usage stays "AGENT USAGE": his call;
  RecordPanel's tile turns solid red while recording). `MenuDivider` = one device px (Item + 1/dpr line), `hairline(dpr)`, `rim(dpr)` (dark card rim),
  no `menuSep`; OSD border `popupBorder`. Widgets: `MenuCaption` (panes pass `fontPx(8)`), `MenuMeter` (4 px,
  value eases, width snaps, never grows from 0), `MenuSegmented` (one stretching handle), `MenuBadge`, `MenuKeycap` (Keys
  overview, two-tone modifiers), `MenuRunner` (2 px, only busy && visible), `MenuEmptyState { quiet }`, `MenuGlyph` (ink
  height, tile × `glyphRatio` 0.6) only on off-ratio tiles (Packages, toast fallback, now playing, empty disc, Writing /
  Lookup; launcher rows, rail, Dashboard, hero tiles keep their glyphs). `menuSpringFast` (350 ms, `MenuAnim { fast }`):
  switch edges stretch + height eases + hover layer, no check mark. `MenuSlider`: one eased `pos` (drag 1:1), wheel 1/20,
  ←/→ once the pointer moved over it (a pane built under a resting pointer took the rail's ←), ±10 px hit, `detents`; `fontScale` 4/3 = popup size. Tooltips 470 ms, warm 600 ms (`tooltip_warm.js`).
  Review fixes (2026-11-26): `MenuSlider.wheelSteps: false` inside scrolling lists (Media streams, HID++: the wheel
  scrolled their values); `MenuMeter`'s first value snaps (`primed`: data landing after the build grew bars from 0);
  `MenuRunner` sweeps only while its window shows; a component's own `value` shadows the owner's (SysPanel tiles:
  qualify by id). Round 3: `MenuMeter` eases only while its window shows (SysPanel tiles ticked every 3 s on every
  bar); `MenuStretchPill` latches its direction on `targetTop` change and `MenuSwitch` on `checked` change (a
  binding on the edges read stale at a move's start: they stretched once only); `MenuSlider.stepSize` (BT DPI choices:
  1 / (n − 1)), a `detents` step lands on the 5 % grid; `MenuSpring` epsilon 0.25 (no sub-pixel tail).
  `MenuScrollBar.overflow` is synced after `size` settles (`Qt.callLater`) and the launcher's `resultCount` is written
  deferred: bound, both looped while leaving Windows / Files mode (rows kept a 9 px scrollbar reserve). Window
  inspector: a failed capture drops the ScreencopyView context (0.2.1); no frame yet → the source is re-set once.
  Motion (his picks, M3 / M4): pill / chip / icon-button press on `MenuAnim { fast }`; lock dots: each 18 px slot
  grows on the fast spring, closes on `exit` with its dot (the spring's overshoot took it to −1.6 px; the row glides,
  a deleted dot shrinks + fades; demo IPC `lock state add|del`; judge it above 20 % or on AC — `reduceMotion` snaps it);
  `Menu.MenuSpring` (velocity-keeping `SpringAnimation`, overdamped) on the selection pill edges and the OSD fill
  (stiffened in the 2026-11-26 motion review). Dark weights `wghtBody / wghtTitle` (variableAxes 450 / 550, dark only;
  never on StyledText with `<b>`: the axis overrides its bold, measured; colour-only markup keeps the weight). Bold →
  DemiBold; pill / chip
  `numeric` = tnum. Workspaces: capsule edges stretch (B1), static urgent dot (B2,
  `HyprlandWorkspace.urgent`, a qs restart forgets it). Declined: all of L13 (shadows),
  rim, mono-accent, instrument OSD, scope graphs, decode text, corner marks, lifetime line, selection tick, slider looks.
- **Round 4 features** (2026-11-25, his picks from the reference survey; sheet `~/screenshots/quickshell-round4-2026-11-25.png`):
  night light chip click = `NightLightPanel` (warmth slider 1000–6000 K in 250 K steps, `asahi-nightlight set <K>` 300 ms
  after the last move, presets, Off; right-click = off; the light going off while it is open (right-click, CLI) clears
  `openPanel` (else the next light-on popped it open, grab and all); QML reads `ASAHI_NIGHTLIGHT_STATE` like the script).
  `Osd.mode()` cards for night light / stay awake / DND on-off (3 s settle; temperature changes stay quiet). Timed DND:
  `NotificationCenter.dndUntil` (epoch ms, in the history file, one Timer to the deadline; ran out while away = off on
  load), `:dnd 30m|2h|8:00|off` rows (the deadline is re-checked every 30 s: Qt timers stand still through s2idle) (`ArgCommands.parseDnd`), IPC `dndFor`, "until HH:mm" in the sheet. Pinned apps:
  `~/.local/state/asahi/launcher-pins` (desktop ids), right-click a launcher app row or a grid cell; pinned lead Apps and
  the grid and win search ties. Foreign notification daemon: `busctl --user status org.freedesktop.Notifications` 5 s
  after start and on each sheet open → red banner + "Take over" (kill it, `asahi-restart-quickshell`); `asahi-debug`
  `check_notifications`. Battery chip `surge()` once per plug-in (UPower `onBattery` → false, 3 s settle). Windows mode
  (`,`) side card `Panes.WindowInspector`: one `ScreencopyView.captureFrame()` per selection (never live; inside a
  `ClippingRectangle` reference the rect by id — children sit in its content item, `parent.aspect` was undefined → 0
  size), facts, move / float / pin / close via `hl.dsp.window.*({ …, window = "address:0x…" })` (Quickshell's
  `address` has no 0x). SysPanel I/O tile: `/proc/net/dev` (wl / en / eth only: a tunnel counts twice) + `/proc/diskstats`
  (whole disks) every 2 s while open, mirrored `Shape` graphs (sqrt scale), history per open. Pre-shutdown warnings:
  `asahi-session check` (package manager, partial downloads < 2 min old, wf-recorder, restic, live Claude markers) → one
  red row above the power rows (launcher open, System, hold start). `System.NowPlayingCard`: once per track while playing
  (Apple Music only, his call 2026-11-26: browsers / video do not announce; 5 s settle; not while the launcher is open or over fullscreen), Actions › "Now-playing card" (`now-playing-card` flag);
  the media keys show the same card for any player (see Volume keys), off with the same switch.
  Servers pane: speaker protection (`speakersafetyd` / `speakerguardd*`) is never stopped or restarted (`asahi-servers`
  refuses; buttons off). Display prompt pings use `qs ipc --any-display` (the
  autostarted instance's display reads `unk`: plain `qs -c remix ipc` finds no instance from scripts).
  Follow-ups (2026-11-25): `asahi-nightlight` rewrites `nightlight.json` in place (truncate, write) — every reader
  (StatusIndicators, Launcher, Osd) keeps its last state on an empty / cut-short read (as "off" it hid the chip, closed
  the popup and flashed Off / K cards on each slider step: the flicker). Window inspector = bindings.lua's window
  actions aimed at that window (`hl.dsp.window.*({ …, window = "address:0x…" })`, all verified nested): Float (60 % of
  its display, centred — floated at tile size it came out huge), Pin / Center (floating), Pseudo, Opaque, Group / Leave
  group, Maximize / Fullscreen / In tile, PiP and Pop (focus first: the scripts act on the focused window), move to a
  workspace / display; title-row icons Focus, Screenshot (`ASAHI_SHOT_GEOMETRY` skips the pick; on-screen windows
  only), New window, Close / Kill (second click within 3 s; the subtitle asks); facts with `ps` memory / age /
  command (click copies). Fits the pane without scrolling. Network rows / card: filled 󰋼 (the outline one read as a speck).
- **Launcher quick panes**: one file each in `quickshell/remix/modules/launcher/panes/`; `LauncherWindow.qml` does
  `Panes.XPane { root: launcherSelf }` (`root` in a pane = that property). Shared M3 widgets in `modules/menu` take
  `fontScale` (`MenuSwitch` fixed; `component Pill: Menu.MenuPill { fontScale: root.uiFontScale }`). Hover =
  `m3stateHover` layer (`Qt.lighter` invisible on light fills). A visible Quick tile **must have a pane**
  (`quickPaneKey` = tile's `mode || key`); paneless actions go in `quickDeckHidden` (`wallpaper_carousel_test.js`
  derives it). `openQuick` sets `quickStartIndex` before entering Quick (else Hub builds first). In Quick hidden
  `resultsList` must not write `selectedIndex` (its reset wrapped deck index 8+). Root typing also finds
  `quickActions` (below apps on equal score). Pane `handleEscape()` is asked first. Tab in Quick steps the rail; pane
  text fields swallow Tab (leaked a Wi-Fi passphrase into search). Close keeps the pane alive (next open destroys it):
  Timers, `SystemClock`, looping animations gate on `root.shouldShow`; countdowns (Monitors revert) and BT
  stop-retries must not. Must-finish actions (Wi-Fi band, BT pair/forget):
  `systemd-run --user --wait --quiet --collect` (exit code passes through); `MonitorsPane` reverts on destruction.
  Failed connect deletes only a profile it just created with a typed passphrase; passphrase via nmcli stdin (`--ask`),
  never argv. OWE (`OWE` / `OWE-TM`) needs no password.
- **Calculator** (`=` in launcher): `calc_history.js`, own parser, no `eval` (a pasted expression reached launcher
  ids); radians, `30°`; `,` args, `.` decimals; ASCII constants only (`pi`, not `π`); `ans` = last copied number (not a
  date), leading `*`/`/`/`^` continues it. Units (`=10 km to mi`, `in` / `to` / `->`; length, mass, time, data, speed,
  volume, energy, °C/°F/K): `convert()`, 6 significant digits, copies the number; dates (`=until 24 dec`,
  `=today + 90 days`, `=15.1.2027 - today`, `=in 6 weeks`: `CalcHist.dates`, own parser, its row leads the list); no
  qalc (not installed), no
  currency (needs a fetch). History in `~/.local/state/asahi/calc-history.json`. Legend = `CalcHist.LEGEND`.
- **Launcher search**: empty field = "Search" + quiet keycaps for the prefixes no home row shows (`=` calc, `!` web,
  `~` projects, `dict`, `tab` argument; round 6 — the rows carry `, > : ? ; @ #`). Name tiers exact > prefix > word start > anywhere (`primaryScore`, omarchy AppSearch), then
  score, usage, shorter name. Terms and every `_t` / `_k` are accent-folded (`Data.fold`: NFD minus U+0300–036F, lowercase; ß ø ł ı stay);
  the matched part of a name is drawn in the accent (`Data.markMatch` on the folded name; StyledText only when it
  matched). Windows mode = `,` prefix / "Windows" nav row: `Hyprland.toplevels`, most recent first
  (`focusHistoryID`, `refreshToplevels()` on entry), Enter = `hl.dsp.focus({ window = "address:0x…" })`.
  `Terminal=true` entries (btop, htop, nvim, cliamp) launch through `asahi-launch-tui` (they started windowless before),
  which runs the command through `$SHELL -ic 'exec "$@"'` inside Ghostty (`-e` passes argv as is): the interactive
  zshrc's environment, like a terminal window — `~/.local.zsh` holds API keys / PATH additions (nvim's parrot.nvim
  died on a missing `ANTHROPIC_API_KEY`); ~0.3 s. Linked into `~/.local/bin` for `asahi-nvim.desktop`.
  Desktop-entry actions are rows for typed queries (a `Terminal=true` app's actions run in Ghostty too: a
  DesktopAction has no `runInTerminal`, the app's counts) ("New Private Window · Firefox", `special: "app-action"`, usage -1
  like actions; idea: Ryoku / end-4); Actions › "App actions in search" switches them off / on, kept in
  `~/.local/state/asahi/launcher-app-actions` (`on` / `off`, missing = on). Typo rescue: a 4+ letter term one edit from a title word (`Data.oneEdit`, lowest
  score). `>` alone lists recent files (`asahi-recent-files`: recently-used.xbel, newest first, gone files skipped,
  XML entities decoded before the %-escapes — "Peace &amp; Love.mp3" read as gone;
  ~70 ms per open); Shift+Enter on a file row = show in folder (`asahi-reveal`: FileManager1.ShowItems → Thunar selects
  it, else the folder; also the Screenshots tiles' folder button and the screenshot / recording cards).
- **Recorder**: Screen audio = RecordPanel's System / Mic / Silent pill (idle only), saved as one word in
  `~/.local/state/asahi/record-audio` (`system|mic|none`, default system; `Recorder` FileView, no polling).
  `asahi-cmd-record` reads it, so keybinds follow: system = default sink's monitor, mic = default source (narrated
  demos), none = no audio (one device only: wf-recorder). A default sink without a monitor source = silent + a card
  (a bare `-a` recorded the mic). Webcam and camera-only takes always record the mic.
  Panel tiles start the take once the card has left (`startAfterClose`, exit + 150 ms; the card takes no clicks while
  it leaves): started at once, the first frames caught the fading card and a second click stopped the new take.
  Super+Alt+R toggles `RecordPanel`; REC chip only while recording (click = panel, right-click = stop).
  `Recorder` singleton runs `asahi-cmd-record status --json` at start, on the script's `ipc call recording refresh`,
  1 s while recording; idle nothing polls. Webcam and camera-only takes record default source; screen takes default
  sink's monitor (wf-recorder: one device; camera-only = ffmpeg). The chip's mic level shows only when the take itself
  records the mic (`mic` in the status, `Recorder.mic`), not for a call beside a system-audio take. No pause (wf-recorder exits on SIGUSR1). Stop = SIGINT, SIGKILL only after 15 s (MP4
  index written last), then detached `asahi-cmd-record finish <file>` (omarchy; stop clears the file marker: a later
  stop of a foreign wf-recorder (`pgrep` fallback) finished the old take again): unreadable file → critical card; else
  audio's first 0.4 s muted + loudnorm -14 LUFS (AAC 48k: loudnorm runs at 192k), video copied (no 0.1 s trim: needs a
  re-encode); card with a thumbnail (the gallery's `~/.cache/asahi/video-thumbs/<file>.jpg`: survives a reboot for the history
  card, the gallery reuses it), click opens; GIF / 1080p buttons = `asahi-transcode <file> gif|1080p|720p` (2026-12-01,
  idea: omarchy transcode): a copy beside the original (GIF 15 fps ≤ 960 px one palette; H.264 libopenh264 + AAC, never
  upscaled), path copied, a "Converted" card (4 actions = the card's max); a failed one = a card with ffmpeg's line, no half file. IPC:
  `qs -c remix ipc --any-display call recording panel`.
- **Packages**: `PkgManager.qml` over `asahi-pkg` (dnf5 JSON). Update checks run `dnf check-update` **without**
  `--cacheonly` (as user it read days-old `~/.cache/libdnf5`); offline (exit 1) → `--cacheonly`. Rows under
  "Obsoleting packages" are not updates. New query first stops a busy one (`running = true` on a busy Process delivers
  old rows). quickshell excluded on lionheartp copr (`dnf.sh` setopt; Upgrade all installed its build). Install /
  remove / upgrade: Ghostty via `asahi-launch-tui`, `ASAHI_TUI_WAIT=1` (`--wait-after-command`: result stays
  readable). Upgrade asks and downloads first, then installs exactly that set (`dnf -C upgrade -y`) under the sleep
  block: an unanswered question inside it kept a shut laptop awake. Crashing query still prints `{error, packages: []}` (EXIT trap). Test: `asahi/bin/asahi_pkg_test.sh`.
  `dnf.sh` brings node + luac (for `make test-asahi`). After an upgrade (tui-upgrade,
  tui-flatpak-update, the `update` autoload) `qs ipc call updates refresh` re-checks at once (the icon stayed lit up to
  30 min). Flatpaks (idea: hyprconf): `updates` appends `flatpak
  remote-ls --updates` rows (`source: flatpak`, offline `--cached`), the bar's 30-min check counts them, the pane
  sends Flatpak rows to `tui-flatpak-update` and Upgrade all runs `flatpak update` after dnf. Grok Bot = Cursor's AppImage feed (`grokbot.sh`; icons linked
  into `~/.local/share/icons` for `BarHost`). zsh `update` (round 6): dnf under `systemd-inhibit --what=sleep`, **no
  `autoremove -y`** (it took pactl 16 Nov and linux-firmware 30 Nov unasked): `dnf repoquery --unneeded` names go to the
  summary ("Kept N unneeded … · sudo dnf autoremove"); a replaced Hyprland gets `Hyprland --verify-config` at once
  (`upd_desktop`: "config ok · runs from the next login" or the file:line to fix), a replaced Quickshell a restart hint.
  A replaced qt6-qtbase / qt6-qtdeclarative (Quickshell's private Qt API) runs `quickshell --private-check-compat` (exit 1 +
  a red line when built Qt ≠ installed Qt, silent 0 otherwise; no display, no config): "needs a rebuild" on 1, else a
  restart hint unless Quickshell itself changed (idea: end4).
  `--verify-config` fires `config.reloaded` (asahi-hdmi sync ×7, clamshell apply, …): the check runs with
  `ASAHI_VERIFY=1` (monitors.lua's hook returns) and without `HYPRLAND_INSTANCE_SIGNATURE` — never run it bare.
- **Thunar right-click actions** = `asahi/Thunar/uca.xml` (symlinked; Thunar reads it at start: `thunar -q`, the next
  window loads it; its own editor rewrites the repo file). A command runs through `/bin/sh -c`; `%%` is a literal
  percent (`${f%%.*}`); field codes arrive shell-quoted, so never inside quotes (`"%n.zip"` named the file
  `'name'.zip`);
  the working directory is the first item's folder, on the folder background the folder itself. Keep the `unique-id`s
  (shortcuts in `accels.scm` hang on them). Extract here / Compress to .zip = `asahi-archive` (never overwrites: a taken
  name gets " 2"; a zipped folder comes out as that folder, not a folder in a folder; failure = one card with the
  tool's last line; `bsdtar --passphrase <dummy>` makes an encrypted zip fail at once ("Password-protected archives
  are not supported") — bare, bsdtar asks on Thunar's terminal and hangs, or 10 000 times in a row with none; test
  `asahi_archive_test.sh`, which also lints the XML for quoted field codes). Progress + Cancel (his asks 2026-12-04): a
  job longer than 1 s = one toast with the bar (`value` hint) and a Cancel button, updated in place once a second, then
  its result; percent = bytes the tool has read (`/proc/<pid>/io` rchar) of the input size — works for `zip` and every
  `bsdtar` format without parsing output. The toast is born from `notify-send -w -A cancel=Cancel` (coproc, read through
  a dup `exec {fd}<&"${BAR[0]}"`: bash closes BAR[0] when it reaps the coproc, an unread "cancel" with it): it prints
  "cancel" on the click (the tool is killed; Extract removes its folder and leaves the rest of the selection alone,
  `zip` removes its own temp file) and ends when the toast closes — a dismissed bar gets no more updates (a replace of
  a gone id makes a new toast each second), its result still comes. Updates go through `gdbus … Notify` and carry the
  action again: a replace without it drops the button, and `notify-send -A` waits on every call. Bar and result are
  `transient` (a cancelled bar stayed in the history as "Extracting …"); an error closes the bar and is its own card
  (kept in the history). Super+comma on the bar = Cancel (its one button).
  "Browse backups of this" → IPC `launcher backupAt <path>` → `openBackupAt` (BackupPane takes `backupStartPath` once).
  Testing the real menu in a nested session: give Thunar its own `XDG_RUNTIME_DIR` (+ absolute `WAYLAND_DISPLAY`), else
  that entry's `qs ipc --any-display` opens the live launcher (it did, 2026-12-04).
- **Encrypted USB drives** (round 6, omarchy #20099): Storage pane rows of a `crypto_LUKS` partition read "Encrypted" +
  Unlock → passphrase field in the row → `asahi-usb-storage unlock <part>` (passphrase on stdin, `udisksctl unlock
  --key-file /dev/stdin`, never argv), then the cleartext device mounts; Lock / Eject lock it again; a wrong passphrase
  keeps the field (cleared) + the pane's red line. Every action runs in `LauncherWindow.usbAction`, not in the pane (a
  tile switch destroys the pane and killed an eject between unmount and power-off); a failure nobody sees = a "Storage"
  card. Test: `asahi/bin/asahi_usb_storage_test.sh`.
- **Wallpaper**: one picker, `WallpaperManager` (Super+Shift+W); `ipc: "wallpaper"` + `wallpaper: true` in
  `quickDeckHidden` (not a Quick tile; search finds it). `WallpaperCarousel`: ←/→, Ctrl+h/l, wheel select; ⏎ applies,
  Esc restores. Live preview **opt-in** (`WallpaperService.liveMode`, default off; Shift / Shift+←/→ / Live chip);
  ignore bare Shift in the search field. Live previews never reach hyprpaper (the picker plays the slanted cut, then the Bottom layer does); applies
  = one queued `apply`. Wheel accumulates to 120. Colors: cached thumbs → `wallpaper_colors.js`; filter
  `WallpaperService.arranged(query)`. Test: `wallpaper_colors_test.js`. ⏎ holds the picker for the cut
  (`holdForCut` → `WallpaperService.introHold`: the intro clip starts when the picker is gone, its first second used to
  play under it; `introHold` = the picker's output name, "" = none: the other outputs show their own cut meanwhile).
  `SlantCut.arrive` for the picture already sweeping goes on; it restarted from zero.
- **Background intros** (omarchy): `modules/wallpaper/WallpaperIntro.qml` plays `<wallpaper dir>/intros/<stem>.mp4`
  once on every output (one `MediaPlayer` per output; Bottom layer `asahi-wall-intro`, above hyprpaper, below windows;
  muted; span on = each output its slice of one canvas, `wallpaper_intro_geom.js`, node-tested against
  `asahi-wallpaper-span` crops), then fades out over the last 420 ms onto the still (hyprpaper keeps the still
  throughout). Until playback position leaves 0 its window shows a **cover**: the clip's first frame
  (`~/.cache/asahi/wallpaper-intro/<stem>.png`, extracted on scan; a local `Image`, decoded synchronously in `arm()`, so
  the window's first buffer has it). Why: nothing presents while the lock holds the session, unlock shows what was on
  screen when the lock engaged; the cover makes that frame 0 whatever the decoder holds. `play` runs from
  `onMediaStatusChanged` (`kick`), never from a `ready` binding: that binding looped, Qt dropped it, and `pause()`
  on the new source held the cover on frame 0 (2026-11-09, switching wallpapers). The kick is deferred
  (`Qt.callLater`): `setSource()` first stops the old clip (Loaded + Stopped at 0, `go` still true), a kick inside it
  `play()`s the clip being replaced, `playbackState` stays Playing and the next clip never starts — frame 0 held until
  the failsafe on every wallpaper change after a finished intro or during one (2026-11-10; offscreen harness:
  `qml` + `QT_QPA_PLATFORM=offscreen` around the verbatim player block; unlock was fine, the hold's `pause()` resyncs). The flash he saw (2026-11-09)
  was the old hyprlock's grey fade-out + a late `play`; a stale-buffer flash did not reproduce nested.
  `asahi-lock`: `wallpaperIntro arm` → polls `ready` (each output swapped the cover twice:
  `cover.Window.window` `frameSwapped`; ≤ ~0.4 s; each call under `timeout 1`: a hung qs
  must not stop the lock) → the lock → `play` on its `Unlocked, exiting!` line (printed when PAM says yes, before the
  lift-off), again at its exit (no-op: once per arm, `played`); go after `unlockDelayMs` 400, so the clip starts
  moving while the lock lifts off its first frame.
  `FrameAnimation` is no "window rendered" signal (the animation driver falls back to a timer). 15 s failsafe ends a
  stalled clip (a held arm has none: `asahi-lock`'s EXIT trap calls `play` on every exit — unlock, out of retries,
  the TTY escape's pkill). `ready` live 2026-11-10: false, false, true ~220 ms after `arm` (the cover png loads
  synchronously; no cover = no wait); a static cover swaps once per `update()`, so `onFrameSwapped` asks for the second
  (a re-arm of a held cover stayed not ready for all 10 polls).
  qs log: `intro: arm` / `play` / `video on <output>`. IPC via `qs -c remix ipc --any-display`
  (Hyprland-spawned callers lack the shell's `QT_QPA_PLATFORM`). Triggers: login once per boot
  (`$XDG_RUNTIME_DIR/asahi-wallpaper-intro-boot`), `WallpaperService.wallpaperSet` (picker, Super+B), every unlock.
  The lock's background = `lock-screen` link → the clip's first frame (`WallpaperService.linkLockScreen`; the still
  without a clip), so unlock plays forward (eyes open). **Animated wallpapers only** (2026-11-09): `~/Pictures/wallpaper`
  = omarchy theme intros' end stills (`<theme>-<bg>`) + `intros/<theme>-<stem>.mp4`, **hand-picked** (his call
  2026-11-28: the dotfiles only point at the folder; no omarchy fetch, no conversion): `comp_asahi_wallpapers` just
  seeds the first-run wallpaper. A still with an intro is never kept twice (a plain copy showed up as a second, static
  entry in the picker). The old still collection (mylinuxforwork checkout) was moved once to
  `~/Pictures/wallpaper-backup`. Picker centre window loops its clip muted only while the picker is shown
  (`WallpaperCarousel` `Video`, `playing`: hidden, it kept decoding at ~50 % of a core; `WallpaperService.introClip`).
  Decode: QtMultimedia → ffmpeg-free (H.264 via OpenH264 in software; VP9 in hardware, see Intro codecs);
  ffmpeg-free cannot *encode* H.264 (`libopenh264` can). No clip = nothing happens. qs hot reload can miss a file
  replaced by rename (2026-11-09, 2026-12-04; no "Reloading configuration" in its log): the reload then waits for the
  next create / delete in that file's folder (`touch x; rm x` there), else restart qs (Super+Ctrl+Alt+W).
  **Rejected 2026-11-18** (built and taken out the same day, his words: "do not play video over my windows", "no
  blurred background"): an unlock mode with the clip on the Overlay layer above windows and bar (windows dissolving
  into it at lock, click to skip, the desktop opening out of its end in a soft circle from the Touch ID orb, or out
  of a blur into a frosted desktop) and a blurred / saturated first frame as the lock's background. The intro is the
  desktop background on unlock exactly as on a fresh wallpaper pick: Bottom layer, behind the windows; the lock shows
  the sharp first frame.
- **Intro codecs** (2026-11-27): ffmpeg-free's only H.264 decoder is openh264 (software, ≤ level 5.2): omarchy's
  2026-11 x264 re-encodes are level 6.0 → every frame "DecodeFrame failed", no intro. The intros in the folder were
  relabelled once by hand (`ffmpeg -i in.mp4 -c copy -bsf:v h264_metadata=level=5.2 out.mp4`, lossless, decodes clean;
  a newly added omarchy intro needs the same); frames over 5.2's size cap (3840x2720,
  e.g. omarchy's hackerman / ristretto loops) cannot be decoded at all. VP9 decodes on the AVD over VA-API
  (libva-v4l2-request): ~3 % of a core in qs vs ~67 % for the same clip via openh264. AV1 is no option: Qt picks
  ffmpeg's hw-only `av1` decoder (not dav1d), spins at 172 % with no picture.
  **Rejected 2026-11-28**: omarchy v4.6 background loops (clip repeating behind the windows after the intro; built,
  AC / idle / lock / fullscreen gated, VP9) — his words: "I really don't want the background to keep moving".
- **Wallpaper span** (idea: omarchy-wallpaper-cutter): `asahi-wallpaper-span` cuts the wallpaper across the live
  layout (logical px; slices in `~/.cache/asahi/wallpaper-span/`, only live set kept). Bezel `gap`: one value, all
  seams. EDID mm unused (LG reports 700x400). hyprpaper keeps per-monitor entries over the `,path` wildcard — every set
  (`apply` / `sync`) names each output; all `WallpaperService` desktop sets go through the script. `sync` (no-op, no
  state write if already shown) runs on `WallpaperService.screenLayout` changes, shell start, after Super+Ctrl+Alt+P
  (hyprpaper starts on `~/.local/state/asahi/lock-wallpaper`; no slideshow). One output: no cut, `outputs` cleared.
  Slices written to `.tmp`, renamed. Span switch in Monitors pane. Picker previews stay uncut. Test:
  `asahi/bin/asahi_wallpaper_span_test.py`.
- **Autotheme**: Hyprland has no portal Settings — `portals.conf` pins Settings to gtk. Flavours
  `source content vibrant calm mono` + by hue `expressive warm cool pastel` (`FLAVORS` = source of truth; saturation = fraction of gamut room, never a
  multiplier). ANSI / named colors stay in their hue family (`HUES`, `_family_hue`; red/orange lean less: critical vs
  warning); text ladders WCAG (subtext0 ≥ 4.5:1 on base, text on accent = crust). Bare run keeps saved flavour
  (colors.json `variant`), prefers `quickshell/wallpaper.conf`; runs hold `asahi-theme/.lock`. Writes
  `~/.local/state/asahi-theme/`. GTK ini is a real file, not a symlink. Unset portal `0` = light. Live: Ghostty
  `reload-config`, Quickshell `FileView`, Hyprland borders, btop SIGUSR2, Firefox, Claude Code
  (`~/.claude/themes/asahi.json`, omarchy's 38-role template, hot-reloaded; picked once per machine with `/theme` →
  custom:asahi: settings.json is never written, his is shared with macOS via Nextcloud). **GTK3 never repaints live** — do
  not add watchers. It reads gtk.css once per process: a run quits a window-less `Thunar --daemon` (D-Bus activated,
  it outlived theme runs for days; any Thunar window keeps it: `thunar -q` kills windows and jobs). Tests:
  `asahi/theme/tests/` (`test_palette.py`, `test_apply.py`), `asahi/theme/smoke_test.sh`
  (no arg = saved state, rewrites live state unchanged; not in `make test-asahi`).
- **Flatpak GL**: `aurora-flatpak-gl` (dnf.sh, Aurora only) = system `GL.aurora`; it serves `--user` Flatpaks too
  (Flathub's GL.default has no `aurora_dri.so`). mpv `hwdec=vaapi-copy` (AVD VA-API; ffmpeg-free decodes VP9 only;
  `libva-v4l2-request-avd` + `avd-fw`: `aurora-platform(-core)` requires them, dnf.sh names them too; without the driver
  mpv falls back to software).
- **Firefox (Flathub flatpak)**: addon signing enforced (`MOZ_REQUIRE_SIGNING`), so live theme = signed AMO
  **CaelestiaFox** (`caelestiafox@caelestia.org`) + native host `caelestiafox` = `asahi-firefox-theme` (streams
  `firefox.json` from `write_firefox_scheme`; ignore Firefox's args). Sandbox can't run host scripts:
  `xdg-native-messaging-proxy` (dnf) + `flatpak override --talk-name=org.freedesktop.NativeMessagingProxy`; host
  manifest in `~/.config/mozilla/native-messaging-hosts/`. `asahi/firefox/user.js` **symlinked** into the profile
  (`~/.var/app/org.mozilla.firefox/config/mozilla/firefox/`; `flatpak override --filesystem=$DOTFILES/asahi/firefox:ro`,
  sandbox sees nothing else of `$DOTFILES`); sets `widget.use-xdg-desktop-portal.native-messaging-proxy = 1`.
  `BROWSER=org.mozilla.firefox` (needs `~/.local/share/flatpak/exports/bin` on PATH). Test:
  `asahi/bin/asahi_firefox_theme_test.sh`.
- **Spell check = English + German everywhere**: flatpak `languages en;de` (`dnf.sh`; old installs: `flatpak update` the
  `.Locale` refs), else sandbox `de_DE.dic` dangles. Host `hunspell-de` (Thunderbird links `/usr/share/hunspell`,
  Sonnet). Firefox + Thunderbird `spellchecker.dictionary` `en-US,de-DE` (user.js; per-site picks in
  `content-prefs.sqlite`). nvim: one language, `<Space>ts` cycles en_us → de → off.
- **Firefox wake locks**: flatpak override `MOZ_WAKE_LOCK_TYPE=WaylandIdleInhibit` (`comp_asahi_desktop`). Default
  portal path (gtk → `org.freedesktop.ScreenSaver.Inhibit`) stays open without media: hypridle skips every listener
  (idle.log silent). Wayland inhibitors die with the window (`inhibitingIdle` in `hyprctl clients`). Find D-Bus ones:
  `busctl --user tree org.freedesktop.impl.portal.desktop.gtk` (`request/<sender>/t/*`; owner
  `busctl --user status :1.N`), release `busctl --user call … org.freedesktop.impl.portal.Request Close`. Verify:
  `MOZ_LOG=LinuxWakeLock:5,sync`.
- **sshd**: Aurora's preset disables `sshd.service` / `.socket`; we still mask `sshd.service` + `sshd.socket` + systemd-ssh-generator's
  `sshd-unix-local.socket` (`/run/ssh-unix-local/socket` is 0666), drop firewalld's `ssh` service (`asahi-sshd`).
  Re-check after a release upgrade. Kernel hardening sysctls (`asahi/sysctl.d/99-asahi-hardening.conf`): Fedora's
  defaults the Aurora kernel lacks (unprivileged BPF off, `legacy_tiocsti` 0). `90-asahi-inotify.conf`:
  `max_user_instances` 128 → 1024 (49 in use; running out takes the session D-Bus down; idea: Gren-95). AsahiLocker's `luks-fetch-cache.timer`
  (root `luksDump` of every LUKS disk, USB too, for fastfetch) is disabled by `asahi-system`.
- **Notification images**: `localImage()` only `image://icon/`/`file:`/`/…`; never `image://qsimage/` (history outlives
  the object: empty box). Image data shows on live toasts only (`liveImage`): the shown toast grabs its tile once
  (`cacheImage`; a hidden window grabs nothing: retried when it shows) into `~/.cache/asahi/notify-img/` (0700) and the
  history entry points at that file; files no entry names go at load / sheet close (1 min grace for a grab in flight).
  Never `?path=` (icon provider reads that file), never `/proc`, `/sys`,
  `/dev` — also as `image://icon//…` and as an absolute app icon (QIcon opens a path as a file) (resolve `..` /
  %-escapes first; a FIFO froze the shell; one elsewhere, e.g. `/tmp`, still blocks: no stat from QML, local processes
  only). `appLabel()`: desktop entry Name fallback (Firefox / Ghostty send none). `stripMarkup` drops known tags only
  (`Jane <jane@…>`, `<a.smith@…>` are text: a tag name ends at a space, `/` or `>`); summary `Text.PlainText`. Body
  markup + hyperlinks are on: the body is `NotificationModel.richBody` StyledText (b/i/u/s, br, `<a href>` passing
  `safeHttpUrl`, which also refuses loopback names: `*.localhost`, `localhost.localdomain`; no img; unknown tags stay
  text, same tag-name rule: `<s.mueller@…>` is no `<s>`; tags read from the raw body, entities decoded only in text /
  href, so an escaped `&lt;b&gt;` stays text; lookups by own key: `<constructor>`; ports of omarchy 4.5
  Markup/Security.js; test `notification_model_test.js`). A body without a rich copy (history with codes, old entries)
  is plain already: `textRich` escapes it, never parses it again (that turned an escaped `&lt;b&gt;` into bold).
- **Toasts** (omarchy 4.5 decks): one deck per sender (`group` = `appLabel` lowercased), collapsed = front card + 2
  slivers (10 px peek, 3.5 % shrink, back cards at the front card's height, content hidden, also while leaving); hover
  opens the deck under the pointer (imperative `HoverHandler`: a binding looped through the layout), pauses every
  countdown (one shared 250 ms `toastTick`, remainders kept) and holds arrivals in `held` (30 s cap); a lower deck opens
  only if it stays under the pointer (opening it collapses the one above); an open deck that lost its last card closes
  next tick (`dropStaleDeck`, deferred: openDeck feeds deckLayout). Max 4 decks, 5 cards a deck (a spread deck must fit
  the laptop; rest expire). Top-right under the bar: anchors top+bottom, fixed width, `mask: Region { item: deckArea }`
  (the surface never resizes; its top edge is the bar floor, so cards drop out from under the bar), `ExclusionMode.Normal`
  + zone 0; pinned to the monitor focused at the first card until empty. Layer popups draw above the overlay layer: a
  right bar popup (`setPopupSide`) sends them top-left; hidden, countdowns paused, while the sheet is open (it masks
  codes: the code toast is back to copy once it closes); opening it clears `openDeck` (the unmapped window sends no
  hover-leave: held cards waited). Repeater over `ScriptModel { objectProp: "key" }` (entry swaps keep delegates), y
  from `Model.layout` + Behaviors; a delegate's Behaviors already animate in `onCompleted`: landing spot as the initial
  value, `settled` next tick (`Qt.callLater`), height Behavior off until then (76 px guess); each closing card stays
  220–320 ms (a 100 ms poll) from its own start (`leaving` holds the time: one restarted timer never fired under a
  flood) and rises 24 px. Animate `fade`, not `opacity` (swipe binds it).
  Two-finger swipe = `WheelHandler` on the card (toasts + history), released on `ScrollEnd`. Wayland tags every wheel
  event with the seat's one pointer device (`acceptedDevices` cannot tell the trackpad): fingers = `pixelDelta`. A
  clipped item gets no events once its transform slid it from under the pointer: the card unclips while dragging and
  the handler takes a `margin`.
  Bar popups + toasts need `Style.popupBorder` (vanished on dark windows). No pulse on critical cards.
- **Notification objects**: shown and held toasts are tracked (`refs[key]`, a plain map): `closed` removes the card; a
  replaces_id update changes the object in place, one signal per property (summary, body, actions, urgency, image,
  timeout): rebuilt once next tick (`updating`). Our close calls `expire()` (timeout, overflow, a superseded copy) /
  `dismiss()` (you); `release` drops the ref first, so the echoed `closed` is ignored. `keepOnReload: false` (a reload
  re-emitted them: duplicate history). Buttons on live toasts only: codes (`detectCodes`, omarchy Detect.js; a keyword
  naming a 1–3 digit number, "exit code 2", opens no window; `#4821` is no code) → `wl-copy --sensitive` on stdin,
  cleared after 60 s if still there; sender actions minus `default` and settings; labels are sender text (`MenuPill` is
  PlainText: AutoText fetched an `<img>`), cut at 24 chars (Flow cannot wrap one wide pill). No "Open" pill (rejected:
  an invented label for an unlabelled action, ahead of the real ones): a click on a live card runs the sender's
  `default` action (spec: the click), then raises the sender: Quickshell sends no xdg-activation token, so the app's own
  present() fails (Ghostty: refused by its `focus_on_activate = false`, only `urgent`; Firefox: no token to ask with) —
  focus the window that turns urgent within 500 ms if its appId (`Hyprland.toplevels` `wayland.appId`) is the sender's,
  else the most recent window of the class (the rawEvent Connections only listens while a raise waits). Without a
  `default` (and on history cards) a click focuses the sender's most recent window by class (never-focused
  `focusHistoryID` -1 last). A toast goes either way; no other action runs from a click. History masks codes
  (`maskCodes`: the code tokens only, a false hit loses a number, not the message; no image). A capitalised "Code"
  after a possessive / article / login word ("Your Code:", "Ihr Code lautet") is no product name ("VS Code"); German
  compounds (Bestätigungs-, Sicherheits-, Anmeldecode …) and TAN (capitals: "Mr Tan" is a name) open a window. Under
  Do Not Disturb a card toasts, silently, only with an unambiguous login phrase (`isLoginCode`: verification, OTP, 2FA,
  login code, "your code" / "Ihr Code" only right before the code, German compounds …; not "confirm" / "(your) code
  review"), like `screenshot` and one-at-a-time "Asahi Battery". An identical repeat of a live card = ×N (one history
  entry, fresh timer; the card comes to the front, in place while a deck is open); repeats within 100 ms dropped,
  unless the sender closed the first. `expire` is ms (raw `notify-send -t`). A sender with `-A` must not pass `-t`:
  notify-send stops listening at its own timeout while the card pauses on hover (`asahi-cmd-screenshot` Open/Annotate
  waits under `setsid -f`).
- **Notification sheet**: history `~/.local/state/asahi/notifications.json` (0600, non-atomic writes keep the mode),
  never written on load; holds Do Not Disturb (a QML save reloads qs). History cards cut at 3 lines get "more" / "less"
  (idea: Ryoku). The sound honours the spec's `suppress-sound` hint (Signal / Telegram play their own; the card still
  shows). Trash = two clicks within 3 s (stray click wiped
  all). Super+comma `act` (click / one button / dismiss); Super+Alt+comma `dismissOne`; Super+Shift+comma
  `dismissAll` also clears the saved list (so does IPC `clear`).
  Sheet and bar popups close each other; sheet focus grab arms 200 ms late (an unmapping popup clears it); the bell click
  ending the grab is ignored; the launcher closes the sheet (grab kept its keys). `historyGroups` built only while open
  (day labels fresh past midnight). shell.qml id is `notifCenter` — `notificationCenter: notificationCenter` self-binds
  to null.
- **`set -o pipefail` + `grep -q`**: `cmd | grep -q x` can read "no" on a match (grep leaves, `cmd` dies of SIGPIPE; 200 of 200
  with a long output): `cmd | grep x >/dev/null` (GNU grep then reads to the end), or a here-string.
- **bash 5.3 / trailing `&&`**: EXIT trap or function ending in `[[ -n $x ]] && …` returns 1 when `$x` is empty;
  `set -e` then kills the script (`asahi-network` lost JSON). End traps on `|| true` / `if`; optional tail lines in `if`
  blocks. Interactive zsh helpers without `set -e` are fine.
- **Apple HID race**: dockchannel-hid binds `hid-generic` first; `asahi/dracut.conf.d/10-asahi-hid.conf` force-loads
  `hid_apple` + `hid_magicmouse` (a module on Aurora, built in on Fedora Asahi). Verify `/sys/bus/hid/drivers/` +
  `readlink -f /sys/bus/hid/devices/*/driver`. Live trackpad recovery:
  `sudo udevadm trigger --action=add /dev/input/eventN` (input node, not drm).
- **Volume keys**: `asahi-media-control output-volume raise|lower|+1|-1` (and Media pane slider) unmutes the sink **only
  if muted** (`unmute_if_muted`; unconditional `set-mute 0` clicked the speakers); never unmutes the mic. Media keys
  (round 6, omarchy #19556): `playerctl next|previous|play-pause`, then `ipc call nowplaying key <action>`: the
  now-playing card (his ask: one card, one switch with the track-change card; any player here; kicker "Now playing" /
  "Playing" / "Paused"; toast corner, under a live deck on its screen, never the bottom OSD and never the history)
  waits ≤ 3 s for the player's new title (Chromium blanks MPRIS 200–400 ms between tracks); a change that landed
  < 1 s before the IPC counts. Inside `onTrackKeyChanged` read
  `Players.active.trackTitle` and show on `Qt.callLater`: the sibling `Players.title` binding has not caught up there. Launcher
  Logout / Restart / Shutdown: `confirm: true` (Data.js), second Enter within 3 s runs; they (and Restart into macOS)
  go through `asahi-session logout|reboot|reboot-macos|poweroff` (reboot-macos arms the one-shot macOS boot,
  `pkexec asahi-bless --set-boot-macos --next`, only once the windows are gone: armed first, a cancelled reboot left it
  set and the next reboot landed in macOS; a dismissed polkit prompt or a refused reboot / poweroff ends in a
  critical card — the windows are closed by then): every window closed first, ≤ 8 s wait, so apps save their state
  (Logout was `hl.dsp.exit()` straight away); one left open (an unsaved-changes dialog) cancels with a card naming it
  (idea: omarchy-system; test `asahi_session_test.sh`). Reboot / power-off then fade every screen to black + the Aurora
  Plymouth logo (`modules/system/ShutdownCover.qml`, IPC `shutdown fade|lift`, 0.4 s, logo once black: its PNG is an opaque
  square; Plymouth's size + spot: 256 device px on eDP, 128 on externals; layer `asahi-shutdown` no_anim; 2026-12-01, idea:
  omarchy ShutdownCover); a refused one lifts it before its card, 15 s failsafe; the test fakes `qs` (never the live
  screen). The OSD also shows any default-sink volume / mute change from
  elsewhere (headset buttons, apps, the bar wheel; `Osd.qml` bound to `Pipewire.defaultAudioSink`, a new sink only
  sets the baseline, taken once the node is `ready` — before binding it reads volume 0 and the real value arriving
  showed a card at every shell start / output switch; a device route's volume (headphones, HDMI, BT) can come after
  `ready`, so a sink's first 1.5 s only move the baseline; quiet while the launcher is open; keys still ask over IPC for feedback at 0 / 100 %).
- **Audio**: Aurora ships the stack (`aurora-audio`, keeps the `/usr/share/asahi-audio` paths) — don't port omarchy's
  Apple audio.sh. RT check is the **thread**: `ps -eLo comm,rtprio,cls | grep data-loop` → `20 RR`. Mic
  `effect_output.j414-mic` is MONO since aurora-audio 4.1-5 (old asahi-audio: 1ch `AUX0`, stereo recorders left only;
  our relabel filter `asahi-mic.conf` / `asahi_mic` is gone, the installer drops its link). Never override the audio
  package's node scripts (a `software-dsp.lua` overlay hung WirePlumber). The unplugged "Built-in Audio Headphones"
  sink is always listed (never default: no available route). speakersafetyd restarts "hot" (Aurora
  `50-aurora-warm-restart.conf`: attenuated until its model cools). 96 kHz playback can lock speakersafetyd
  (`Speaker volumes locked`): `sudo systemctl reset-failed speakersafetyd && sudo systemctl start speakersafetyd`.
- **Trackpad clicks** (haptics): Aurora plays the click from the host (`hid_magicmouse haptic_press`, set to `Y` by
  `64-aurora-trackpad-clicks.rules` on add / bind only). A click during an aborted suspend entry fails its waveform
  with `-16`; the driver then logs `click waveform failed (-16); returning click feedback to the firmware`, flips
  `haptic_press` to `N` and nothing turns it back on (2026-11-18 12:18: the click felt dead / different until
  re-armed). Check `cat /sys/module/hid_magicmouse/parameters/haptic_press`, `journalctl -k | grep magicmouse`; re-arm
  `echo Y | sudo tee /sys/module/hid_magicmouse/parameters/haptic_press` (or reboot). No guard of ours yet (would be a
  root system-sleep hook writing `Y` after every resume).
- **Trackpad**: `tap_to_click = false` (macOS default; his call 2026-12-10: taps misclicked). No touchpad toggle. 3 fingers sideways = workspace, 4 = the focused window
  goes along (`general.lua`); floating windows snap to edges / each other (`general.snap`).
  Pointer feel = `hl.device` curve on `apple-mtp-multi-touch`
  in `input.lua` = macOS's fitted curve (omarchy #19647); custom points take **raw** device units/ms (98.65 / mm), not
  1000 dpi — a hand curve read as 1000 dpi ran 2.4× macOS at slow speed (libinput ignores `sensitivity` under a custom profile). `hyprctl reload` does **not** reset a device —
  keep the explicit rule, else a bad `hyprctl eval 'hl.device({…})'` survives till reboot; `hl.device` checks names, not
  values. Ghostty `scroll_touchpad = 0.2` rule in `rules.lua` is also the global factor — keep it. DWT: Hyprland default
  + stock `50-system-apple.quirks` — no local quirk.
- **Bluetooth off**: `asahi-bluetooth-power`: `bluetoothctl power off` (blocks until BlueZ confirms), then
  `rfkill block` — blocking a live BCM43xx radio can wedge it until reboot.
- **Airplane mode**: `asahi-airplane on|off|toggle|status` (launcher action): `on` saves each radio type's soft block to
  `$XDG_RUNTIME_DIR/asahi-airplane`, Bluetooth down through `asahi-bluetooth-power off` (above), then `rfkill block all`;
  `off` unblocks only what was on (nothing saved: all), Bluetooth last. On = every rfkill device blocked, however it got
  there (panes, a reboot: systemd-rfkill keeps blocks): `BarData.airplane` from one `rfkill event` child (no polling; a
  radio's removal keeps the state) →
  the network glyph turns into a plane, Bluetooth hides (a cable keeps both), Osd mode card. Test:
  `asahi/bin/asahi_airplane_test.sh` (fake rfkill + bluetoothctl: never the real radios).
- **Bluetooth monitor** (port of uBruckhaus/omarchy-bluetooth-monitor): `asahi-bluetooth-monitor` (stdlib Python), one
  long-lived child of `services/BtMonitor.qml`; sole writer of `~/.local/state/asahi/bluetooth-monitor.json`. HID++ over
  hidraw: long-only nodes get long reports. Rescans on `upower --monitor` peripheral lines (not laptop battery / AC),
  HID++ `0x41`, a failing node, commands, else a timer (pane resets `paneOpen` on destruction: a Loader drop skips the
  Binding restore). Receiver nodes carry every DJ input report: sit out 1 s after an unannounced wake-up. HID++ settings
  per wpid reapplied on first sighting and when a gone device answers. Short HID++ replies zero-pad to long (cut pairing
  register = empty slot). Validated: stdin size, JSON booleans, regular own state file; bad DPI (never snapped) /
  SmartShift mode refused. hidraw denied → UPower `hidpp_battery` rows stand in. Cabled UPower battery = `usb` via sysfs
  (upstream: wireless). No device hiding (little use, much UI). Strings `services/bt_i18n.js`: English + German only.
  hidraw is root-only: "Allow access" → `pkexec /usr/local/libexec/asahi-logitech-access` (root-owned installer copy) writes
  `/etc/udev/rules.d/42-asahi-logitech-hidraw.rules` (`KERNELS=="0003:046D:*"` / `0005:046D:*` → uaccess; opt-in, not in
  installer; revoke: replug or `setfacl -b`). Pane scan = `bluetoothctl --timeout 300 scan on` (BlueZ ends discovery
  with its client), restarted after 5 s without `Discovering` (with `--timeout` it never exits on a failed
  StartDiscovery). Connected headset / speaker → `Pipewire.preferredDefaultAudioSink`. Backspace: `handleBackspace` hook
  in LauncherWindow (only this pane). Tests: `asahi/bin/asahi_bluetooth_monitor_test.py`, `services/bt_monitor_test.js`,
  `services/bt_i18n_test.js`.
- **zram**: only swap. `./install.sh asahi-system` installs zstd (`zram-generator.conf.d`) +
  `sysctl.d/99-asahi-zram.conf`. The desktop's `session-N.scope` never swaps (`systemd/system/session-.scope.d/10-asahi-desktop.conf`: `MemorySwapMax=0`,
  `CPUWeight=500`; next login; apps in `app.slice` still swap). Check: `systemctl show session-N.scope -p MemorySwapMax`.
- **Wi-Fi scans refused**: list shows only the connected AP; kernel
  `brcmf_cfg80211_scan: Scanning suppressed: status (4)`, `CTRL-EVENT-SCAN-FAILED ret=-11`, `nmcli … --rescan yes` still
  exits 0. Cause: a DHCP restart on an active link (Proton VPN's `device-reapply` of `ipv4.routes`): NM sends
  `CRIT_PROTOCOL_START` but `…_STOP` only on activation; brcmfmac clears scan-suppress only on STOP. Fix:
  `nmcli connection up id "<ssid>"` (Proton tunnel survives), not `nmcli device reapply wld0`. Still in Aurora's
  brcmfmac (suppress cleared only by `crit_proto_stop` / link down); the proper fix is kernel-side.
- **Wi-Fi drops on roam**: firmware roam to the same AP's other band (`completed -> associated`, then
  `Authentication with … timed out`, `reason=3 locally_generated=1`, ~1 min of `ASSOC-REJECT status_code=16`).
  Cause: firmware does the 4-way handshake (FWSUP offload); wpa_supplicant ≥ 2.11 (Fedora 2.12: no revert) waits for
  `PORT_AUTHORIZED`, which brcmfmac sends on connect (Grunau, 6fff9de5c5b4) but not in `brcmf_bss_roaming_done`.
  Workaround: `asahi/modprobe.d/asahi-brcmfmac.conf` (`roamoff=1`, comp_asahi_system): wpa_supplicant roams by a fresh
  join (connect path works). Not `feature_disable=0x82000` (FWSUP off broke BCM4387 on WPA2/3 transition, omarchy #7577).
- **Wi-Fi band**: `asahi-wifi-band [status|auto|2.4|5]` pins the profile's band (AP band-steers), reverts if the
  reconnect fails. The card's band pill shows when that SSID is on two bands, or while a band is pinned
  (pinning a band this radio cannot see fails the reconnect for ~20 s). Connected card: `asahi-network`'s tooltip
  (without `--bar` it describes Wi-Fi even with a cable up) + `iw link` (dBm only `^-?[0-9]{1,3}$`). Open, Enhanced
  Open, WEP = public, 802.1X = sign-in; no extra probe. BCM4388
  resume fix (omarchy-mac) not ported: post-resume rejects recover in 6–30 s. Tests:
  `asahi/bin/asahi_wifi_band_test.sh`, `asahi/bin/asahi_network_test.sh`.
- **Captive portals** (omarchy 4.5): `asahi-connectivity.conf` gives NM a plain-HTTP probe (GNOME's documented pair;
  never an HSTS host); `asahi-network` reports the cached state (`full/limited/portal/none/unknown`); the bar chip
  tints (`Style.connectivityColor`: red portal, orange limited); the pane shows Sign-in required/Limited + a
  Sign-into-network pill → `asahi-captive-portal <url>` (flock, C-locale `nmcli check` wait). Round 6 (his pick: the
  default browser): a **new window** of `xdg-settings get default-web-browser` (its entry's Exec minus field codes +
  `--new-window`; Firefox and Chromium take it), found as the new Hyprland client of the entry's class within 10 s,
  floated 900×700 + centred and closed **by address** once full — a window, never the browser process; none found (a tab)
  or no entry (xdg-open) = nothing closes. A second click only xdg-opens the URL. Pane URL == probe URI, test-enforced;
  rescan re-polls, no extra timer.
- **Kernel (Aurora)**: `kernel-aurora-core` (16k pages): USB-C DP alt mode (`typec_displayport`, `phy-apple-atc`,
  appledrm `typec_follow_crtc`), USB4/Thunderbolt, SEP, AVD with `avd-fw`. `asahi-debug` accepts `*asahi*` / `*aurora*`.
  The self-built fairydust kernel (`~/linux-fairydust`, gone) is retired; its local fixes on Aurora: brcmfmac
  `roam_delta` fixed (no `-52`); DCP HPD re-sample on resume and the lit-USB-C-unplug crash reworked (`clear swap timed
  out`, unplug of a powered-off Type-C output ignored) — whether suspend `-22` is gone is untested; AVD runs. Outputs:
  `card1` = DCP (`card1-eDP-1`, `card1-HDMI-A-1`, `card1-DP-1..6`), `card2` = GPU render-only (DRM name `aurora`,
  `62-aurora-gpu-render-only.rules`); no `ddc` link. `userpages 4k` needs `user4k=on` on the cmdline (Aurora's install
  sets it; a manual `kernel-install add` rebuilds the entry from `/etc/kernel/cmdline`).
- **Aurora boot chain**: Stage 1 m1n1 (stock v1.5.2, APFS stub) loads ESP `m1n1/boot.bin` = aura Stage 2 + the board
  DTBs of the **default** kernel (`/boot/dtb` → `dtb-<ver>`) + U-Boot; the kernel gets that DT. Aura hands SEP its
  `local-policy-manifest` via the DTB's `sep` alias and keeps the j414s `fingerprint@0` node; stale DTBs (2026-11-09:
  the old fairydust pin `DTBS=/boot/dtbs/fairydust`) → `apple_sep … 'local-policy-manifest' missing`, `aurora-sep`
  fails after 120 s, `aurora-touchid-setup`: "no Touch ID sensor in its device tree". `update-m1n1` (also kernel-install's
  `15-update-m1n1.install`) refuses while a kernel without `/usr/lib/modules/<v>/dtb-abi` (generation 0: fairydust,
  `kernel-16k`) is installed — and that aborts `kernel-install add` of new kernels (no `/boot/vmlinuz-*`).
  `asahi-system` (before dnf) resets `DTBS="/boot/dtb"`, `UPDATEDEFAULT=yes`, `DEFAULTKERNEL=kernel-aurora-core` (else
  20-grub.install never makes an `.aurora.` kernel the default), 
  and — only when booted into an Aurora kernel (the fallback) — `dnf remove --no-autoremove 'kernel-16k*'`,
  `kernel-install remove` + `rm` of `*fairydust*` (+ `fairydust-typec.conf`), Fedora Asahi leftovers
  (`asahi-platform-metapackage-*`, `asahi-battery`: second charge-limit store), re-runs `kernel-install add` for
  the **newest** Aurora kernel when it lacks a `/boot` image or initramfs (hostonly initramfs; never an older one: every
  add becomes the GRUB default and Stage 2's DTB source — `bootchain.py` `becomes_default`, 20-grub `NEWDEFAULT`), then
  `update-m1n1`. `asahi-scripts` stays (update-m1n1
  mounts the ESP with it). Stock Stage 1 = no `aura-try` trial: boot.bin replaced directly, `boot.bin.old` kept
  (conversion copy `boot.bin.pre-aurora`); worst case swap them on the ESP from macOS. Fresh Aurora install (Aurora
  Stage 1): a new Stage 2 boots once as a trial (`boot.bin.next`), is committed after a good boot, backup =
  `boot.bin.prev` (journal: "committed m1n1/boot.bin.next …; backup boot.bin.prev"). Check:
  `/proc/device-tree/aliases/sep` (`asahi-debug` `stage2-dtb`). Converted, still on a pre-Aurora kernel: `update-m1n1` refuses and `make aurora`
  stops there → boot an Aurora kernel (GRUB) and rerun; if none has a `/boot` image (its `kernel-install add` aborted),
  `sudo M1N1_UPDATE_DISABLED=1 kernel-install add <v> /usr/lib/modules/<v>/vmlinuz` first (update-m1n1 honours the
  variable; the old Stage 2 boots it; dnf will not remove the running kernel).
  Conversion built a `--no-hostonly` initramfs: no `/etc/modprobe.d` (fnmode 3,
  `show_notch` N) until a hostonly rebuild.
- **WM defaults**: `general.lua` `on_focus_under_fullscreen = 1` (window focused under fullscreen takes over).
  Hyprland-default values stay out (`hyprctl descriptions -j`). Window rules match the
  whole class / title; monitor `desc:` is a prefix match (make + model, no serials). Validate keys against
  `/usr/share/hypr/stubs/hl.meta.lua`, then `hyprctl reload && hyprctl configerrors`.
  `Hyprland --verify-config -c asahi/hypr/hyprland.lua` still runs the reload hooks (asahi-hdmi sync,
  monitor-scale/clamshell) against `$HYPRLAND_INSTANCE_SIGNATURE`; `HYPRLAND_INSTANCE_SIGNATURE=none` fails their
  hyprctl calls but `asahi-hdmi sync` still bumps `$XDG_RUNTIME_DIR/asahi-hdmi.gen.<output>` — not during a settle.
  Dispatch: `hyprctl dispatch 'hl.dsp.…({…})'` (legacy `dispatch <name> <args>` dead). Float is its own call; maximized
  refuses resize+pin. Rule `opacity` multiplies with `inactive_opacity` — `opaque = true` for media/PiP/webcam. Capture
  binds must not be `locked` (lock-screen recording kept running after unlock). `suppress_event = "maximize"` for every
  class (self-maximizing apps stay tiled; Super+F still maximizes).
- **asahi/bin**: helpers in `asahi/bin/lib/common.sh`, sourced via
  `$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/lib/common.sh`; sibling paths via that dirname, not
  `$HOME/.dotfiles`. Apps launch via `asahi-launch` (binds, scripts, Hyprland's `launch()`; launcher prefixes `.desktop`
  execs with `uwsm-app --` itself); scripts detach helpers with `setsid`. Reuse its helpers (`on_ac`, `live_pid`, …).
  `components.sh` chmods `asahi/bin/*`, skips `lib/` (a dir) — keep sourced files there.
- **Untrusted text**: a `Text` showing outside strings (titles, SSIDs, BT names, clipboard, file names, notifications)
  sets `textFormat: Text.PlainText`: AutoText renders `<img src=http…>` = remote fetch without a click (omarchy #8397).
  `Menu.MenuChip` labels too (the keep-awake chips name inhibiting apps). Exceptions: the notification body (StyledText
  from `NotificationModel.richBody`, an allowlist; `href` written raw: StyledText keeps `&amp;` in it) and the launcher
  row name with its match marked (`Data.markMatch`: the name escaped, only `<font color>` added; plain when nothing
  matched). PipeWire's `application.icon-name` is used only as a bare name (`^[\w.+-]+$`, Media pane): a URL / path
  would be fetched / opened.
- **Quickshell IPC**: always `qs -c <module> ipc --any-display call …` (test: `asahi_start_quickshell_test.sh`). Without it qs
  matches by the caller's display string: our `QT_QPA_PLATFORM=wayland;xcb` reads `unk`, a terminal / systemd unit has none
  (`wayland`), so scripts there found no shell, and a shell restarted from a terminal answered no Hyprland bind.
- **Quickshell launch**: never `qs -d` (EPIPE/`qFatal` if the parent is gone); `setsid -f qs -n --no-detailed-logs -c <module>`
  (`asahi-restart-quickshell`: kills every qs **but the lock and the restart still** — `pkill -x qs` killed a running
  lock screen; its guard relocked). The still fades once the new `asahi-bar` layer exists (≤ 3 s). `asahi-start-quickshell keep <module>`
  is the parent of each qs and starts it again after a crash signal only (Fedora's build: `Crash Handling: OFF`; SIGSEGV in
  Mesa's `agx_sh*` threads on display changes / resume, 14 from 2026-12-10 to 12-17, none in our code); an exit or kill
  ends it, so does the third crash within a minute. Bar vanished → `asahi-debug` coredumps first. qs reloads on save (log
  `/run/user/$UID/quickshell/by-pid/<pid>/log.log`). `grim` blocks on a DPMS-off output — always `timeout`. zprofile
  unsets Lmod's `BASH_ENV` (13 → 1.2 ms per bash).
- **Polkit**: `modules/system/PolkitAgent.qml` (Quickshell `PolkitAgent`) is the agent (else pkexec / GUI admin
  prompts fail silently); a pkexec shows its command on its own line, "Authorize Claude to run" + the Claude mark when
  `asahi-polkit-requester` finds a claude ancestor or CLAUDECODE=1 on the newest pkexec (a hint, not proof; idea: omarchy
  5318bda; test `asahi_polkit_requester_test.sh`); one card on the focused screen, laid out like the lock screen: the Touch ID orb + its line
  over the password pill. PAM asks for the finger first (system-auth: `pam_fprintd` sufficient before `pam_unix` for
  sudo / polkit-1; 3 tries / 30 s), unless the lid is shut: `asahi-lid-pam` puts `asahi-lid-closed` immediately
  before `pam_fprintd` (the other-service skip becomes success=2, so login still never sees the reader) and the
  card reads the lid per prompt. The gate PAM runs is the root-owned copy `/usr/local/libexec/asahi-lid-closed`, never the
  checkout's: `pam_exec` drops no privileges (euid 0 under sudo and polkit's setuid helper) and runs before any
  authentication, so a user-writable gate = root for any process of his (2026-12-18..21; `asahi-debug` `lid-gate` FAILs on
  it). Same rule for every script root runs unasked (PAM, udev, system units): install a copy, no path into `~`. After a
  change to the script: `./install.sh asahi-touchid`. Only then the password: until `isResponseRequired` the pill is dim and the orb
  tells what happens; a shut lid says "Lid shut · password" instead of offering the finger. Then the orb is a
  lock, "Type your password". PAM's own fingerprint lines show only while the orb has nothing to say.
- **Touch ID (Aurora)**: `apple_sep` module (loaded by `aurora-sep.timer` once root is up) + Aurora libfprint / fprintd
  on `/dev/sep-bio`; needs current Stage 2 DTBs (see Aurora boot chain). `make aurora` runs `comp_asahi_touchid`
  (`./install.sh asahi-touchid`; after the desktop, before doctor: its failures exit 1 and must not block the
  desktop): `sudo aurora-touchid-setup` (per-Mac calibration from the iBoot System Container,
  idempotent), authselect `with-fingerprint`, and `fprintd-enroll -f right-index-finger $USER` on a tty when no finger
  is enrolled; skips (warns) before the reboot onto Aurora DTBs and on Macs without a sensor node. Also installs +
  enables `aurora-fido` (Touch ID as a FIDO2 key: passkeys / WebAuthn, `ssh-keygen -t ecdsa-sk`; pam_u2f would work, not installed;
  only with `/dev/sep-key`: 0.2.0 (2026-11-11) dropped the `sealed` store, enable refuses and a running unit restart-loops
  without it, so the installer disables it there; `aurora-fido status`, `sudo aurora-fido disable [--forget]`).
  `pam_aurora_touchid` (system-auth) re-arms Touch ID after a password; `/etc/aurora/touchid.conf`
  `require_password_after_boot` (password before the first Touch ID, `aurora-touchid-boot`) needs the kernel's Touch ID
  wait ioctl: 7.3.0-58 has it (default `yes`: "waits for the first password since this boot"), and the tty1 login's
  password arms it, so the lock never sees the wait.
  `aurora-sep-ready` turns on authselect `with-fingerprint` (Aurora's vendor `local` profile: sudo, polkit and
  `fingerprint-auth` only; tty1 `login` stays password = keyring unlock).
  The lock runs its own `fingerprint` PAM (`quickshell/lockpam`); the polkit card shows
  PAM's finger prompt (`supplementaryMessage`). Diagnose `aurora-xart status`, `journalctl -u aurora-sep -u
  aurora-sep-ready`; start over `sudo aurora-xart reset-touchid`, reboot, enrol again (it refuses while the keybag works; also after a root
  rollback or reinstall: they bring back an
  older / empty xART owner list, `/var/lib/aurora-sep-xart-owned.bin`, and the guard refuses the Linux records;
  `/usr/share/doc/aurora-sep/XART-SAFETY.md`). Risk (omarchy-mac manual 04-security): the SEP anti-replay state is shared
  with macOS; written wrongly, FileVault macOS cannot unlock → DFU restore (erases); xART guard 1 (M2 default) refuses
  macOS's records (`xart_guard_refusals`, Hardware pane); README tells him to keep a macOS backup. No fprintd restart on
  resume (omarchy's `system-sleep/fprintd-resume`): Aurora's fprintd handles sleep itself, and Aurora's libfprint
  removes the reader while the lid is closed (`Lid closed; removing …`): the lock's fingerprint PAM fails then and is
  re-armed every 5 s until the reader is back.
  **Wedged fprintd** (2026-11-09 13:38 → dead for a day, silently): power key (= the sensor, pressed instead of
  touched) during a polkit / sudo finger prompt → suspend mid-verify → pam_fprintd's Release fails "still busy" →
  fprintd drops the claim but keeps the reader open → every Claim: `Open failed … already been opened` (lock, sudo,
  polkit; `fprintd-verify` shows it). Only a restart clears it: the lock restarts fprintd once after a failed fingerprint run
  (`asahi/polkit/49-asahi-fprintd-restart.rules`, installed by `asahi-touchid`: wheel may restart `fprintd.service`)
  and claims afresh on its next try.
- **Touch ID prompt** (idea: omarchnix's touchid plugin): `modules/system/TouchIdPrompt.qml` = a card under the notch
  while something waits for a finger without a prompt of its own (sudo / su in a terminal, `aurora-fido`: passkeys and
  ssh `ecdsa-sk`, `fprintd-verify`). It and the polkit card show **the lock screen's orb** (2026-11-18, his ask: the
  same display when approving things unlocked): `TouchIdOrb.qml` (glass disc with a hairline ring and the glyph in the
  state's colour; solid disc + `Style.menuOnAccent` glyph once something happens, like the lock's; no glow, no bold
  ring; phases ready / reading / nomatch / retry / match / failed / off) and `TouchIdLine.qml` (bold part in the
  state's tone, muted hint). **Animated here** (2026-11-19, his ask: "Reading", "Approved" etc. in the notch card), as
  the lock screen cannot be: the glyph breathes while it waits; while the finger is read a quarter arc runs round
  inside the rim (`RotationAnimator`, `Shape.CurveRenderer`) and three dots carry a wave; every result lands with a
  pop (disc from 0.86, the new glyph — check, crossed fingerprint — grows in from 0.5, `OutBack`); each new line
  rises in; the card drops out of the notch (and back up), a miss shakes it. Each colour eases once, straight to its
  target (easing the disc toward an easing ink lagged a miss by 0.2 s). Loops run only while `live` (the card is
  shown; test). The model's timer is set per state and aimed 20 ms past `until`: a QML Timer fires up to a frame
  early (seen 24 ms), and with an interval binding the state then outlived its time by a whole period (No match
  2.8 s, the next touch showed no "Reading"). **Real fprintd semantics** (2026-11-19, his report: "no animations whatsoever" on real touches while the IPC feed
  showed them): the model ended a read when `finger-needed` went false, and some drivers drop it as the finger
  lands → Reading for 0 ms, the card gone 450 ms later, the match after it (ignored). Now: a lift or a dropped
  "needed" never ends a read (6 s cap: fprintd sends no lift); a no-match is always `done` and fprintd
  reports a cancelled verify (sudo's Ctrl+C) as one too → a miss only with a finger down (`finger` follows
  `finger-present` in any phase), else the card just goes; after a miss, pam_fprintd's next `start` marks
  `retried` → back to ready, none → "No match · type your password". The card shakes once per miss. Replay test:
  realistic streams in `touchid_model_test.js`. Preview: a copy of `remix/` in `/tmp` + a root with the real
  `TouchIdPrompt` fed a scripted sequence (`card.feed(...)` from a Timer), in a nested Hyprland, `wf-recorder -g` +
  `ffmpeg -vf fps=30` frames. Colours = `Style.vivid` / `vivid2` = the lock's
  accent pair, carried in colors.json (`lock_accent`, `lock_accent2`: `colors_dict`, also in the `--preview`
  JSON; fallback accent / pink). Wording = the lock's (`touchid_model.js` `view()` here, `lock.qml`'s `lock.touch` there: two copies, keep
  them alike): "Touch ID ready", "Reading", "No match · touch again"
  (red), "Not read · touch again" (amber, phase `retry`: no shake), "<why> · type your password" with a crossed
  fingerprint once fprintd gave up (No match / Touch ID locked: red; disconnected / unavailable / password needed:
  amber), "Approved" (green check). Lock screen and polkit draw their own (`suppress`: the `qs -p …/remix/lock.qml`
  process / a `polkit-agent-he*` process alive): the notch card stays hidden (`visible()`), but the state still runs —
  `PolkitAgent` reads it (`touchId: touchIdCard` in shell.qml, kind `polkit`) for its own orb. Feed:
  `asahi-touchid-monitor` (stdlib + gi, `setpriv --pdeathsig`): fprintd's
  device signals are broadcast in 1.94.5 (`g_signal_emit` on the skeleton; upstream master sends them to the claiming client only — an fprintd update would leave the card blind) (`VerifyFingerSelected` = start per try, `finger-present`, `finger-needed`; `VerifyStatus` goes out at once, the properties *after* it from an idle), who asked is guessed from /proc at start (newest own sudo, its terminal's Hyprland window: click
  focuses it; fido: newest ssh / git < 120 s). aurora-fidod's own notification (app name `Touch ID`, "Touch ID to sign in
  to <site>", closed when the request ends) is routed by `NotificationCenter` into the card (no toast / history /
  sound; tracked, else freed at once). State machine `touchid_model.js` (`touchid_model_test.js`, also the wiring;
  monitor: `asahi_touchid_monitor_test.py`). Preview: `qs -c remix ipc --any-display call touchid feed '<event json>'`
  (nested: a root with `TouchIdPrompt` + a copy of `PolkitAgent.qml` whose `PolkitAgent {}` is a fake `QtObject` agent /
  flow — a second polkit agent cannot register; no IPC function named `show`: `qs ipc call` takes it for its own
  subcommand). Never test with a killed `fprintd-verify`: fprintd reported that as `verify-no-match` (may count toward
  the SEP lockout).
- **SSH on Touch ID** (2026-11-11, his pick): `asahi-touchid-ssh` makes `~/.ssh/id_ecdsa_sk` (aurora-fido, one touch,
  no passphrase, not resident: no PIN). `setup HOST…` = create + `authorize` (appends the pubkey over the old key,
  BatchMode) + `default` (Touch ID key before id_ed25519 in `Host *` of the untracked `~/.ssh/config`, backup
  `.bak-touchid`; id_ed25519 out of the running agent: the agent offers its keys first, in the order added) + `test`
  (sk only, no agent: a touch per host). `retire HOST…` drops id_ed25519 from a host's authorized_keys inside a login
  that only the Touch ID key could make. Host names / addresses live only in `~/.ssh/config` and the command line, never
  in the repo; a password / GSSAPI-only host offers no publickey at all: no key works there. id_ed25519 stays the local
  fallback (a host without the new key: passphrase via keychain as before). ForwardAgent hosts: a forwarded sign needs a
  touch here. **Dead since aurora-fido 0.2.0** (sealed store gone, 0.1 credentials refused): the 0.1 key cannot sign ("agent refused operation"); `retire` had locked id_ed25519 out of the hosts → re-add it (`ssh-copy-id`, password); `Host *` PreferredAuthentications ends in password. Kernel 7.3.0-40 has `/dev/sep-key`: new key made 2026-11-17. 0.2 reads the finger in the enclave, no fprintd verify (no monitor `start`): its note alone opens the card (`fidoNote`). A test notification with app name
  `Touch ID` lands in the card, not as a toast. Firefox (Flatpak, `devices=all`) reaches aurora-fido's hidraw (uaccess,
  `ID_SECURITY_TOKEN`; a CTAPHID INIT from inside the sandbox answers); **Proton Pass intercepts WebAuthn** (passkeys
  go to Proton, aurora-fido sees nothing): he keeps it so. `fido2-tools` (asahi-touchid) lists / deletes passkeys.
- **Stay awake**: one flag `$XDG_RUNTIME_DIR/asahi-stay-awake`, owned by `asahi-stay-awake`; hypridle listeners skip
  under it (`asahi-idle` checks `status`). Timed: `until <epoch>` writes the end into the flag (empty = open-ended),
  `status` reads a flag that ran out as off (read-only); only the bar's `expire` (at the end, or at a bar start) drops it
  and restarts hypridle (each listener fires once per idle period: the ones skipped under the flag stayed spent, an away
  Mac never locked); launcher `:awake 30m | 2h | 18:00 | off` (`ArgCommands.parseAwake`), the cup counts down (test
  `asahi_stay_awake_test.sh`).
  **Idle since 2026-12-10** (his calls, omarchy timings; `idle_*` = saver dim lock off): battery dim 150 s, lock + off
  300 s; AC saver 150 s, dim 300 s, lock + off 900 s (the saver keeps the GPU busy). Fullscreen (focused, unlocked): dim
  600 s, lock + off 900 s, no saver; the focused window on an external display: no step (projecting; not just any
  external on: docked, a laptop-side fullscreen still locks). Saver / dim fire at their own threshold only (a later
  listener must not dim twice).
  **No idle sleep** (`off` = lock + display off, then waits for input; sleep = lid, power key, menu / bind). That wait ends with
  Hyprland: left over it held the lock file, and the next session's first `off` neither locked nor went dark.
  **Claude Code at work** holds nothing (idle, lock, lid as usual; the agent runs on behind the lock): Claude Code hooks in
  `~/.claude/settings.json` (shared with macOS: each guarded `[ -x …/asahi-claude-activity ] && … || true`) run
  `asahi-claude-activity` — UserPromptSubmit / Pre- / PostToolUse touch `$XDG_RUNTIME_DIR/claude-activity/<session_id>`
  (`beat`, the tool hooks: a live marker with no wait is just touched, no jq / flock / prune; anything else takes the
  full path), Stop / SessionEnd remove it; one untouched 15 min (crash, unanswered prompt; a Bash call caps at 10 min)
  is pruned by the next start / stop / wait / status.
  Sound hooks (Notification, PreToolUse AskUserQuestion; `async`): macOS `afplay`, else `asahi-notification-sound --hook
  <name>` — silent under Do Not Disturb and when a toast has just rung (Ghostty sends Claude's own notification for the
  same event while its window is not focused). Test: `asahi_notification_sound_test.sh`.
  `asahi-session check` names a live one before logout / reboot. No logind `sleep` block inhibitor: under
  `LidSwitchIgnoreInhibited=no` it holds lid suspend too (and
  `asahi-clamshell`'s `lid_blocked` would blank + lock a shut lid instead). Hooks print nothing (UserPromptSubmit
  stdout joins the prompt), never exit 2 (blocks the tool); one run at a time (`claude-activity.lock`, ≤ 2 s wait:
  parallel tool hooks raced the waiting line). No bar sign of its own (the cup is stay awake only). `asahi_idle_test.sh` covers it.
  **Waiting for you** (2026-11-25, his pick; idea: Ricelin; a cup state was rejected: the cup is stay awake): `wait`
  (Notification hook, matcher `permission_prompt|idle_prompt`) writes `claude-activity.wait/<session>` and the bar's
  line `claude-activity.waiting` ("<n>\t<project>\t<window address>", gone at 0); `Ccu.qml` shows a static red ring
  round the Claude mark only (a red chip outline was tried and dropped: "looks bad"; not the ≥ 90 % wash), holds the chip rotation on Claude, hover names the
  project; a click stays the usage popup (click-to-focus the terminal was built and rejected the same day). The window
  = `hyprctl activewindow` at the last `start` (all Ghostty windows share one pid: the process tree cannot tell), used
  only so that nothing is shown while that window has the focus; every later hook of the session clears it. `status`
  checks windows only when `hyprctl clients` answers (the last window closed = `[]` drops the wait; a wait with no
  window noted stays); while one waits, the usage chip runs `status` on each Hyprland `closewindow` (no timer).
- **Idle (macOS-shaped)**: why hypridle (2026-11-23, his question): Hyprland has no idle actions of its own and logind
  sees no Wayland idle, so something must turn "no input for N minutes" into dim / lock / dark, lock before
  every sleep (and hold it until the lock is up: `inhibit_sleep = 3`), run the after-wake steps, and honour apps'
  "keep awake" (Wayland idle inhibitors and the D-Bus ScreenSaver inhibit: Chromium / calls). Nothing Apple-specific:
  omarchy-mac takes upstream omarchy's shell-side idle (screensaver 150 s, lock 300 s, the lock blanks after 30 s)
  and **never sleeps on idle** (lid / power key only); ours neither (since 2026-12-10). Kept over moving it into the
  shell: survives shell restarts, keeps the D-Bus inhibit and sleep hooks.
  hypridle = plain `hl.exec_cmd` in `autostart.lua`'s `hyprland.start` hook, **not**
  `hypridle.service` (its cgroup: a crash restart kills the lock / saver → lockdead; `qs ipc` matches by display
  string, session `QT_QPA_PLATFORM=wayland;xcb` → callers without it need `--any-display`). Super+Ctrl+Alt+I =
  `asahi-restart-app hypridle` (uwsm-app scope, no Restart=). `hypridle.conf` → `asahi-idle at <secs>`; step from the
  power source **at fire time** (unplug mid-idle still locks); timings under Stay awake (dim lowers the keys to 10 %).
  Backlight **not** zeroed. The lock surface's map fakes pointer motion (restarts every listener) → `off` ignores wakes while
  locking (`$XDG_RUNTIME_DIR/asahi-idle-locking`), set *before* stopping the saver (its unmap fakes motion too), then
  watches DPMS (`key_press_enables_dpms` → `asahi-idle wake`: stops the saver before the lid check). Dim while locked
  runs `off`. `external_on` (`lib/common.sh`) never counts `FALLBACK`. `off`: flock single-instance
  (coalesces wake bursts). Saver (omarchy's native saver, 2026-11-27): no cursor while up
  (`hl.config cursor.invisible` from its `onActiveChanged`, restored also by every `asahi-screensaver stop`: a dead saver
  left it hidden) and no layer fade (`screensaver` `no_anim`: shows / goes at once). Their Rust saver (ttfx, CPU, no
  theme) not ported: our `ascii` scene is its look (2026-11-30: kept over their shell-side idle + D-Bus helper #20606 —
  hypridle owns `org.freedesktop.ScreenSaver` here). `asahi-lock` stops the saver at start (background; a launcher-started
  saver rendered under the lock and outlived the unlock); `asahi-screensaver stop` kills the instance when its IPC
  (`--any-display`) gets no answer in 2 s. Screensaver pane (round 6, idea: omarchy #20822 picker): Quick tile
  `screensaver` (`panes/ScreensaverPane.qml`; in the actions list the pane is "Screensaver scenes" and "Screensaver"
  (`saver-start`, Toggle section) starts the saver: his call 2026-12-04, as before the pane; `tile:` = the rail label):
  the scenes as live tiles
  (the saver's `.qsb` at ~15 fps, only while shown; Life / ascii stills), click = in / out of the rotation (one stays),
  pace 10 s / 22 s / 1 min → `~/.local/state/asahi/screensaver.json` `{off, cycle, clock}` (clock = the pane's Clock
  pill: HH:mm + date on a plate, bottom centre, over every scene; `SystemClock` only while up); the saver watches it,
  `skipsOff`
  (showcase runs all; a start opens on ascii unless it is off; ← skips off scenes backwards). One
  shared tick, no per-scene timers; Life's recursive source not `live`. Saver keys need `focus: true` on its Loader
  and no `focusable:` (overrides `WlrLayershell.keyboardFocus`).
  **Aurora: a key or trackpad click wakes s2idle** (dockchannel-hid wakeup source; touches don't; no lid check, logind
  re-suspends a closed lid after `HoldoffTimeoutSec`); lid and power button too. No Bluetooth wake (rule retired
  2026-12-14): deep sleep cannot wake by BT, and with hci_bcm4377 `power/wakeup` enabled kernel 7.3.0-58 (before
  aurora-silicon/linux#5209) fails every deep suspend (`Failed to arm Bluetooth wake IRQ: -95`). Manual sleep
  (Super+Ctrl+Alt+S) = `asahi-idle sleep`, refused while an external is on. Log `~/.local/state/asahi/idle.log`. The first wake after a
  sleep (`sleep_mark`) checks `lock_running`: none = the session slept open → critical "Slept without the lock
  screen" card + `woke without a lock` (idea: omarchy-system-sleep-lock; needs hypridle's after_sleep_cmd). Test
  `asahi/bin/asahi_idle_test.sh` (`ASAHI_PSY_DIR`, `FAKE_LOCKED`). `asahi-idle why --json` feeds the Battery pane's
  keep-awake chips (his ask: an indicator, not a card — one small amber chip per hold after the key facts in one Flow (a RowLayout widened the pane past the card), the last ≥ 30 min sleep < 24 h (idle.log) heads the Sleep card;
  read on open and after a click, never polled): "<who> · show" focuses an inhibiting window, "· release" closes a
  sender's gtk-portal requests (`asahi-idle release <sender>`), "· turn off" ends stay-awake; logind blocks show
  without an action (idea: serpantinum). Fullscreen = `fullscreen == 2` (`fullscreen_focused`; not maximize /
  fullscreen-in-tile; idea: Gren-95).
- **Time Machine**: `asahi-timemachine` = restic, one repo (`$TM_DIR` on drive `$TM_LABEL`), local (udisks mount,
  never unmounted) or SFTP (drive on the backup host). Host/path/port live **only** in
  `~/.config/asahi-timemachine/config` — never commit them. Own key `id_ed25519` there
  (`restrict,command="internal-sftp"` on host); ssh `-F /dev/null`, no agent (else the main key is offered). Password
  file beside it (copy in password manager). Hourly timer, runs if last ok > `TM_MIN_AGE_H`; a metered default route
  (`nmcli -t -f METERED general` = `yes` / `yes (guessed)`: NetworkManager's own guess for phone hotspots —
  ANDROID_METERED in the DHCP answer, a "Network Cost" beacon element — or the Details sheet's Metered switch) = state
  `metered`: no SFTP run at all, also not `--force` (one card); the timer's wait writes no log line; the USB drive
  still runs; update checks read their caches (`asahi-pkg updates`, the bar's 30-min check); offline (incl. restic rc
  10) = skip. `refresh lock` death (lid close) / unreachable repo = `interrupted` (silent); only a reachable repo
  failing = `failed` (critical, **once per error text**). Start/skip notify only on manual `start` (`--force`).
  `last_success` set at snapshot save, then `housekeeping` → `status.cleaning` (check damage = critical every run).
  No success for `TM_WARN_D` days → `.overdue`, one critical per stale `last_success`. `r unlock` first (a killed run's
  lock blocked prune). Excludes `*.o *.ko .*.cmd`, `~/.local/share/flatpak`, `~/.Trash`; `.nobackup` skips a dir.
  `asahi-timemachine log` = journal. `stop` = `systemctl stop`. Units (and `start`) add `CPUWeight=idle`
  (`IOSchedulingClass` alone weak on mq-deadline). State `~/.local/state/asahi/timemachine.json`: flock + atomic `mv`
  (FileView follows renames); `status` only reads it. `BackupChip` only when running / failed / check_error / overdue.
  Quick pane `backup` (Super+Ctrl+R): browse (`ls` exit 4 = not in snapshot); restore →
  `~/Restored/<date>-<id>[-HHMMSS]/<abs path>` (new folder each: restic `--overwrite always`); real path in
  `.last_restore` (transient unit runs **without** `--pipe`: a dead client would SIGPIPE it). Old rsync copies = tars
  tagged `legacy-rsync` (`restic dump <id> /<name>.tar | tar -x <path>`); `forget` only `--tag asahi`, `--keep-tag keep` pins
  (2026-12-09: the first backup after a reinstall forgot + pruned the same-day pre-wipe snapshot it was restored from). No sleep
  inhibitor (lid close must suspend). Setup `asahi-timemachine init`. Test `asahi/bin/asahi_timemachine_test.sh`.
- **Snapper**: AsahiLocker's stock configs (`root`, `home`) used plain-number limits → `FREE_LIMIT` never freed
  anything (acts on **ranges** only). `snapper cleanup` prints "quota not working (qgroup not set)" per config: no
  btrfs qgroups by design, so `SPACE_LIMIT` is ignored; `FREE_LIMIT` (statvfs) and the ranges still apply (expected in
  every `make aurora`). `./install.sh asahi-snapper` (fresh Aurora: no snapper → installs it, `create-config` root +
  home, timers on): short ranged retention, no monthly/yearly (restic keeps history), `home` `ALLOW_USERS`. Nested
  subvolumes (not snapshotted) only for restic-excluded dirs (caches, Flatpak, Nextcloud): restic's
  `--one-file-system` skips them. Never stage big temp files in `~` or `/`: hourly snapshots pin them.
- **Writing tools**: Super+Shift+E → `modules/writing/WritingTools.qml` (GlobalShortcut `writing-tools`).
  `asahi-writing-tools capture`: `send_shortcut` Ctrl+C behind a `--sensitive` marker, old clipboard restored
  **always** `--sensitive` (browser passwords carry no hint → cliphist); `; printf .` keeps a trailing newline. Not
  primary (misses keyboard selections); terminals use primary (Ctrl+C = SIGINT). Tests `writing_diff_test.js`,
  `asahi/bin/asahi_writing_tools_test.sh`. `run` = streamed Anthropic API (curl SSE), `claude-haiku-5-5`;
  or the same request at Ollama's Anthropic-compatible `/v1/messages` when `ASAHI_WRITING_OLLAMA_URL` is set
  (`~/.local.zsh`, not the repo; `…_MODEL` required, no default; Bearer `OLLAMA_TOKEN`). Settings from session env,
  else one `zsh -ic` (fd 3); curl gets keys via header file (`-H @<(printf …)`), **never argv**. Only `end_turn` is a result (dropped stream / `max_tokens` = error: Replace would lose text).
  `fitOutput` keeps fences the selection has. Card **never takes keyboard focus**
  (`WlrKeyboardFocus.None`; QtQuick fields drop their selection on focus loss) → Replace = `wl-copy` + `send_shortcut`
  Ctrl+V to the source address; off for terminals and truncated captures. Card keys = Hyprland submap `writing`
  (`bindings.lua`, no desc); `catchall` swallows keys so typing can't overwrite the selection; left click needs its
  `non_consuming` no-op bind (else clicks eaten); qs enters it on open, resets on every close and destruction. Pane
  drag-select = own MouseArea, not `selectByMouse` (Qt claims primary → GTK drops the source selection).
  **Look Up**: Super+Shift+D (GlobalShortcut `lookup`), same capture / card (phase `lookup`); `run define` (own
  prompt, not `$common`) → `key: value` lines (`lookup.js`, test `lookup_test.js`); definition in German for
  German, else English, translation en↔de; links (submap W/D/T/K) via
  `asahi-launch xdg-open`; body `LookupView.qml`. Launcher `:def` / `:lookup <word>` (`ArgCommands.parseLookup`) →
  `lookUpInLauncher()` (`writingTools` injected by shell.qml; no popup / submap); closing the launcher stops the run.
  No tool use on purpose (web search: ~1 s → seconds + fee).
- **Timers**: `asahi-timer add <dur> [label]` = transient `systemd-run --user --on-active`; launcher `:timer 10m tea`
  (`arg_commands.js`, tested).
- **Window pop**: Super+O → `asahi-window-pop` (float/resize/center/pin/`bring_to_top`/tag `pop`: follows every
  workspace, omarchy's pop); second press retiles.
- **App grid** (Launchpad, omarchy Super+Alt+Space): `modules/launcher/AppGrid.qml`, IPC `launcher apps`; every app A–Z,
  type to filter (name start > word start > anywhere), arrows / Enter / click, Esc clears then closes. Reuses the
  launcher's hides, icons (`resolveIconUrl`) and `launchDesktopEntry` (sets `launcherWorkspaceId` first). Opening the
  launcher closes it and vice versa; opening it also closes the calendar, notification sheet and bar popups (their focus
  grab kept its keys). Hover selects only after a real pointer move (`pointerMoved`, the launcher's rule: a cell rebuilt
  under a resting cursor took the selection, Enter launched it). No dock / pins / uninstall (omarchy's). Hover lifts the icon (−3 px, 1.06×) and lists the app's
  windows (≤ 3, title · workspace, `launcher.windowsOf`) under the cell, outside the grid's clip. omarchy's Super+K overview = Super+K **held**
  past the key-repeat delay (300 ms; `long_press` bind; Super+Ctrl+K dropped, his pick): a tap stays focus up, a hold also
  moves focus once. Nested virtual-keyboard test: 80/150 ms → focus only, 700/900 ms → focus + overview.
  Quickshell rescans DesktopEntries on any create / rename in a data dir and gives ids two dirs share (flatpak links)
  new objects, a remove + insert each: bind `LauncherWindow.deApps` (the last finished scan), never
  `applications.values`; the grid's model = ids (`ScriptModel`), cells look up `DesktopEntries.byId(id)` null-safe (the
  old object is deleted mid-rescan); a new query resets the selection in `syncIds`, after the ids moved.
- **Each value once per pane** (his call 2026-12-22: the battery level beside its ring was "a waste"; every pane gone
  through): a ring / slider / pill row already shows its number, so the headline beside it says something else (Battery:
  state, Temps: how warm, Backup: date of the last backup, its age only in the ring), a header names no
  count or device its list repeats (Network lists no connected row, Media hides a one-device list, Displays' facts line
  skips what a pill row shows, the Bluetooth map has no battery %, its header only a low one), sizes read "N free of M".
  Battery facts are exactly Energy, Design, Voltage, Current, Model, Made (three rows: no scroll).
- **Nothing in a pane moves when a reading changes** (2026-12-22, his report on Temps: the hottest sensor's name as
  headline changed on 17 of 23 polls and shoved the rest; "I want to know the average"). Temps hero = plain mean of all
  sensors in the ring, a word (`heatStep`: Cool < 45 ≤ Warm < 55 ≤ Hot < 70 ≤ Very hot, 2 °C hysteresis), "N sensors ·
  min–max" and a strip with a tick per sensor; cards in a fixed order (`GROUP_ORDER`, never hottest first); the battery
  driver's sensor is dropped beside "Battery Hotspot" (same sensor, ≤ 0.1 °C apart). Rules: a polled list is keyed by its
  joined names and reads values by name (an array model rebuilt every 3 s recreates each row); a ticking chip sets
  `MenuChip.widest` (+ `valueRight` for rates), a ticking `Text` a fixed width.
- **Hardware pane** (Super+Ctrl+H, quick key `hardware`): `panes/HardwarePane.qml` over `asahi-hardware` (sysfs / procfs /
  DT as the user; `--live` = CPU clocks, GPU, ports, sensors every 2 s while shown; the live merge keeps static fields
  like the GPU core count). **Only what no sibling shows** (the first versions repeated them; `hub_test.js` and the
  script's test refuse them back): power rails → Battery, fans → Temperatures, SSD → Storage, OS / chip / memory →
  Dashboard (its Host / Kernel / CPU / GPU rows open this pane, `ffPanes`; Display, Disk, IP, Bat and the Storage /
  Battery gauges open theirs). The kernel row is the one overlap, his pick (it heads the boot chain in System). Hero: model, SKU · board · part, serial chip (click copies; the icon is the feedback, a
  "Copied" label resized the chip). Tiles: CPU (`cpu_mhz` per cpufreq policy; E = the clusters with the lowest top
  clock, P = the fastest of the rest, governor), GPU, last sleep (`/sys/power/suspend_stats` + the last `slept` line of
  `idle.log`: W, or "+Wh" / "on AC"), Health (`asahi-debug --json`, ~0.7 s per open: count + the ids that did not
  pass; click = the report in a terminal — a list card did not fit beside a busy dock). Cards 2 × 2 (Ports | Sensors,
  Touch ID | System): it must fit the laptop pane (767 × 636) without scrolling, docked too (three busy ports just
  fit — a new row needs room first; a fourth device behind one port scrolls). Ports: typec `connector/label` minus "USB-C ";
  the unlabelled PD controller (`usb-pd@3a`) = MagSafe; "DP alt mode" = the partner's `ff01` alt mode is active, not
  a lit output; `pd` = `power_operation_mode`; `data` only for a port with a USB controller; its devices = the USB
  devices whose sysfs path runs through that controller (the port's `supplier:platform:<addr>.usb` link), hubs left
  out; a lone device without a PD identity names the row. Light / lid sensors by IIO `name` (`aop-sensors-als` /
  `-las`): the `iio:deviceN` index swaps between boots. jq: `0` is truthy (0 lux shows). GPU cores from the kernel log
  (cached per boot). Tuned profile / boost are not shown (no effect, see Power profiles). Test
  `asahi/bin/asahi_hardware_test.sh` (`ASAHI_SYS_ROOT` fake tree, `XDG_STATE_HOME` for `idle.log`).
- **More hardware readouts** (2026-11-20, his pick; no new polling, each rides an existing open-only read):
  `asahi-temperature` also lists macsmc `in*` / `curr*` (`volts`, `amps`) + the cpufreq cooling devices
  (`cooling`, human `Throttle:` line, `temp_display.js` parses it) → Battery SMC card "Charger Input" (PD level), Temps
  hero "CPU full clock / throttled". `asahi-cpu` "Pressure cpu X% mem Y%" (PSI avg10) and `asahi-memory` "Zram …
  (N.Nx)" → SysPanel "stall" line + swap ratio; heat tile shows the die °C. `asahi-metrics` `busy_pct` (io_ticks of
  the busiest disk) → Storage hero. `asahi-network` Bitrate "↓ rx ↑ tx". Displays: built-in only "14.2″ · 254 ppi"
  (external EDID mm lie). Hardware "Slept Thu 16:29 · −2.32 Wh". Battery hero: the level only in the ring, the state as headline (see "Each value once"); 24 h charge curve from UPower
  `GetHistory` (busctl JSON, one call per open; value-0 rows are UPower's daemon-start markers: dropped; on battery the
  hero's limit line becomes "On battery 2h 23m · used 37%" from the newest discharging run, state-0 rows skipped — the
  limit stays on the stepper / pills; 2026-12-01, idea: omarchy f3efe08) + the battery draw ("rate", state 2 only; 15-min means held as steps:
  UPower logs a rate only on change, raw points drew ramps) on its own scale, "draw ≤ N · avg X W". UPower logs
  nothing in s2idle: the pre-sleep rate was held across every sleep and the avg read ~4.6 W for ~7.8 W awake, so
  bins inside any logged sleep read 0 (`watts_overview.js` `maskSleep`); 0 W discharging rows are daemon markers.
  Sleep (on battery, ≥ 30 min, last day, `idle.log` used-Wh watts; "on AC" rows are the charger, one read 0.15 W)
  is a blue mark on that same scale, "slept A–B W", plus the latest in the Sleep card's header
  ("last 7h33m · 1.13 W · ~2 d stand-by"). **Sleep card** (2026-12-09; six sysfs chips, then one caption line under the chips,
  both read as jammed): SMC Power | Sleep share one row (no extra height; the row needs `Layout.fillHeight: false`, a layout in
  a layout took half of the facts card). `asahi-idle modes` (key=value, ~25 ms, once per open) → `watts_overview.js`
  `sleepModes` + `modeStats` / `idleSteps` / `idleHolds`, one grid (his pick of 3 + 3 prototypes, 2026-12-09:
  C's tick bars + B's ledger + A's raw properties, no column head row): per mode a tick per battery sleep ≥ 30 min on 0–4 W
  and its mean over the saver + dim columns, W and %/h (Wh asleep / h asleep, all `idle.log`; % of asahi-battery's full
  Wh) in lock + off; no data → the note ("reboot → 7.3.0-55" = another installed kernel's `dtb/apple/<chip>-<board>.dtb`
  has `apple,sleep-tested`); hibernate only when `/sys/power/disk` exists (Aurora: none). Then Battery / AC × saver, dim,
  lock, off (`asahi-idle`'s `idle_battery` / `idle_ac`, the one place they live; source now bold;
  stay-awake / idle inhibitor = times in orange), then mem_sleep, state, disk | sleep-tested,
  deep, untested_commit. `slept` lines end "in <mode>" (mem_sleep at `mark`; untagged = s2idle, the only mode before);
  graph marks blue s2idle / green deep. `find /proc/device-tree/` needs
  the trailing slash: the path is a symlink (without it "sleep-tested" read "no" on any kernel). Running apps: `LauncherWindow.windowCount` / `isActive` over
  `ToplevelManager.toplevels` app ids → `Menu.MenuRunDots` (a dot per window, max 3; the focused app's first a 16×4
  accent pill + halo, OutBack; idea: shell-ninja/hyprconf dock) in the app grid and launcher app rows.
- **shell-ninja/hyprconf pass** (2026-11-20, his ask): the polkit card grew out of the notch (IslandCard) over a
  dimmed, blurred desktop — **removed 2026-12-01, his call** ("I liked the small chip much more"): polkit is a small
  card under the bar like the Touch ID card (anchored top, margin 8, zone 0, MenuPopIn / MenuPopOut + 12 px drop, no
  scrim; orb + who asks + command, then password pill · Cancel · OK in one row). No notch islands for auth.
  Launcher prompt glyph names the mode (calculator / files / the category's icon, accent). Lock: see "Locker" (a
  notch island on the lock was built twice and rejected: nothing at the notch on the lock). Theme flavours +4 by hue (`palette.py`
  `accent_from`): expressive (≥ 50° from the dominant accent), warm (OKLCH 15–95°), cool (175–275°), pastel (+0.25
  L, −0.35 sat, tinted panels: light mode caps the accent); picked from the 12 representatives by chroma × weight^0.4,
  fallback = hue turned toward the window; neutrals turned half-way to the picked hue only within 90° (orange → blue
  half-way is magenta). Their generator is HLS bins, dark-only; ours keeps OKLCH + WCAG.
- **Launcher preview** (no live popup): copy `remix`, a shell with only the `LauncherWindow` Loader + an IpcHandler
  (shell.qml's imports, else `LookupView` is "not a type"; drop `asahi-cliphist watch` from the copy: it restarts the
  live watcher), `qs -n -p <copy>/x.qml` in a nested Hyprland with a headless output (as for the lock), `qs -p … ipc
  --any-display call`, `grim -o`. `hl.dsp.cursor.move` sends the layer no motion: hover / clicks need a
  `zwlr_virtual_pointer_v1` client. Bar the same way: `BarHost` per output + a stub notification centre; never the
  real `BarData` / `BtMonitor` services in the copy (dnf check, `nmcli monitor`, the helper's state file):
  stubs bound to one JSON case, set over IPC (battery, audio, tray, status, usage …), headless `eDP-1` at 3024x1964
  (scale 2 / 1.333 / 1) + an external, `XDG_STATE_HOME` = a scratch dir with another `asahi-theme/colors.json` per
  palette. `hyprctl dismissnotify` clears the nested "started without start-hyprland" banner.
- **Display scale**: Super+Ctrl+plus/minus → `asahi-monitor-scale`. Legal scales = 1/120 divisors (eDP-1: 1 / 1.333333
  / 2). Saved per output name under `$XDG_RUNTIME_DIR` (HDMI-A-1 shared by both sinks). Positions **derived**
  (`anchor_offset` in `lib/common.sh`), never pinned.
- **Refresh rate**: eDP-1 stays 120 Hz (`monitors.lua`); battery 60 Hz saved ~3 W only in video — do not re-add.
  ProMotion / VRR: eDP-1 has `vrr = 1`, dormant — Aurora's appledrm has VRR code but marks j414s eDP-1 and the LG
  `vrr_capable` 0 (aquamarine "crtc is incapable of vrr"; Aurora enabled it on J616s only, 2026-11). Monitors pane
  shows the state read-only (`vrr` in `monitors -j`). LG `cm = "edid"` + `bitdepth = 10` live in `asahi-hdmi lg_fields`
  (edid = BT.2020 Colorspace; kernel 7.3.0-47 exposes DP Colorspace / HDR props and refuses BT.2020 at 8 bpc: `EINVAL`,
  aquamarine retried the modeset every frame = lag + huge `hyprland.log`) (its enable eval replaces the desc rule;
  monitors.lua alone did not stick). eDP-1 too (`monitors.lua`, 2026-11-21): its EDID primaries are Display P3
  and DCP passes values straight to the panel, so sRGB showed oversaturated; partial `hl.monitor` evals keep `cm`,
  screenshots are taken before it (unchanged), power no consistent difference. The LG here is a 27UP850
  (043e:9a39): its "LG Monitor Controls" HID is a vendor page (0xFF00), not the VESA brightness class the UltraFine
  5K/4K speak, and DCP has no DDC: no hardware brightness (omarchy PR #13887 does not apply).
  Wi-Fi power save: no gain, stays off.
- **Aurora extras (2026-11-09 interview)**: launcher "Restart into macOS" = `pkexec asahi-bless --set-boot-macos
  --next -y && systemctl reboot` (one boot only).
  `asahi-pkg tui-upgrade` runs under `systemd-inhibit --what=sleep` (not `idle`: the screen must still lock)
  then `asahi-boot-check` (newest `kernel-aurora-core` has `/boot/vmlinuz-*` + `initramfs-*.img`, `/boot/dtb` → its `dtb-*` =
  Stage 2 built from it; Stage 2 follows the GRUB default, unreadable without root, so the remedy is `grubby
  --set-default` + `update-m1n1`; "Restart needed" on a new kernel or a deleted Hyprland / qs binary). Faster shutdown: `DefaultTimeoutStopSec=10s`
  (system + user, `asahi/systemd/{system,user}.conf.d`), fprintd `TimeoutStopSec=3s`. abrt masked (coredumpctl +
  asahi-debug instead). Keyboard light at the LUKS prompt: `asahi/udev/90-asahi-kbd-backlight.rules` (128 if 0) +
  `pwm_apple` in the initramfs (`leds_pwm` is built in). mpv `vo=gpu` + OpenGL (omarchy-mac CPU numbers). LG
  UltraFine `cm = "edid"` (wide gamut). `asahi-debug` / doctor check Aurora services + an enrolled finger. Kept
  `user4k=on`. Declined: FEX/Steam, speaker no-suspend, headset-mic priority, audio watchdog, 6 GHz guard, crash toast,
  dictation.
  File sharing (2026-11-09): **LocalSend** Flatpak (iPhone app, same LAN); receives on 53317 tcp/udp, opened by `asahi-sshd` in
  firewalld's `home` zone only (`nmcli connection modify <name> connection.zone home` for a trusted network). Not
  launched in tests: it announces itself on the LAN.
  Declined 2026-11-09: AirPlay (his Devices-tab store for the trusted home network lists no AirPlay receiver; he left them declined when asked;
  `pipewire-config-raop` = only `50-raop.conf` discover, the RAOP sender then needs inbound UDP; `shairport-sync` is a
  listening daemon), Force Click → Look Up (`hid_magicmouse haptic_deep_keycode` is 0444: load-time only, the module is
  in the initramfs → dracut + reboot; no "Force Click" input device today; untested on j414s; Look Up = Super+Shift+D).
- **Aurora watch list (what comes after, 2026-11-09)** — revisit when upstream moves: `asahi-debug` `check_watch`
  reports `/dev/sep-key`, `aurora-sep-cryptenroll` and eDP-1 VRR on its own (SKIP absent, WARN / PASS when there);
  public Aurora downloads (site says "Coming soon"; README points at the alpha installer) → README link; `/dev/sep-key`
  in the kernel → `aurora-fido` leaves the `sealed` store (re-enrol passkeys); `aurora-sep-cryptenroll` for the root
  volume → Touch ID unlocks LUKS; Touch ID wait ioctl → `require_password_after_boot` works; j414s VRR (eDP-1 `vrr = 1`
  waits); a boost-aware power profile → selector in the Battery pane;
  DCP `-22` suspend
  with a lit USB-C display (untested on Aurora); `agx_stats` `temperature_raw` documented → GPU °C in the Hardware pane.
- **Power profiles**: fresh Aurora (2026-12-10, 7.3.0-58) = Aurora's `power-profiles-daemon` (active, `balanced`,
  `platform_profile` driver) + `aurora-power-budget` (Power Saver = a real CPU power cap, like macOS Low Power Mode) +
  `aurora-power-modes` (`/etc/aurora/power-modes.conf`: `low_power_mode = never | always | battery | adapter`, default
  never; `/usr/share/doc/aurora-power-budget`); `tuned` installed but inactive, schedutil, global `cpufreq/boost` 1.
  Measured here 12-10 (kernel `apple-clpc`): Saver caps the P cores at 2.4 of 3.5 GHz (1 thread −30 %, 12 threads −24 %),
  Performance = Balanced (no difference) → one "Low Power" pill beside Hold / Full in the hero (12-10: as a facts-row chip it read as no button) (a segmented control: rejected) (his call; also `Style.reduceMotion` + compositor saver),
  hover = summary in the hint line. Before: Saver / Balanced / Performance pills in the Battery pane hero (`powerprofilesctl get` on open, `set` on click,
  no polkit prompt for the active session; hidden without the daemon); nothing switches by itself (`low_power_mode` stays `never`:
  his call 12-10); the Low battery card (20 %) asks "Low Power / Not now" (`BatteryAlerts.qml`, `notify-send -A`; the
  charger sets Balanced again). Bar: yellow dot on the battery glyph = Low Power
  (`PowerProfiles`, D-Bus, no poll); not measured yet. The rest of
  this note = the converted system before the reinstall: Aurora required `tuned` (active, profile `balanced`: schedutil;
  `tuned-adm active` says "not running" without D-Bus, e.g. sandboxed). Its per-policy `boost=1` gets EINVAL: global
  `cpufreq/boost` is 0 (mainline default since 6.15), so the P-cores' top states (3360–3504 MHz) never run. No PPD /
  tuned-ppd / selector (decided 2026-11-09): every profile keeps schedutil, power-saver only turns Wi-Fi power save on
  + 15 s writeback, performance (`aurora-performance`) only dirty-ratio / readahead; omarchy's PPD boost toggle had
  "no effect" on an M2 Pro (#17609). Measured 2026-11-09
  (`tuned-adm profile`, no auth for the active session): SHA-256 single-thread 3.2–3.3 GB/s and system power equal
  within noise in balanced / powersave / aurora-performance; under load (2 rounds each, power sampled during the run)
  12-thread 24.7–25.8 GB/s at 42–46 W in every profile. Boost states 3360/3408/3504 MHz exist
  (`scaling_boost_frequencies`), never used (`time_in_state`). Boost tested 2026-11-09 (he set global `boost` 1):
  `scaling_max_freq` 3504 MHz, yet schedutil never picks 3360–3504 — pinned 100 % single-thread on cpu4 and cpu8
  stayed at 3264 MHz, boost `time_in_state` 0, same speed and power. No effect on this kernel: nothing to integrate. The one real lever =
  global boost (`echo 1 | sudo tee /sys/devices/system/cpu/cpufreq/boost`, until reboot; ~7 % peak clock, power cost
  unmeasured) — benchmark before wiring it. UPower (Aurora fork: time estimates only) never writes thresholds (`ChargeThresholdEnabled=false`).
- **LAN devices** (idea: uBruckhaus/omarchy-wlan-monitor): Network pane tabs Networks / Devices
  (`panes/LanDevices.qml`, `lan_models.js`); same layout on both (hiding VPN card / tools made it jump). Scope: who is
  on the LAN + printers; no map, FRITZ!Box mesh / rates / signal, settings, hide or Markdown copy (all cut).
  `asahi-lan watch` (stdlib Python, `setpriv --pdeathsig`) runs **only while Devices is shown**; no background timer,
  no toasts. mDNS on its own socket **bound to 224.0.0.251:5353 beside avahi**
  (SO_REUSEADDR): firewalld drops unicast answers to ephemeral ports; no avahi-tools. mDNS-only host gets one unicast
  question so the kernel ARPs it. Sockets SO_BINDTODEVICE the LAN iface (failed bind sends nothing; not the VPN TCP
  check); unprivileged bind works once → fresh sockets on iface change / no-route gap (bind holds the ifindex).
  **Untrusted networks are never pinged**; trust = SSID + router's **current** neighbour MAC; /24 ping sweep only on
  tab open + Rescan. Printer admin page = IPP `adminurl` rebuilt on the device IP. Copy → `wl-copy` stdin. Stored
  devices per network key: a blank look keeps them, a vendor OUI never replaces a saved kind; IP-only / "Kind
  (Vendor)" names not stored. Unpinned drop 10 min after going quiet (`SLEEPING_KEEP`). Hardening: stdin line > 64 KiB
  dropped whole; a bad command never ends the watcher (narrow excepts, no `except Exception`); store
  `~/.local/state/asahi/lan.json` (flock, 0600) read only as our own regular file; 64 MiB cap fits a full store (else
  defaults overwrite it). Last tab `~/.local/state/asahi/network-tab`. Panes load via `Loader` source → import
  siblings qualified (`import "." as Panes`). Test: `asahi/bin/asahi_lan_test.py`, `lan_models_test.js`.
- **Servers** (idea: serpantinum-kde servers panel): Quick pane `panes/ServersPane.qml` over `asahi-servers --json`
  (stdlib Python). Listening = `ss -tulnpHe`, one row per port + owner (v4 / v6, tcp / udp merged), `local` or `LAN`
  (orange: reachable from the network), LAN first. A user sees pid + name of his own sockets only; `-e` prints every
  socket's cgroup, so root daemons still map to their unit (`/proc/<pid>/cgroup` fallback). Own UDP sockets on an
  ephemeral port (`ip_local_port_range`) are client sockets (Firefox QUIC / WebRTC, wsdd): skipped. Open (`asahi-launch
  xdg-open http://localhost:<port>`, closes the launcher) for own TCP listeners reachable on loopback, root ones only on
  web ports (631 CUPS, 80 / 443 / 8080 / 8443 / 9090). Services = enabled user services (minus dbus-broker, tmpfiles) +
  every unit owning a port; one `systemctl [--user] show --timestamp=unix` per scope (since = entered its current
  state; a stamp before the boot = the clock was set by NTP after it (the RTC reads ~40 days behind at boot):
  boot + its monotonic stamp). `asahi-servers start|stop|restart user|system <unit>`: argv only, `fullmatch` on
  `[A-Za-z0-9@._:\\-]+\.service` (`\x2d` escapes pass; `re.match` + `$` let a trailing newline through);
  system units ask polkit (the shell's agent), a system Stop takes a second click within 3 s. Containers (read-only)
  only when `podman` exists. Polls every 5 s only while shown; rows are
  rebuilt only when their shape changes (state / memory looked up by key). Test `asahi/bin/asahi_servers_test.py`.
- **VPN facts** (idea: serpantinum vpn-info.sh): `asahi-vpn-info` reads locally (nmcli, `ip route get`, resolvectl,
  `ip link`) the kill switch (Proton's `pvpn-(routed-)killswitch`; `-ipv6` = leak guard, not the switch; no profile =
  not shown), full or split tunnel, DNS, MTU → one plain-text line in the VPN card. Read on open and on tunnel change,
  never polled. Test `asahi/bin/asahi_vpn_info_test.sh`. A VPN that drops by itself toasts once with Reconnect
  (`BarModel.vpnDropped` on BarData's net samples: NM profile gone, same link still up; silent for his own off — the
  pane's or `tuhhvpn down` (touches `$XDG_RUNTIME_DIR/asahi-vpn-off`), stamped `vpnOffAt` no earlier than 15 s before the
  VPN was last seen up (`vpnSeenAt`: a sample, or the 30 s tick while up; not 15 s of clock: a late sample toasted) —
  or 30 s of a wake; external tunnels never). OpenConnect (TUHH): secrets are agent-only and no GUI agent runs (a plain
  `up` always fails) → the pane's pill and the toast's Reconnect (IPC `launcher vpnSignIn <uuid>`) open the Wi-Fi
  passphrase card in VPN mode (username + password) → `asahi-vpn-openconnect` (`openconnect --authenticate`, password
  on stdin, then `nmcli … passwd-file` on a pipe; exit 2 = refused → the card again with the server's line; username
  saved as `vpn.user-name`; the pane gone = a failure is a "Network" card). `tuhhvpn` in a terminal only while no profile exists. Test `asahi/bin/asahi_vpn_openconnect_test.sh`.
- **Default apps**: `asahi/mimeapps.list` sends text, Markdown, JSON, YAML, TOML, Python, shell and logs to
  `asahi-nvim.desktop` (`asahi-launch-tui nvim %F`: Neovim in a Ghostty window with the shell's environment;
  `nvim.desktop` is Terminal=true and nothing runs it in a terminal); text/plain went to LibreOffice Writer before (by accident).
- **Launcher round 4** (2026-12-02, his picks, omarchy quattro): a root search with no hit offers Search the web
  (`defaultSearchUrl`), Search files (`>query`), Look up (`:def`, single words) and Translate with dict.cc (phrases too;
  Enter arms the `dict` prompt with the query: `arm` on the row) instead of "Nothing matches"
  (`fallbackRows()`). Keyboard Shortcuts (`?`): Enter / click runs the bind once the launcher closed — `bindings.lua` wraps
  `hl.bind` into a desc → dispatcher registry (`asahi_run_bind(desc)` runs its first bind; Lua-function binds are called);
  needs a Hyprland reload after edits. `Data.foldBinds` folds families into one row: a desc on several combos runs
  ("Super+TAB/U/PgDn"); "Workspace 1–10" (Super+1…0), left / down / up / right sets ("Focus ←↓↑→") and clicks /
  scrolls only show; member descs stay searchable. Actions (`:`) in sections (Capture,
  Toggle, Focus, Window, Session, then the panes; `Data.js` `actionGroups`, a stable sort). Volume OSD titles the default
  sink by its Media-pane label + kind glyph (`nodeLabel` / `sinkGlyph`; mic card unchanged). Media mixer rows: app name +
  what it plays (`streamInfo`: Firefox's tab title from media.name; a generic Chromium "Playback" stream takes the track
  of the one playing MPRIS player of that app, e.g. Apple Music; ambiguous = no guess); `isDspStream` also hides
  speakerguardd-v2's own `sgv2.*` streams (since 2026-11-28 they showed as two "MacBook Pro J414 speakers" rows).
  Default mic = the processed mono `sgv2.mic.j414` (priority 2005); the Input list hides the raw 3-channel array
  `sgv2.mic.raw.j414` (`isRawMicArray`): picked once there, WirePlumber remembered it as the default (calls got the raw
  array; asahi-debug mic-mono WARN). Switching live: carry the mute (raw muted = the processed chain silent for good).
- **Research launcher** (2026-12-02, his picks): `#` = Zotero (`asahi-zotero search`, stdlib: `zotero.sqlite?immutable=1&mode=ro`
  — the Flatpak holds the lock; immutable skips the WAL: new items show once Zotero checkpoints / quits; citekey = Zotero 7
  `citationKey`; Enter opens the first PDF (`asahi-launch xdg-open`), no PDF → `zotero://select/…`, Shift+Enter copies
  `\cite{key}` (no key: a toast, never the PDF); an older term's rows still shown are `stale`: Enter is ignored until this
  term's land; Browse row "Zotero"). PDF text (`search --text`) is a switch, off by default (his ask: not always on): Ctrl+T
  or the "PDF text" switch, kept in `~/.local/state/asahi/launcher-zotero-text` (missing = off); rows of the other setting
  are `stale` until the re-run lands. On: after the own matches, up to 8 more items whose attachment text has the
  query as a phrase (`fulltext.sqlite`, opened the same way: Zotero's contentless FTS5 `fulltextContent`, rowid = the
  attachment's itemID, `snippet()` is NULL — the subline is cut from `storage/<key>/.zotero-ft-cache`), accessory
  "in text"; only for ≥ 2 words or ≥ 5 letters; standalone PDFs stay out, as in the title search. `~` = projects
  (`asahi-projects [--json]`: git repos ≤ 3 below ~ + ~/.dotfiles,
  newest commit first, branch / ahead / changed; 60 s cache in $XDG_RUNTIME_DIR, never writes repo indexes): Enter
  `asahi-launch-tui nvim .` there, Shift+Enter Thunar. arXiv / DOI rows and the `\` LaTeX symbol mode were built and
  removed the same day (his call). Files (`>`) and Zotero (`#`) side cards (2026-12-04): facts line / paper card
  (authors, venue, abstract, own tags); the card takes all the height the margins leave (`launcherLayout({ tall })`)
  and the row's action pills sit on the command line (`RowPill` inside that `Text`: no layout height) — his ask: the
  preview keeps its room. Mode switches (Preview, PDF text) sit at the search bar's right end with their key
  (`RowPill { shortcut }`, his ask: they change the list, not the row). Files preview switch: Ctrl+P (`filePreviewOn`,
  `~/.local/state/asahi/launcher-file-preview`, missing = on); off = `fileSide` false: the list-only card, no
  `pdftoppm` / `ffmpeg` / `head` per row, and the short header hint (the long one ran into the title).
  Tests: papers / projects
  `*_test.js`, `asahi_zotero_test.py`, `asahi_projects_test.sh`.
- **Speed test**: `asahi-speedtest [--json|--live]` — Cloudflare 50 MB down / 25 MB up (100 MB is 403). Network pane
  button (`--live`: a line per phase). Round 6: Down / Up `MenuHudDial`s on one shared scale + ping beside them
  (`QuickModels.parseSpeedLine`), a short start sweep (none under reduceMotion); shown while running or after a full
  result, the list gives up ~one row.
- **Network pane** (2026-11-30, omarchy quattro pass; sheets `~/screenshots/omarchy-quattro-2026-11-30/`): LAN card only
  with an Ethernet device (Wi-Fi facts then 2 columns, public IP in the Wi-Fi button row). Router ping only on a private
  Wi-Fi or LAN (`asahi-net-quality --no-router` elsewhere: never ping public / campus hosts). Connect = `nmcli -w 30`;
  nmcli's error → `connectFailure()`: only a refused secret re-prompts (the passphrase unit writes stderr to
  `$XDG_RUNTIME_DIR/asahi-wifi-connect.err`, the wrapper prints + drops it). `passphraseOk()` gates Connect. A new 802.1X
  network gets a "use Editor" card (`dev wifi connect` cannot make an enterprise profile). Router ping on a LAN only once it
  is trusted in Devices (`asahi-net-quality --trusted`: lan.json key iface|router MAC; 2026-12-01 fix: it pinged the
  campus router). Wi-Fi off on a wired link (`wifiCompact`): the Wi-Fi card shrinks to a narrow card with its switch, the
  LAN card is the hero (his pick 2026-12-02; a full-row LAN "thin bar" with a Wi-Fi pill was rejected): profile, adapter,
  IP / gateway / speed / MAC in two columns (local reads on open / wired change), Disconnect + the public IP, and
  the list opens on Devices (`shownTab`; untrusted = not scanned) until a tab is picked (the saved tab stays). Every other
  wired adapter (dock, second USB adapter) = a row in the LAN card with its own link button (`ethOthers`,
  `toggleEth(dev, connected)`; adapter + state text only while LAN has the full row). Row Forget = 2nd click
  within 3 s. NM WireGuard needs no `wg` tool. VPN card = one row (his ask: same facts in half the height): status
  left, runnable profiles as pills right (RTL Flow, models reversed; tap = `tapVpn`, active = selected), external tunnels
  as green chips; a hovered pill's kind + gateway replace the status text (no height change); 2nd line only for facts /
  status / error. List (round 6, his picks): **held order** (`QuickModels.wifiOrder`: connected, known, then rows already
  shown keep their place, new ones join at the end — a signal sort swapped rows every ~6 s scan; the 20 rows are picked
  before that, by rank and signal: cut after it, a full list let no new network in; in use first by a split, V4's
  `sort` is not stable) and **known networks
  folded** (`wifiListRows`: the connected row only while filtering — the card above is it —, one "Known networks · N" fold row for every other known / saved profile —
  the list does not show where you have been —, then never-joined networks; `knownOpen` resets with the pane).
- **Wi-Fi QR**: `asahi-wifi-qr` → `$XDG_RUNTIME_DIR` mode 600; `nmcli -s` for the PSK (the PNG holds it: deleted on
  Hide / disconnect / pane close). Code sits inside the Wi-Fi card
  (layout reserves its width; a raw width painted over the LAN card).
- **Network detail sheet** (idea: caelestia NetworkDetailPage / SavedNetworksPage): `panes/NetDetailSheet.qml`, pure
  helpers `net_detail.js` (`net_detail_test.js`). The info button on a list row / the Wi-Fi card opens it over the
  **whole pane** (the networks card is ~2 rows at rest); back / Esc closes (pane `handleEscape` first). Reads on open and
  after an edit: `nmcli -e no -t -f … connection show uuid <u>`, the cached scan (`dev wifi list --rescan no`, again when
  the pane's list changes), `ip -j link` (address ≠ `permaddr` = private MAC). Edits = `systemd-run --user --wait
  --quiet --collect nmcli connection modify uuid <u> …`, argv only: autoconnect / metered at once; IPv4 Apply only after
  a change (DHCP / DHCP + DNS = `ignore-auto-dns yes` / Manual; unused fields cleared: NM refuses a gateway without an
  address), then `nmcli connection up uuid <u>` only when active ("Applying reconnects …"). IPv6 read-only. Forget = the
  pane's (by uuid, asks twice); Share QR = the card's (active network only). Saved profiles the scan misses follow the
  list as "Other saved networks" (click = sheet). "Connected since" = `connection.timestamp` (stayed the activation time
  while up). Check modify args without touching NM: `nmcli --offline connection modify …` (keyfile on stdin / stdout).
- **Autostart**: `asahi/xdg-autostart/` (only a Hidden stub masking gnome-keyring-ssh) vs Hyprland's `hyprland.start`
  hook in `autostart.lua`. Verify no `app-gnome\x2dkeyring\x2dssh@autostart.service` under the user generator.late.
- **Secrets**: `asahi/kwalletrc` disables kwallet. `gnome-keyring-daemon` = Fedora's user unit (`pkcs11,secrets`;
  fallback `--components=secrets,pkcs11`), **never** `ssh` (SSH is keychain). Login keyring password = login password;
  `pam_gnome_keyring` in `/etc/pam.d/login` (via `asahi-keyring-pam`) unlocks it at tty1. Never seed an
  empty-password or `[keyring]` text keyring (unencrypted; `asahi-debug` WARNs, never auto-delete: may hold secrets).
  Flatpaks (Zotero) reach it only via the Secret portal: `portals.conf` pins `Secret=gnome-keyring` (its `.portal` is
  `UseIn=gnome`).
- **SSH / keychain**: Fedora's `/etc/profile.d/keychain.sh` prompts every key on tty1 → `zshenv` exports
  `KEYCHAIN_DONE=1`. `asahi-ssh-keychain`: no `--quick`, drop a stale pidfile without killing a reused PID, start an
  **empty** `--noask` agent; first `git`/`ssh` unlocks via `AddKeysToAgent yes`. `zshenv` unsets `SSH_AUTH_SOCK` when
  `ssh-add -l` cannot talk to the agent (exit > 1).

