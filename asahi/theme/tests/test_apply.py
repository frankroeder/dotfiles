"""Writer checks for asahi-autotheme artifacts (no wallpaper / ImageMagick)."""

from __future__ import annotations

import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest
from dataclasses import replace
from importlib.machinery import SourceFileLoader
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT.parent))

from theme.apply import (
    colors_dict,
    install_claude_theme,
    lock_accents,
    preview_ghostty,
    push_tmux_palette,
    quit_idle_thunar,
    tmux_osc_sequences,
    write_btop_theme,
    write_claude_theme,
    write_colors_env,
    write_colors_json,
    write_firefox_scheme,
    write_ghostty_gtk_css,
    write_ghostty_theme,
    write_gtk_css,
    write_hyprland_lua,
    write_lock_fades,
)
from theme.extract import Representative
from theme.oklab import from_srgb8, max_chroma
from theme.palette import build_palette


def _dark_palette():
    reps = [
        Representative(lab=from_srgb8(10, 20, 40), weight=100, hex="#0a1428"),
        Representative(lab=from_srgb8(200, 80, 120), weight=40, hex="#c85078"),
        Representative(lab=from_srgb8(220, 220, 240), weight=20, hex="#dcdcf0"),
    ]
    return build_palette(reps, "/tmp/x.jpg", variant="source")


def _light_palette():
    reps = [
        Representative(lab=from_srgb8(250, 248, 240), weight=100, hex="#faf8f0"),
        Representative(lab=from_srgb8(230, 200, 160), weight=40, hex="#e6c8a0"),
        Representative(lab=from_srgb8(40, 36, 32), weight=10, hex="#282420"),
    ]
    return build_palette(reps, "/tmp/light.jpg", variant="source")


def _load_cli():
    path = ROOT.parent / "bin" / "asahi-autotheme"
    loader = SourceFileLoader("asahi_autotheme", str(path))
    module = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
    loader.exec_module(module)
    return module


