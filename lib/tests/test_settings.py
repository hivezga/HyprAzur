"""Tests for lib/settings.py. Run: python3 -m unittest discover -s lib/tests

Each test runs against a throwaway $HOME with no Hyprland socket and an empty
PATH, so nothing touches the real session (gsettings, kitty, hyprctl, ...).
"""

import importlib
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]


class SettingsTestCase(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name)
        self.env = dict(os.environ)
        os.environ.update({"HOME": str(self.home), "HYPRAZUR_PATH": str(REPO), "PATH": str(self.home / "nobin")})
        for var in ("HYPRLAND_INSTANCE_SIGNATURE", "HYPRAZUR_SETTINGS_LOCKED"):
            os.environ.pop(var, None)
        sys.path.insert(0, str(REPO / "lib"))
        sys.modules.pop("settings", None)
        self.s = importlib.import_module("settings")
        self.schema = self.s.load_schema()

    def tearDown(self):
        os.environ.clear()
        os.environ.update(self.env)
        sys.path.remove(str(REPO / "lib"))
        self.tmp.cleanup()

    def read_settings(self):
        return json.loads((self.home / ".config/hyprazur/settings.json").read_text())


class TestSchema(SettingsTestCase):
    def test_every_key_is_well_formed(self):
        for key, spec in self.schema.items():
            self.assertIn(spec["type"], ("int", "float", "bool", "string", "enum", "list", "map"), key)
            self.assertTrue(spec.get("domains"), f"{key} has no domains")
            for domain in spec["domains"]:
                self.assertIn(domain, self.s.DOMAIN_ORDER, f"{key}: unknown domain {domain}")
            if "hypr" not in spec:
                self.assertIn("default", spec, f"{key} needs a default (or a hypr option)")
                self.s.validate(key, spec["default"], spec)
            if spec["type"] == "enum":
                self.assertTrue(spec.get("options"), key)


