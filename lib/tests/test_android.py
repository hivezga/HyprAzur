"""Tests for lib/android.py. Run: python3 -m unittest discover -s lib/tests

Pure logic only (profiles, the repair state machine, the AVD config, desktop
entries) against a throwaway $HOME; nothing talks to the emulator, adb or Hyprland.
"""

import importlib
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]

GOOD = {"name": "Azur Lane", "package": "com.YoStarEN.AzurLane",
        "companions": [{"id": "alas", "exec": ["~/env/bin/python", "gui.py"], "cwd": "~/AzurLaneAutoScript",
                        "ready": {"tcp": "127.0.0.1:22267"}, "gui": {"webapp": "alas"}}]}
HEALTHY = {"emulator": True, "emulatorId": "s1", "adb": True, "booted": True, "sf": "100",
           "sfHung": False, "net": True}


class AndroidTestCase(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name)
        self.env = dict(os.environ)
        os.environ.update({"HOME": str(self.home), "HYPRAZUR_PATH": str(REPO), "PATH": str(self.home / "nobin")})
        for var in ("HYPRLAND_INSTANCE_SIGNATURE", "ANDROID_HOME", "ANDROID_AVD_HOME"):
            os.environ.pop(var, None)
        sys.path.insert(0, str(REPO / "lib"))
        for mod in ("android", "settings", "webapps"):
            sys.modules.pop(mod, None)
        self.a = importlib.import_module("android")

    def tearDown(self):
        os.environ.clear()
        os.environ.update(self.env)
        sys.path.remove(str(REPO / "lib"))
        self.tmp.cleanup()

    def write_profile(self, game_id, data):
        self.a.PROFILES.mkdir(parents=True, exist_ok=True)
        (self.a.PROFILES / f"{game_id}.json").write_text(json.dumps(data))


class TestProfiles(AndroidTestCase):
    def test_valid_profile(self):
        p = self.a.validate_profile("azurlane", GOOD)
        self.assertEqual(p["package"], "com.YoStarEN.AzurLane")
        self.assertEqual(p["companions"][0]["ready"], "127.0.0.1:22267")
        self.assertEqual(p["companions"][0]["webapp"], "alas")
        # A companion restarts the game itself, so the watchdog doesn't by default.
        self.assertFalse(p["keepAlive"])
        self.assertTrue(self.a.validate_profile("x", {"package": "a.b"})["keepAlive"])

    def test_bad_profiles(self):
        bad = [
            ("Azur Lane", GOOD),                                   # id
            ("azurlane", {"package": "not a package"}),
            ("azurlane", {"package": "a.b", "companions": [{"id": "x"}]}),             # no exec
            ("azurlane", {"package": "a.b", "companions": [{"id": "x", "exec": "python gui.py"}]}),
            ("azurlane", {"package": "a.b", "companions": [{"id": "x", "exec": ["p"], "ready": {"tcp": "nope"}}]}),
            ("azurlane", {"package": "a.b", "companions": [{"id": "x", "exec": ["p"]}, {"id": "x", "exec": ["q"]}]}),
            ("azurlane", ["not", "an", "object"]),
        ]
        for game_id, data in bad:
            with self.assertRaises(ValueError, msg=(game_id, data)):
                self.a.validate_profile(game_id, data)

    def test_load_and_list(self):
        self.write_profile("azurlane", GOOD)
        (self.a.PROFILES / "broken.json").write_text("{")
        self.assertEqual(self.a.load_profile("azurlane")["name"], "Azur Lane")
        with self.assertRaises(ValueError):
            self.a.load_profile("missing")
        with self.assertRaises(ValueError):
            self.a.load_profile("../etc")
        listed = {p["id"]: p for p in self.a.profiles()}
        self.assertEqual(listed["azurlane"]["companions"], ["alas"])
        self.assertIn("error", listed["broken"])

    def test_active_game(self):
        self.assertEqual(self.a.read_active(), "")
        self.a.STATE.mkdir(parents=True)
        self.a.ACTIVE.write_text(json.dumps({"game": "azurlane"}))
        self.assertEqual(self.a.read_active(), "azurlane")
        self.a.ACTIVE.write_text(json.dumps({"game": "../../x"}))
        self.assertEqual(self.a.read_active(), "")