class TestApplyWriters(unittest.TestCase):
    def setUp(self):
        self.palette = _dark_palette()
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def test_lock_fades(self):
        # remix/lock.qml's top and bottom fades (hyprlock's colour conf is gone).
        write_lock_fades(self.palette, self.root)
        for name in ("lock-fade-top.png", "lock-fade-bottom.png"):
            self.assertEqual((self.root / name).read_bytes()[:8], b"\x89PNG\r\n\x1a\n", name)
        self.assertFalse((self.root / "hyprlock.conf").exists())

    def test_colors_json_carries_the_lock_accents(self):
        # The shell's Touch ID orb (Style.vivid / vivid2) reads them beside the palette.
        path = self.root / "colors.json"
        write_colors_json(self.palette, path)
        data = json.loads(path.read_text(encoding="utf-8"))
        self.assertEqual((data["lock_accent"], data["lock_accent2"]), lock_accents(self.palette))
        self.assertEqual(data["accent"], self.palette.accent)
        self.assertEqual(colors_dict(self.palette), data)

    def test_lock_accents_vivid(self):
        # Pushed toward the gamut edge at a lightness that reads on the scheme background; a grey accent stays grey.
        def lch(hx):
            h = hx.lstrip("#")
            return from_srgb8(*(int(h[i:i + 2], 16) for i in (0, 2, 4))).to_oklch()

        for p in (_dark_palette(), replace(_dark_palette(), accent="#6f9689"), _light_palette()):
            src = lch(p.accent)
            a, b = (lch(c) for c in lock_accents(p))
            if p.mode == "dark":
                self.assertGreaterEqual(a.L, 0.73, p.accent)
            else:
                self.assertLessEqual(a.L, 0.56, p.accent)
            # Never paler than the accent, unless the gamut at that lightness says so.
            self.assertGreaterEqual(a.C, min(src.C, 0.9 * max_chroma(a.L, a.H)) - 0.005, p.accent)
            self.assertAlmostEqual((b.H - a.H) % 360, 40, delta=3)
        muted = lch(lock_accents(replace(_dark_palette(), accent="#6f9689"))[0])
        self.assertGreater(muted.C, lch("#6f9689").C * 1.3)   # a dull accent gets livelier
        grey = replace(_dark_palette(), accent="#808080")
        self.assertLess(lch(lock_accents(grey)[0]).C, 0.02)

    def test_gtk_css_adwaita(self):
        path = self.root / "gtk.css"
        write_gtk_css(self.palette, path)
        text = path.read_text(encoding="utf-8")
        self.assertIn("@define-color accent_bg_color", text)
        self.assertIn("@define-color window_bg_color", text)
        self.assertIn(self.palette.accent, text)

    def test_terminal_greys_follow_the_mode(self):
        # Catppuccin Mocha / Latte: 0/7/8/15 swap roles in light mode, so color 0 (zsh
        # user@host) stays dark on a light background.
        expect = {
            "dark": lambda p: (p.surface1, p.subtext1, p.overlay0, p.bright_foreground),
            "light": lambda p: (p.subtext1, p.surface2, p.overlay2, p.surface1),
        }
        for p in (_dark_palette(), _light_palette()):
            write_ghostty_theme(p, self.root / "ghostty.theme")
            write_colors_env(p, self.root / "colors.env")
            lines = (self.root / "ghostty.theme").read_text(encoding="utf-8").splitlines()
            pal = [line.split("=")[-1] for line in lines if line.startswith("palette = ")]
            env = [line.split('"')[1] for line in (self.root / "colors.env").read_text(encoding="utf-8").splitlines() if "_TERM_" in line]
            self.assertEqual(len(pal), 16)
            self.assertEqual(env[5:], pal, "colors.env (after mode/bg/fg/selection/cursor) mirrors the Ghostty palette")
            self.assertEqual((pal[0], pal[7], pal[8], pal[15]), expect[p.mode](p), p.mode)
            self.assertIn(f"cursor-text = {p.crust}", lines)

    def test_text_on_accent_is_crust(self):
        for p in (_dark_palette(), _light_palette()):
            write_gtk_css(p, self.root / "gtk.css")
            write_ghostty_gtk_css(p, self.root / "adaptive.css")
            write_firefox_scheme(p, self.root / "firefox.json")
            for css in ("gtk.css", "adaptive.css"):
                self.assertIn(f"@define-color accent_fg_color {p.crust};", (self.root / css).read_text(encoding="utf-8"))
            msg = json.loads((self.root / "firefox.json").read_text(encoding="utf-8"))
            self.assertEqual(msg["colours"]["onPrimary"], p.crust.lstrip("#"))

    def test_atomic_write_leaves_only_the_file(self):
        path = self.root / "colors.env"
        write_colors_env(self.palette, path)
        write_colors_env(self.palette, path)
        self.assertEqual([p.name for p in self.root.iterdir()], ["colors.env"])
        self.assertEqual(path.stat().st_mode & 0o777, 0o644)

    def test_firefox_scheme_is_caelestiafox_shaped(self):
        path = self.root / "firefox.json"
        write_firefox_scheme(self.palette, path)
        msg = json.loads(path.read_text(encoding="utf-8"))
        self.assertEqual(msg["mode"], self.palette.mode)
        colours = msg["colours"]
        self.assertEqual(colours["primary"], self.palette.accent.lstrip("#"))
        self.assertEqual(colours["surfaceDim"], self.palette.mantle.lstrip("#"))
        # CaelestiaFox prepends '#' itself.
        self.assertTrue(all(len(c) == 6 and not c.startswith("#") for c in colours.values()))

    def test_claude_theme(self):
        # omarchy's Claude Code shape: base = the mode, the roles from the palette, diffs tinted on the background.
        path = self.root / "claude.json"
        write_claude_theme(self.palette, path)
        theme = json.loads(path.read_text(encoding="utf-8"))
        self.assertEqual((theme["name"], theme["base"]), ("Asahi", self.palette.mode))
        o = theme["overrides"]
        self.assertEqual((o["claude"], o["text"], o["error"]), (self.palette.accent, self.palette.text, self.palette.red))
        self.assertEqual(len(o), 38)   # every role of omarchy's template
        self.assertTrue(all(len(v) == 7 and v.startswith("#") for v in o.values()))
        # 15 % green into the background: close to the background, greener than it.
        bg, add = (int(self.palette.background[1:3], 16), int(o["diffAdded"][1:3], 16))
        self.assertLess(abs(bg - add), 60)

    def test_claude_theme_install_only_with_claude_code(self):
        path = self.root / "claude.json"
        write_claude_theme(self.palette, path)
        with mock.patch.dict(os.environ, {"CLAUDE_CONFIG_DIR": str(self.root / "nope")}):
            self.assertIsNone(install_claude_theme(path))
        (self.root / "cc").mkdir()
        with mock.patch.dict(os.environ, {"CLAUDE_CONFIG_DIR": str(self.root / "cc")}):
            dest = install_claude_theme(path)
        self.assertEqual(dest, self.root / "cc" / "themes" / "asahi.json")
        self.assertFalse((self.root / "cc" / "settings.json").exists())   # never picks the theme itself

    def test_btop_theme_keys(self):
        path = self.root / "btop.theme"
        write_btop_theme(self.palette, path)
        text = path.read_text(encoding="utf-8")
        self.assertIn(f'theme[main_bg]="{self.palette.background}"', text)
        self.assertIn(f'theme[hi_fg]="{self.palette.accent}"', text)

    def test_btop_matches_the_light_terminal(self):
        # Light base is a shade darker than the terminal background btop sits on.
        p = _light_palette()
        self.assertNotEqual(p.base, p.background)
        write_btop_theme(p, self.root / "btop.theme")
        self.assertIn(f'theme[main_bg]="{p.background}"', (self.root / "btop.theme").read_text(encoding="utf-8"))

    def test_tmux_osc_sequences(self):
        seqs = tmux_osc_sequences(self.palette)
        self.assertIn(f"\033]10;{self.palette.foreground}\007", seqs)
        self.assertIn(f"\033]11;{self.palette.background}\007", seqs)
        self.assertIn(f"\033]12;{self.palette.accent}\007", seqs)
        self.assertIn(f"\033]17;{self.palette.selection}\007", seqs)
        self.assertEqual(seqs.count("\033]4;"), 16)

    def test_push_tmux_palette_no_server_is_noop(self):
        with mock.patch("theme.apply.shutil.which", return_value=None):
            push_tmux_palette(self.palette)

    def test_hyprland_groupbar(self):
        path = self.root / "hyprland.lua"
        write_hyprland_lua(self.palette, path)
        text = path.read_text(encoding="utf-8")
        self.assertIn("col.active_border", text)
        self.assertIn("groupbar", text)
        self.assertIn("text_color", text)
        self.assertIn("col.border_locked_active", text)
        self.assertIn("col.border_locked_inactive", text)

    def test_preview_ghostty_installs_theme_ghostty_reads(self):
        cfg = self.root / "ghostty"
        cfg.mkdir()
        (cfg / "themes").mkdir()
        state = self.root / "ghostty.theme"
        paths = preview_ghostty(
            self.palette, ghostty_cfg=cfg, theme_state=state, reload=False
        )
        installed = Path(paths["ghostty_installed"])
        self.assertEqual(installed, cfg / "themes" / "asahi-adaptive")
        theme = installed.read_text(encoding="utf-8")
        self.assertIn(f"background = {self.palette.background}", theme)
        self.assertIn(f"foreground = {self.palette.foreground}", theme)
        css = Path(paths["ghostty_css"]).read_text(encoding="utf-8")
        self.assertIn(f"@define-color window_bg_color {self.palette.background}", css)
        extra = Path(paths["ghostty_extra"]).read_text(encoding="utf-8")
        self.assertIn("window-theme = ghostty", extra)
        self.assertIn("gtk-custom-css", extra)
        # state file alone is not what Ghostty loads
        self.assertNotEqual(state, installed)
        self.assertTrue(state.is_file())

    def test_autotheme_preview_calls_preview_ghostty(self):
        src = Path(__file__).resolve().parents[2] / "bin" / "asahi-autotheme"
        text = src.read_text(encoding="utf-8")
        self.assertIn("preview_ghostty", text)
        self.assertNotIn("write_ghostty_theme(palette, state_dir()", text)
        self.assertNotIn("reload_ghostty()", text)