class TestStorage(SettingsTestCase):
    def test_flatten_roundtrip(self):
        flat = {"bar.height": 40, "bar.layout": {"start": ["clock"], "center": [], "end": []}, "desktop.gaps.inner": 8}
        self.assertEqual(self.s.flatten(self.s.unflatten(flat), self.schema), flat)

    def test_validate(self):
        spec = self.schema["desktop.gaps.inner"]
        self.assertEqual(self.s.validate("desktop.gaps.inner", 7.4, spec), 7)
        with self.assertRaises(ValueError):
            self.s.validate("desktop.gaps.inner", 999, spec)
        with self.assertRaises(ValueError):
            self.s.validate("desktop.gaps.inner", True, spec)
        with self.assertRaises(ValueError):
            self.s.validate("desktop.animations.style", "wobbly", self.schema["desktop.animations.style"])

    def test_patch_stores_only_changes_and_resets(self):
        result = self.s.patch({"bar.height": 40, "desktop.gaps.inner": 9})
        self.assertTrue(result["ok"], result)
        self.assertEqual(self.read_settings(), {"version": 1, "bar": {"height": 40}, "desktop": {"gaps": {"inner": 9}}})
        self.assertIn("hyprland", result["domains"])
        result = self.s.patch({"desktop.gaps.inner": None})
        self.assertEqual(self.read_settings(), {"version": 1, "bar": {"height": 40}})

    def test_patch_rejects_bad_values_without_writing(self):
        result = self.s.patch({"bar.height": 500, "no.such.key": 1})
        self.assertFalse(result["ok"])
        self.assertEqual(len(result["errors"]), 2)
        self.assertFalse((self.home / ".config/hyprazur/settings.json").exists())

    def test_values_a_generator_cant_handle_are_refused_without_writing(self):
        self.assertTrue(self.s.patch({"bar.height": 40})["ok"])
        saved = self.read_settings()
        displays = {"displays.managed": True, "displays.monitors": [{"name": "DP-1"}]}
        for bad in (dict(displays, **{"displays.workspaces": [{"monitor": "DP-1"}]}),
                    {"apps.rules": [{"match": "kitty", "opacity": "abc"}]}):
            result = self.s.patch(bad)
            self.assertFalse(result["ok"], bad)
            self.assertTrue(result["errors"], bad)
            self.assertEqual(self.read_settings(), saved)
            self.assertFalse((self.s.OUT / "revert.json").exists())
        # Nothing bad was kept, so later changes to the same domains still apply.
        self.assertTrue(self.s.patch({"desktop.gaps.inner": 9})["ok"])

    def test_malformed_list_items_are_errors_not_crashes(self):
        for bad in ({"displays.managed": True, "displays.monitors": ["x"]},
                    {"keybinds.custom": [{"id": "custom.x", "keys": "SUPER + J", "action": "kitty"}]}):
            self.assertFalse(self.s.patch(bad)["ok"], bad)

    def test_revert_snapshot_keeps_the_last_confirmed_values(self):
        # systemd-run isn't on the test PATH, so arming reports failure but still snapshots.
        self.assertFalse(self.s.arm_revert_timer(["displays.managed"], {}))
        self.assertFalse(self.s.arm_revert_timer(["displays.managed", "displays.monitors"],
                                                 {"displays.managed": True, "displays.monitors": [{"name": "DP-1"}]}))
        snap = json.loads((self.s.OUT / "revert.json").read_text())
        self.assertEqual(snap, {"displays.managed": None, "displays.monitors": [{"name": "DP-1"}]})
        result = self.s.patch({"displays.managed": True, "displays.monitors": [{"name": "DP-2"}]})
        self.assertTrue(result["ok"])
        self.assertNotIn("confirm", result)
        self.assertTrue(result["warnings"])
        self.s.confirm()
        self.assertFalse((self.s.OUT / "revert.json").exists())

    def test_invalid_json_is_never_overwritten(self):
        path = self.home / ".config/hyprazur/settings.json"
        path.parent.mkdir(parents=True)
        path.write_text("{ broken")
        with self.assertRaises(ValueError):
            self.s.patch({"bar.height": 40})
        self.assertEqual(path.read_text(), "{ broken")

    def test_backups_are_rotated(self):
        for height in range(30, 44):
            self.s.patch({"bar.height": height})
        backups = list((self.home / ".local/state/hyprazur/settings/backups").glob("settings-*.json"))
        self.assertLessEqual(len(backups), 10)

    def test_import_legacy_shell_json(self):
        legacy = self.home / ".config/hyprazur/shell.json"
        legacy.parent.mkdir(parents=True)
        legacy.write_text(json.dumps({"bar": {"height": 30, "floating": False}, "osd": {"timeout": 900}}))
        self.assertTrue(self.s.import_legacy()["ok"])
        self.assertEqual(self.read_settings()["bar"], {"floating": False, "height": 30})
        self.assertTrue((self.home / ".config/hyprazur/shell.json.migrated").exists())


