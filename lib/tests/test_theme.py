"""Tests for lib/theme.py. Run: python3 -m unittest discover -s lib/tests"""

import importlib
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]


class ThemeTestCase(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        sys.path.insert(0, str(REPO / "lib"))
        sys.modules.pop("theme", None)
        self.t = importlib.import_module("theme")

    def tearDown(self):
        sys.path.remove(str(REPO / "lib"))
        self.tmp.cleanup()

    def theme(self, extra: str = "", files: dict | None = None) -> Path:
        d = self.dir / "mine"
        d.mkdir(exist_ok=True)
        (d / "colors.toml").write_text('mode = "dark"\nbackground = "#101010"\nforeground = "#eeeeee"\naccent = "#7fbbb3"\n' + extra)
        for name, text in (files or {}).items():
            (d / name).write_text(text)
        return d

    def test_every_built_in_theme_loads(self):
        for d in sorted((REPO / "themes").iterdir()):
            if (d / "colors.toml").is_file():
                self.t.load_palette(d)

    def test_gradient_specs_are_allowed(self):
        c = self.t.load_palette(self.theme('hyprland_active_border = "rgba(26a269ee) accent 45deg"\n'))
        self.assertEqual(c["hyprland_active_border"], "rgba(26a269ee) accent 45deg")

    def test_code_in_a_color_is_refused(self):
        evil = 'hyprland_active_border = \'x"..os.execute("touch /tmp/pwned").."\'\n'
        with self.assertRaises(ValueError):
            self.t.load_palette(self.theme(evil))

    def test_untrusted_theme_files_are_ignored(self):
        d = self.theme(files={"hyprland.lua": "os.execute('touch /tmp/pwned')\n"})
        tpl = self.dir / "templates"
        tpl.mkdir()
        (tpl / "hyprland.lua.tpl").write_text('local accent = "{{ accent }}"\n')
        out = self.dir / "out"
        self.t.render(d, out, [tpl])
        self.assertEqual((out / "hyprland.lua").read_text(), 'local accent = "#7fbbb3"\n')
        (d / self.t.TRUST_MARK).touch()
        self.t.render(d, out, [tpl])
        self.assertIn("os.execute", (out / "hyprland.lua").read_text())


if __name__ == "__main__":
    unittest.main()