class TestQuitIdleThunar(unittest.TestCase):
    """Fakes only: a real `thunar -q` would close the live Thunar."""

    def quits(self, hyprctl_out: str, pgrep_rc: int = 0) -> bool:
        calls = []

        def run(cmd, **kw):
            calls.append(cmd)
            return subprocess.CompletedProcess(cmd, pgrep_rc if cmd[0] == "pgrep" else 0, hyprctl_out if cmd[0] == "hyprctl" else "")

        with mock.patch("theme.apply.shutil.which", return_value="/usr/bin/hyprctl"), mock.patch("theme.apply.subprocess.run", run):
            quit_idle_thunar()
        return ["thunar", "-q"] in calls

    def test_windowless_daemon_quits(self):
        self.assertTrue(self.quits(json.dumps([{"class": "com.mitchellh.ghostty"}])))

    def test_any_thunar_window_keeps_it(self):
        self.assertFalse(self.quits(json.dumps([{"class": "Thunar", "title": "File Operation Progress"}])))

    def test_not_running_or_no_hyprland(self):
        self.assertFalse(self.quits("[]", pgrep_rc=1))
        self.assertFalse(self.quits("HYPRLAND_INSTANCE_SIGNATURE not set"))


class TestAutothemeCli(unittest.TestCase):
    """Bare runs (login autostart) restore what is on screen, in the saved flavour."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.state = Path(self.tmp.name)
        self.env = mock.patch.dict(os.environ, {"XDG_STATE_HOME": str(self.state)})
        self.env.start()
        self.cli = _load_cli()

    def tearDown(self):
        self.env.stop()
        self.tmp.cleanup()

    def test_wallpaper_prefers_the_one_on_screen(self):
        shown, themed = self.state / "shown.jpg", self.state / "themed.jpg"
        shown.touch()
        themed.touch()
        (self.state / "asahi-theme").mkdir()
        (self.state / "asahi-theme" / "wallpaper").write_text(f"{themed}\n", encoding="utf-8")
        (self.state / "quickshell").mkdir()
        (self.state / "quickshell" / "wallpaper.conf").write_text(str(shown), encoding="utf-8")
        self.assertEqual(self.cli.resolve_wallpaper(None), shown)
        shown.unlink()
        self.assertEqual(self.cli.resolve_wallpaper(None), themed)

    def test_bare_run_keeps_the_saved_flavour(self):
        self.assertEqual(self.cli.saved_variant(), "source")
        colors = self.cli.state_dir() / "colors.json"
        colors.write_text(json.dumps({"variant": "calm"}), encoding="utf-8")
        self.assertEqual(self.cli.saved_variant(), "calm")
        colors.write_text(json.dumps({"variant": "retired"}), encoding="utf-8")
        self.assertEqual(self.cli.saved_variant(), "source")


if __name__ == "__main__":
    unittest.main()