class TestGenerators(SettingsTestCase):
    def test_lua_literal(self):
        self.assertEqual(self.s.lua(True), "true")
        self.assertEqual(self.s.lua(0.5), "0.5")
        self.assertEqual(self.s.lua('a "b" \\ c'), '"a \\"b\\" \\\\ c"')
        # Control characters can't end the literal (or start a new line of code).
        self.assertEqual(self.s.lua("a\nb\rc"), '"a\\010b\\013c"')
        self.assertEqual(self.s.lua({"general": {"gaps_in": 4}}), "{\n  general = {\n    gaps_in = 4,\n  },\n}")

    def test_app_rule_names_cannot_inject_lua(self):
        # A game folder named "X<newline>os.execute(...)" must stay inside the comment.
        evil = 'X\nos.execute("touch /tmp/pwned")'
        lines = self.s.app_rule_lines([{"match": "steam_app_1", "name": evil, "workspace": "3"}])
        self.assertTrue(all(not l.startswith("os.execute") for l in "\n".join(lines).splitlines()))
        result = self.s.patch({"apps.rules": [{"match": "steam_app_1", "name": evil, "workspace": "3"}]})
        self.assertFalse(result["ok"])
        self.assertFalse((self.home / ".config/hyprazur/settings.json").exists())

    def test_strings_with_control_characters_are_refused(self):
        result = self.s.patch({"appearance.fonts.mono": "Mono\rfont_size 1"})
        self.assertFalse(result["ok"])

    def test_hyprland_only_contains_changed_options(self):
        out = self.s.gen_hyprland({"desktop.gaps.inner": 3, "desktop.blur.enabled": False}, self.schema)
        self.assertIn("gaps_in = 3", out)
        self.assertIn("enabled = false", out)
        self.assertNotIn("gaps_out", out)
        self.assertNotIn("hl.animation", out)

    def test_empty_settings_generate_no_config(self):
        self.assertNotIn("hl.config", self.s.gen_hyprland({}, self.schema))

    def test_animation_speed_scales_every_leaf(self):
        out = self.s.gen_hyprland({"desktop.animations.speed": 2.0}, self.schema)
        self.assertIn('leaf = "windows"', out)
        self.assertIn("speed = 9.6", out)  # springy windows: 4.8 x 2 (higher is slower, like the shell)

    def test_motion_language_is_shared(self):
        # The curves Hyprland defines are default/motion.json's, and every preset uses only those (or springs).
        motion = json.loads((REPO / "default/motion.json").read_text())
        lua = (REPO / "default/hypr/looknfeel.lua").read_text()
        for name, (x1, y1, x2, y2) in motion["curves"].items():
            self.assertIn(f'hl.curve("{name}", {{ type = "bezier", points = {{ {{ {x1:g}, {y1:g} }}, {{ {x2:g}, {y2:g} }} }} }})', lua)
        for preset in self.s.ANIMATIONS.values():
            for leaf, _, kind, curve, _ in preset:
                if kind == "bezier" and curve != "default":
                    self.assertIn(curve, motion["curves"], f"{leaf}: {curve}")
        self.assertEqual(set(motion["styles"]), set(self.schema["desktop.animations.style"]["options"]))
        # looknfeel.lua's built-in animations are the springy preset.
        for leaf, speed, kind, curve, style in self.s.ANIMATIONS["springy"]:
            self.assertRegex(lua, rf'leaf = "{leaf}", enabled = true, speed = {speed:g}, {kind} = "{curve}"')

    def test_apply_all_writes_every_file(self):
        result = self.s.apply_domains({}, self.schema, self.s.DOMAIN_ORDER)
        self.assertEqual(result["errors"], [])
        out = self.home / ".local/state/hyprazur/settings"
        for name in ("hyprland.lua", "vars.lua", "kitty.conf", "env", "env-hyprland", "shell.env"):
            self.assertTrue((out / name).is_file(), name)
        self.assertIn("terminalActive = 0.96", (out / "vars.lua").read_text())
        self.assertIn("QS_ICON_THEME=Papirus-Dark", (out / "shell.env").read_text())

    def test_env_quotes_values(self):
        env, env_hypr = self.s.gen_env({"appearance.cursor.theme": "My Cursor's", "appearance.cursor.size": 32}, self.schema)
        self.assertIn("export XCURSOR_THEME='My Cursor'\\''s'", env)
        self.assertIn("export HYPRCURSOR_SIZE=32", env_hypr)

    def test_theme_tokens(self):
        self.s.patch({"appearance.fonts.ui": "Inter", "appearance.accent": "green"})
        tokens = self.s.theme_tokens()
        self.assertEqual(tokens["font_ui"], "Inter")
        self.assertEqual(tokens["accent_override"], "green")