class TestHealth(AndroidTestCase):
    def health(self, max_restarts=3, window=1800):
        h = self.a.Health(max_restarts, window)
        h.started("s1", "100")
        return h

    def test_healthy_does_nothing(self):
        h = self.health()
        for t in range(10):
            self.assertIsNone(h.decide(dict(HEALTHY), t * 15))

    def test_one_bad_probe_is_tolerated_two_restart(self):
        h = self.health()
        dead = dict(HEALTHY, adb=False, booted=False)
        self.assertIsNone(h.decide(dead, 0))
        self.assertIsNone(h.decide(dict(HEALTHY), 15))
        self.assertIsNone(h.decide(dead, 30))
        self.assertEqual(h.decide(dead, 45), "restart")

    def test_emulator_gone_or_adb_silent_is_dead(self):
        for bad in ({"emulator": False, "emulatorId": ""}, {"adb": False}):
            h = self.health()
            p = dict(HEALTHY, **bad)
            h.decide(p, 0)
            self.assertEqual(h.decide(p, 15), "restart", bad)

    def test_emulator_restarted_underneath_relaunches(self):
        h = self.health()
        self.assertEqual(h.decide(dict(HEALTHY, emulatorId="s2"), 0), "relaunch")

    def test_surfaceflinger_crash_loop_is_dead(self):
        h = self.health()
        actions = [h.decide(dict(HEALTHY, sf=str(101 + i)), i * 15) for i in range(5)]
        self.assertIn("restart", actions)
        # One SurfaceFlinger restart alone is fine.
        h = self.health()
        self.assertIsNone(h.decide(dict(HEALTHY, sf="200"), 0))
        self.assertIsNone(h.decide(dict(HEALTHY, sf="200"), 15))

    def test_surfaceflinger_hung_is_dead(self):
        h = self.health()
        hung = dict(HEALTHY, sfHung=True)
        self.assertIsNone(h.decide(hung, 0))
        self.assertEqual(h.decide(hung, 15), "restart")

    def test_network_repair_then_escalate(self):
        h = self.health()
        offline = dict(HEALTHY, net=False)
        actions = [h.decide(offline, i * 15) for i in range(8)]
        self.assertEqual(actions[:6], [None, "net-repair", None, "net-repair", None, "restart"])

    def test_network_recovery_resets(self):
        h = self.health()
        offline = dict(HEALTHY, net=False)
        h.decide(offline, 0)
        self.assertEqual(h.decide(offline, 15), "net-repair")
        h.decide(dict(HEALTHY), 30)
        self.assertEqual(h.net_repairs, 0)
        self.assertIsNone(h.decide(dict(HEALTHY, net=None), 45))  # host offline: not checked

    def test_rate_limit_gives_up_then_stays_quiet(self):
        h = self.health(max_restarts=2, window=600)
        dead = dict(HEALTHY, emulator=False)
        results = []
        for i in range(8):
            results.append(h.decide(dead, i * 15))
            if results[-1] == "restart":
                h.started("s1", "100")
        self.assertEqual(results.count("restart"), 2)
        self.assertIn("give-up", results)
        self.assertTrue(h.gave_up)
        self.assertIsNone(h.decide(dead, 1000))

    def test_restarts_outside_window_are_forgotten(self):
        h = self.health(max_restarts=1, window=60)
        self.assertTrue(h.allow_restart(0))
        self.assertFalse(h.allow_restart(30))
        h.gave_up = False
        self.assertTrue(h.allow_restart(100))


