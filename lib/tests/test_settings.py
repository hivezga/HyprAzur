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
        flat = {"bar.height": 40, "bar.widgets.media": False, "desktop.gaps.inner": 8}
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
        self.assertEqual(self.s.lua({"general": {"gaps_in": 4}}), "{\n  general = {\n    gaps_in = 4,\n  },\n}")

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
        self.assertIn("speed = 2.4", out)  # springy windows: 4.8 / 2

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


if __name__ == "__main__":
    unittest.main()