class TestSystemDomains(SettingsTestCase):
    def test_hyprlock_uses_the_preblurred_wallpaper(self):
        conf = self.s.gen_hyprlock({"lock.background": "wallpaper"}, self.schema)
        self.assertIn("blur_passes = 4", conf)          # no blurred copy yet: hyprlock blurs live
        blurred = self.home / ".local/state/hyprazur/current/lock-background.png"
        blurred.parent.mkdir(parents=True, exist_ok=True)
        blurred.write_bytes(b"png")
        conf = self.s.gen_hyprlock({"lock.background": "wallpaper"}, self.schema)
        self.assertIn(f"path = {blurred}", conf)
        self.assertIn("blur_passes = 0", conf)
        conf = self.s.gen_hyprlock({"lock.background": "screenshot"}, self.schema)
        self.assertIn("path = screenshot", conf)

    def test_hypridle_listeners(self):
        out = self.s.gen_hypridle({"idle.lockAfter": 120, "idle.screenOffAfter": 180, "idle.suspendAfter": 900}, self.schema)
        self.assertIn("timeout = 120", out)
        self.assertIn("timeout = 900", out)
        self.assertIn("systemctl suspend", out)
        self.assertNotIn("listener", self.s.gen_hypridle({"idle.engine": "shell"}, self.schema))

    def test_idle_constraints(self):
        self.assertFalse(self.s.patch({"idle.lockAfter": 600, "idle.screenOffAfter": 300})["ok"])
        self.assertTrue(self.s.patch({"idle.lockAfter": 0, "idle.screenOffAfter": 300})["ok"])
        self.assertFalse(self.s.patch({"idle.suspendAfter": 30})["ok"])

    def test_nightlight_profiles(self):
        sched = self.s.gen_hyprsunset({"nightlight.mode": "schedule", "nightlight.start": "21:00"}, self.schema)
        self.assertIn("time = 21:00", sched)
        self.assertIn("identity = true", sched)
        self.assertIn("time = 00:00", self.s.gen_hyprsunset({}, self.schema))  # off: warmth for the manual toggle
        self.assertFalse(self.s.patch({"nightlight.start": "25:00"})["ok"])

    def test_keyboard_layouts(self):
        out = self.s.gen_hyprland({"keyboard.layouts": [{"layout": "us", "variant": ""}, {"layout": "de", "variant": "nodeadkeys"}],
                                   "keyboard.switchCombo": "grp:win_space_toggle"}, self.schema)
        self.assertIn('kb_layout = "us,de"', out)
        self.assertIn('kb_variant = ",nodeadkeys"', out)
        self.assertIn('kb_options = "compose:caps,grp:win_space_toggle"', out)
        self.assertFalse(self.s.patch({"keyboard.layouts": []})["ok"])

    def test_late_displays(self):
        flat = {"displays.managed": True,
                "displays.monitors": [{"name": "DP-1", "mode": "2560x1440@144", "position": "0x0", "scale": 1, "enabled": True},
                                      {"name": "HDMI-A-1", "enabled": False}],
                "displays.workspaces": [{"workspace": "1", "monitor": "DP-1", "default": True}]}
        out = self.s.gen_late(flat, self.schema)
        self.assertIn('mode = "2560x1440@144"', out)
        self.assertIn('output = "HDMI-A-1", disabled = true', out)
        self.assertIn('hl.workspace_rule({ workspace = "1", monitor = "DP-1", default = true })', out)
        self.assertNotIn("hl.monitor", self.s.gen_late({}, self.schema))
        hdr = dict(flat, **{"displays.monitors": [{"name": "DP-1", "mode": "2560x1440@144", "hdr": True, "bitdepth": 8}]})
        self.assertIn('bitdepth = 10, cm = "hdr"', self.s.gen_late(hdr, self.schema))
        self.assertNotIn("cm =", out)
        off = dict(flat, **{"displays.monitors": [{"name": "DP-1", "enabled": False}]})
        self.assertFalse(self.s.patch(off)["ok"])

    def test_advanced_and_env(self):
        out = self.s.gen_hyprland({"advanced.hyprland": {"misc.vrr": 1, "general.col.active_border": "rgb(ffffff)"}}, self.schema)
        self.assertIn("vrr = 1", out)
        self.assertIn("cm_auto_hdr = 0", self.s.gen_hyprland({"displays.autoHdr": 0}, self.schema))
        self.assertIn('active_border = "rgb(ffffff)"', out)
        self.assertFalse(self.s.patch({"advanced.hyprland": {"bad name": 1}})["ok"])
        env, _ = self.s.gen_env({"env.extra": {"MANGOHUD": "1"}}, self.schema)
        self.assertIn("export MANGOHUD='1'", env)

    def test_power_button(self):
        out = self.s.gen_hyprland({"power.powerButton": "suspend"}, self.schema)
        self.assertIn('["sys.power-button"] = { action = "systemctl suspend" }', out)

    def test_keybind_overrides(self):
        flat = {"keybinds.overrides": {"app.terminal": {"keys": "SUPER + T"}, "win.pin": {"disabled": True}},
                "keybinds.custom": [{"id": "custom.music", "keys": "SUPER + M", "desc": "Music",
                                     "action": {"type": "launch", "value": "spotify"}}]}
        out = self.s.gen_hyprland(flat, self.schema)
        self.assertIn('["app.terminal"] = { keys = "SUPER + T" }', out)
        self.assertIn('["win.pin"] = { disabled = true }', out)
        self.assertIn('id = "custom.music"', out)
        self.assertTrue(self.s.patch(flat)["ok"])
        self.assertFalse(self.s.patch({"keybinds.overrides": {"x": {"keys": "SUPER + ; rm -rf"}}})["ok"])
        self.assertFalse(self.s.patch({"keybinds.custom": [{"id": "custom.x", "keys": "SUPER + X", "action": {"type": "lua", "value": "x"}}]})["ok"])

    def test_late_always_dumps_keybinds(self):
        self.assertIn("az.dump_keybinds()", self.s.gen_late({}, self.schema))