class TestEmulator(AndroidTestCase):
    def test_avd_config_merges_and_is_idempotent(self):
        self.a.AVD_DIR.mkdir(parents=True)
        ini = self.a.AVD_DIR / "config.ini"
        ini.write_text("image.sysdir.1=system-images/android-34/google_apis_playstore/x86_64/\n"
                       "hw.lcd.width=1080\nPlayStore.enabled=true\n")
        cfg = dict(self.a.DEFAULTS)
        self.assertTrue(self.a.write_avd_config(cfg))
        got = self.a.read_ini(ini)
        self.assertEqual((got["hw.lcd.width"], got["hw.lcd.height"]), ("1280", "720"))
        self.assertEqual(got["hw.gpu.mode"], "host")
        self.assertEqual(got["PlayStore.enabled"], "true")             # not ours: kept
        self.assertEqual(ini.read_text().count("hw.lcd.width="), 1)
        self.assertFalse(self.a.write_avd_config(cfg))
        self.assertTrue(self.a.write_avd_config(dict(cfg, width=1920, height=1080)))
        self.assertEqual(self.a.read_ini(ini)["hw.lcd.width"], "1920")

    def test_cold_boot_on_the_fixed_port(self):
        args = self.a.emulator_args()
        self.assertIn("-no-snapshot", args)
        self.assertEqual(args[args.index("-port") + 1], "5554")
        self.assertEqual(self.a.SERIAL, "emulator-5554")
        self.assertTrue(str(self.a.SDK).startswith(str(self.home)))

    def test_platform_tools_shim_points_at_system_adb(self):
        bin_dir = self.home / "nobin"
        bin_dir.mkdir()
        (bin_dir / "adb").write_text("#!/bin/sh\n")
        (bin_dir / "adb").chmod(0o755)
        self.a.platform_tools_shim()
        adb = self.a.SDK / "platform-tools/adb"
        self.assertEqual(adb.resolve(), (bin_dir / "adb").resolve())
        self.a.platform_tools_shim()                                     # idempotent
        self.assertTrue(adb.is_symlink())


class TestDesktop(AndroidTestCase):
    def test_entry(self):
        self.write_profile("azurlane", GOOD)
        result = self.a.cmd_entry("azurlane")
        text = (self.a.APPS / result["desktop"]).read_text()
        self.assertIn("Name=Azur Lane\n", text)
        self.assertIn('Exec="hyprazur" android launch azurlane\n', text)
        self.assertIn("[Desktop Action stop]", text)
        self.assertIn("Icon=applications-games\n", text)
        self.assertIn("StartupWMClass=Emulator\n", text)                # App Rules matches the window
        icon = self.home / "al.png"
        icon.write_bytes(b"png")
        self.write_profile("azurlane", dict(GOOD, icon="~/al.png"))
        text = (self.a.APPS / self.a.cmd_entry("azurlane")["desktop"]).read_text()
        self.assertIn(f"Icon={icon}\n", text)


class TestLaunch(AndroidTestCase):
    def fake_units(self, emulator):
        """Session target up; the emulator unit reports `emulator`. Records systemctl verbs."""
        calls, up = [], {self.a.TARGET}
        self.a.installed = lambda: True
        self.a.shutil.which = lambda name: "/usr/bin/" + name
        self.a.unit_active = lambda unit: unit in up
        self.a.unit_show = lambda unit, *props: dict(emulator)
        self.a.open_game = lambda package: calls.append("open")
        def user_unit(verb, unit, *extra, timeout=60):
            calls.append(verb)
            if verb == "stop":
                up.discard(unit)
            return True
        self.a.user_unit = user_unit
        self.write_profile("azurlane", GOOD)
        return calls

    def test_reopen_while_running_brings_game_forward(self):
        calls = self.fake_units({"ActiveState": "active", "Result": "success", "Job": ""})
        self.assertTrue(self.a.cmd_launch("azurlane")["already"])
        self.assertEqual(calls, ["open"])

    def test_reopen_right_after_closing_starts_over(self):
        # Window closed, watchdog hasn't stopped the session yet: a fresh start, not "already up".
        calls = self.fake_units({"ActiveState": "inactive", "Result": "success", "Job": ""})
        self.assertNotIn("already", self.a.cmd_launch("azurlane"))
        self.assertEqual(calls, ["stop", "reset-failed", "start"])

    def test_emulator_starting_is_not_ending(self):
        self.fake_units({"ActiveState": "inactive", "Result": "success", "Job": "42"})
        self.assertFalse(self.a.session_ending())
        self.fake_units({"ActiveState": "failed", "Result": "exit-code", "Job": ""})
        self.assertTrue(self.a.session_ending())


class TestSettings(AndroidTestCase):
    def test_feature_settings_defaults(self):
        cfg = self.a.feature_settings()
        self.assertEqual((cfg["width"], cfg["height"], cfg["density"]), (1280, 720, 240))
        self.assertEqual((cfg["memory"], cfg["cores"], cfg["maxRestarts"]), (4096, 4, 3))


if __name__ == "__main__":
    unittest.main()