class TestAppsAndGaming(SettingsTestCase):
    def test_kitty_options(self):
        out = self.s.gen_kitty({"terminal.kitty.fontSize": 13.0, "terminal.kitty.copyOnSelect": True,
                                "appearance.fonts.mono": "Iosevka"}, self.schema)
        self.assertIn("font_size 13", out)
        self.assertIn("copy_on_select clipboard", out)
        self.assertIn("font_family Iosevka", out)
        self.assertIn("font_family Fira Code", self.s.gen_kitty({"terminal.kitty.fontFamily": "Fira Code", "appearance.fonts.mono": "X"}, self.schema))

    def test_fish(self):
        out = self.s.gen_fish({"terminal.fish.starship": False, "terminal.fish.greeting": "none",
                               "terminal.fish.abbrs": {"gs": "git status", "q": "it's"}}, self.schema)
        self.assertIn("set -g hyprazur_starship 0", out)
        self.assertIn("set -g fish_greeting", out)
        self.assertIn("abbr -a 'gs' 'git status'", out)
        self.assertIn("abbr -a 'q' 'it\\'s'", out)

    def test_terminal_env_and_list(self):
        env, _ = self.s.gen_env({"apps.terminal": "foot", "apps.editor": "nvim"}, self.schema)
        self.assertIn("export TERMINAL='foot'", env)
        self.assertIn("export EDITOR='nvim'", env)
        self.assertFalse(self.s.patch({"apps.terminal": "not-a-terminal"})["ok"])

    def test_mangohud_tokens(self):
        self.s.patch({"gaming.mangohud.fpsLimit": 141, "gaming.mangohud.metrics": ["fps", "bad metric!"]})
        tokens = self.s.theme_tokens()
        self.assertEqual(tokens["mangohud_fps_limit"], "fps_limit=141")
        self.assertEqual(tokens["mangohud_metrics"], "fps")

    def test_immediate_list_in_vars(self):
        out = self.s.gen_vars({"gaming.immediate": ["cs2"]}, self.schema)
        self.assertIn('immediate = { "cs2" }', out)


if __name__ == "__main__":
    unittest.main()
