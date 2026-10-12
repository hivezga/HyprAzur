"""Tests for lib/android.py. Run: python3 -m unittest discover -s lib/tests

Pure logic only (profiles, the repair state machine, Waydroid's props and window,
desktop entries) against a throwaway $HOME; nothing talks to Waydroid, adb or Hyprland.
"""

import importlib
import json
import os
import sys
import tempfile
import unittest
from unittest import mock
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]

GOOD = {"name": "Azur Lane", "package": "com.YoStarEN.AzurLane",
        "companions": [{"id": "alas", "exec": ["~/env/bin/python", "gui.py"], "cwd": "~/AzurLaneAutoScript",
                        "ready": {"tcp": "127.0.0.1:22267"}, "gui": {"webapp": "alas"}}]}
HEALTHY = {"android": True, "androidId": "s1", "adb": True, "booted": True, "sf": "100",
           "sfHung": False, "uiHung": False, "net": True}


class AndroidTestCase(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name)
        self.env = dict(os.environ)
        os.environ.update({"HOME": str(self.home), "HYPRAZUR_PATH": str(REPO), "PATH": str(self.home / "nobin")})
        os.environ.pop("HYPRLAND_INSTANCE_SIGNATURE", None)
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

    def test_android_gone_or_adb_silent_is_dead(self):
        for bad in ({"android": False, "androidId": ""}, {"adb": False}):
            h = self.health()
            p = dict(HEALTHY, **bad)
            h.decide(p, 0)
            self.assertEqual(h.decide(p, 15), "restart", bad)

    def test_android_restarted_underneath_relaunches(self):
        h = self.health()
        self.assertEqual(h.decide(dict(HEALTHY, androidId="s2"), 0), "relaunch")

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

    def test_system_ui_not_responding_is_dead(self):
        h = self.health()
        hung = dict(HEALTHY, uiHung=True)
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
        dead = dict(HEALTHY, android=False)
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


class TestOpenGame(AndroidTestCase):
    def supervisor(self, running):
        opened = []
        self.a.open_game = lambda package: opened.append(package) or True
        sup = self.a.Supervisor(self.a.validate_profile("azurlane", GOOD), self.a.DEFAULTS)
        sup.app_running = lambda: running
        return sup, opened

    def test_opens_the_game_nobody_opened(self):
        sup, opened = self.supervisor(running=False)
        sup.open_game(grace=0)
        self.assertEqual(opened, [GOOD["package"]])

    def test_leaves_the_game_to_the_bot_that_opened_it(self):
        sup, opened = self.supervisor(running=True)
        sup.open_game(grace=45)
        self.assertEqual(opened, [])


class TestDesktop(AndroidTestCase):
    def test_entry(self):
        self.write_profile("azurlane", GOOD)
        result = self.a.cmd_entry("azurlane")
        text = (self.a.APPS / result["desktop"]).read_text()
        self.assertIn("Name=Azur Lane\n", text)
        self.assertIn('Exec="hyprazur" android launch azurlane\n', text)
        self.assertIn("[Desktop Action stop]", text)
        self.assertIn("Icon=applications-games\n", text)
        self.assertIn("StartupWMClass=Waydroid\n", text)               # App Rules matches the window
        icon = self.home / "al.png"
        icon.write_bytes(b"png")
        self.write_profile("azurlane", dict(GOOD, icon="~/al.png"))
        text = (self.a.APPS / self.a.cmd_entry("azurlane")["desktop"]).read_text()
        self.assertIn(f"Icon={icon}\n", text)


class TestLaunch(AndroidTestCase):
    def fake_units(self, android):
        """Session target up; Android's unit reports `android`. Records systemctl verbs."""
        calls, up = [], {self.a.TARGET}
        self.a.installed = lambda: True
        self.a.shutil.which = lambda name: "/usr/bin/" + name
        self.a.unit_active = lambda unit: unit in up
        self.a.unit_show = lambda unit, *props: dict(android)
        self.a.show_ui = lambda: calls.append("show")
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
        self.assertEqual(calls, ["show", "open"])

    def test_reopen_right_after_closing_starts_over(self):
        # Window closed, watchdog hasn't stopped the session yet: a fresh start, not "already up".
        calls = self.fake_units({"ActiveState": "inactive", "Result": "success", "Job": ""})
        self.assertNotIn("already", self.a.cmd_launch("azurlane"))
        self.assertEqual(calls, ["stop", "reset-failed", "start"])

    def test_android_starting_is_not_ending(self):
        self.fake_units({"ActiveState": "inactive", "Result": "success", "Job": "42"})
        self.assertFalse(self.a.session_ending())
        self.fake_units({"ActiveState": "failed", "Result": "exit-code", "Job": ""})
        self.assertTrue(self.a.session_ending())


class TestWaydroid(AndroidTestCase):
    def test_window_closed_only_after_it_was_seen_and_stays_gone(self):
        w = self.a.WindowWatch()
        other = [{"class": "kitty"}]
        self.assertFalse(w.closed(other))                  # not open yet (booting)
        self.assertFalse(w.closed(other))
        self.assertFalse(w.closed([{"class": "Waydroid"}]))
        self.assertFalse(w.closed(None))                   # Hyprland didn't answer: no verdict
        self.assertFalse(w.closed(other))                  # one tick gone: maybe redrawing
        self.assertTrue(w.closed(other))
        w.reset()                                          # restarted: wait for the new window
        self.assertFalse(w.closed(other))
        self.assertFalse(w.closed([{"class": "waydroid.com.YoStarEN.AzurLane"}]))

    def test_refuses_without_its_protections(self):
        self.a.installed = lambda: False
        self.assertIn("isn't set up", self.a.waydroid_unsafe())
        self.a.installed = lambda: True
        self.a.WAYDROID_DATA = self.home / "data"
        self.assertIn("isn't mounted", self.a.waydroid_unsafe())
        real_ismount = os.path.ismount
        self.addCleanup(setattr, os.path, "ismount", real_ismount)
        os.path.ismount = lambda path: True
        self.a.WAYDROID_SECCOMP = self.home / "waydroid.seccomp"
        self.a.WAYDROID_SECCOMP.write_text("2\nblacklist\nreboot\n")
        self.assertIn("shutdown rule", self.a.waydroid_unsafe())
        self.a.WAYDROID_SECCOMP.write_text("2\nblacklist\nioctl errno 0 [1,0x8004587d,==]\n")
        self.assertEqual(self.a.waydroid_unsafe(), "")

    def test_props_set_only_what_differs(self):
        sets = []
        self.a.adb_shell = lambda cmd, timeout=8: "1280\n720\ntrue\n"   # multi_windows on, suspend unset
        self.a.ok = lambda cmd, timeout=10: sets.append(cmd[3:]) or True
        self.assertTrue(self.a.apply_waydroid_props(self.a.DEFAULTS))
        self.assertEqual(sets, [["persist.waydroid.multi_windows", "false"], ["persist.waydroid.suspend", "false"]])
        sets.clear()
        self.a.adb_shell = lambda cmd, timeout=8: "1280\n720\nfalse\nfalse"
        self.assertFalse(self.a.apply_waydroid_props(self.a.DEFAULTS))
        self.assertEqual(sets, [])

    def test_probe_sees_the_game_not_responding(self):
        sup = self.a.Supervisor(self.a.validate_profile("azurlane", GOOD), self.a.DEFAULTS)
        self.a.unit_show = lambda unit, *props: {"ActiveState": "active", "InvocationID": "s1"}
        self.a.host_online = lambda: False
        self.a.adb_shell = lambda cmd, timeout=8: "1\n100\n0\n0\n1"
        p = sup.probe()
        self.assertTrue(p["booted"] and p["gameHung"])
        self.assertFalse(p["sfHung"] or p["uiHung"])


class TestSettings(AndroidTestCase):
    def test_feature_settings_defaults(self):
        cfg = self.a.feature_settings()
        self.assertEqual((cfg["width"], cfg["height"], cfg["maxRestarts"]), (1280, 720, 3))
        self.assertTrue(cfg["performance"])
        self.assertEqual(self.a.SERIAL, "192.168.240.112:5555")

    def hold_env(self, alive=True, listed=True, available=True):
        """PerformanceHold against a fake powerprofilesctl."""
        a = self.a
        state = {"listed": listed}

        procs = {}

        class Proc:
            def __init__(self, *args, **kw):
                self.returncode = None if alive else 1
                self.terminated = False
                self.pid = 900000 + len(procs)          # never signalled: killpg is faked below
                procs[self.pid] = self
            def poll(self): return self.returncode
            def terminate(self): self.terminated, self.returncode = True, -15
            def wait(self, timeout=None): return self.returncode
            def kill(self): pass

        def run(cmd, timeout=10):
            if cmd[:2] == ["powerprofilesctl", "list"]:
                return mock.Mock(returncode=0, stdout="* balanced:\n" + ("  performance:\n" if available else ""))
            if state["listed"] is None:
                return None                                   # couldn't ask
            return mock.Mock(returncode=0, stdout=('aa{sv} 1 3 "Reason" s "%s"' % a.PerformanceHold.REASON) if state["listed"] else "aa{sv} 0")
        patches = [mock.patch.object(a, "run", run), mock.patch.object(a.subprocess, "Popen", Proc),
                   mock.patch.object(a.os, "killpg", lambda pid, sig: procs[pid].terminate()),
                   mock.patch.object(a.time, "sleep", lambda s: None), mock.patch.object(a, "log", lambda m: None)]
        for p in patches:
            p.start()
            self.addCleanup(p.stop)
        a.PerformanceHold.CONFIRM = 0.05
        return state

    def test_performance_hold_needs_the_daemons_word(self):
        self.hold_env(alive=True, listed=True)
        hold = self.a.PerformanceHold(True)
        self.assertTrue(hold.take())
        hold.release()
        self.assertIsNone(hold.proc)

    def test_performance_hold_alive_but_not_listed_is_not_held(self):
        self.hold_env(alive=True, listed=False)
        self.assertFalse(self.a.PerformanceHold(True).take())

    def test_performance_hold_refused_or_missing_runs_without(self):
        self.hold_env(alive=False)
        self.assertFalse(self.a.PerformanceHold(True).take())
        self.hold_env(available=False)
        self.assertFalse(self.a.PerformanceHold(True).take())

    def test_a_hand_picked_profile_wins(self):
        state = self.hold_env()
        hold = self.a.PerformanceHold(True)
        hold.take()
        state["listed"] = False                 # the daemon dropped it: you chose a profile
        hold.check()
        self.assertTrue(hold.dropped)
        self.assertIsNone(hold.proc)

    def test_not_being_able_to_ask_drops_nothing(self):
        state = self.hold_env()
        hold = self.a.PerformanceHold(True)
        hold.take()
        state["listed"] = None
        hold.check()
        self.assertFalse(hold.dropped)
        self.assertIsNotNone(hold.proc)

    def test_a_pause_before_the_take_wins(self):
        self.hold_env()
        hold = self.a.PerformanceHold(True)
        hold.pause()
        self.assertFalse(hold.take())
        self.assertIsNone(hold.proc)

    def test_a_pause_during_the_confirmation_wins(self):
        self.hold_env()
        hold = self.a.PerformanceHold(True)
        real_held = hold.held

        def held_then_paused():
            answer = real_held()
            hold.pause()            # the main loop gives up while the take is confirming
            return answer
        hold.held = held_then_paused
        before = set(self.a.threading.enumerate())
        hold.take()
        for t in set(self.a.threading.enumerate()) - before:
            t.join(timeout=2)
        self.assertIsNone(hold.proc)

    def test_a_release_while_a_take_holds_the_lock_finishes_after_it(self):
        self.hold_env()
        hold = self.a.PerformanceHold(True)
        hold.take()                                     # held
        before = set(self.a.threading.enumerate())
        with hold.lock:                                 # a take still has the lock…
            hold.release()                              # …so release can't wait for it
            self.assertIsNotNone(hold.proc)
        for t in set(self.a.threading.enumerate()) - before:
            t.join(timeout=2)
        self.assertIsNone(hold.proc)                    # _finish let go of it afterwards

    def test_give_up_pauses_the_hold_and_records_the_run(self):
        hold = mock.Mock()
        sup = self.a.Supervisor({"name": "Game"}, {"maxRestarts": 3, "windowMinutes": 30}, hold)
        with mock.patch.object(self.a, "notify", lambda *a, **k: None), \
             mock.patch.object(self.a, "unit_show", lambda *a: {"InvocationID": "run-2"}):
            sup.give_up("Android keeps failing")
        hold.pause.assert_called_once()
        self.assertEqual(sup.health.gave_up_on, "run-2")

    def test_give_up_without_an_answer_from_systemd_never_recovers_a_wrong_run(self):
        sup = self.a.Supervisor({"name": "Game"}, {"maxRestarts": 3, "windowMinutes": 30}, mock.Mock())
        sup.health.android_id = "run-1"
        with mock.patch.object(self.a, "notify", lambda *a, **k: None), \
             mock.patch.object(self.a, "unit_show", lambda *a: {}), \
             mock.patch.object(self.a.time, "sleep", lambda s: None):
            sup.give_up("Android keeps failing")
        self.assertEqual(sup.health.gave_up_on, "")     # unknown: no automatic recovery (never a wrong run)
        self.assertTrue(sup.health.gave_up)             # really given up (also after a failed recovery)
        with mock.patch.object(self.a, "notify", lambda *a, **k: None), \
             mock.patch.object(self.a, "unit_show", lambda *a: {"ActiveState": "inactive", "InvocationID": "run-7"}):
            sup.give_up("Android didn't finish starting")
        self.assertEqual(sup.health.gave_up_on, "run-7")      # systemd keeps a stopped unit's last run

    def test_no_adb_without_the_shared_server(self):
        ran = []
        self.a._adb.update(down_until=0.0, warned_at=None)
        with mock.patch.object(self.a, "tcp_ready", lambda hp: False), \
             mock.patch.object(self.a, "user_unit", lambda *a, **k: True), \
             mock.patch.object(self.a, "run", lambda cmd, timeout=10: ran.append(cmd)), \
             mock.patch.object(self.a.time, "sleep", lambda s: None), \
             mock.patch.object(self.a, "log", lambda m: None):
            self.assertIsNone(self.a.adb("devices"))
            self.assertIsNone(self.a.adb("devices"))     # remembered: no second wait
        self.assertEqual(ran, [])                        # no client ever ran (it'd start its own server)
        self.a._adb.update(down_until=0.0, warned_at=None)

    def test_a_close_already_being_counted_survives_a_give_up(self):
        sup = self.a.Supervisor({"name": "Game"}, {"maxRestarts": 3, "windowMinutes": 30}, mock.Mock())
        sup.window.closed([{"class": "Waydroid"}])
        sup.window.closed([])                            # you closed it: one tick counted
        with mock.patch.object(self.a, "notify", lambda *a, **k: None), \
             mock.patch.object(self.a, "unit_show", lambda *a: {"InvocationID": "run-1"}):
            sup.give_up("Android keeps failing")
        self.assertTrue(sup.window.closed([]))           # still closes the session

    def test_give_up_keeps_the_session(self):
        sup = self.a.Supervisor({"name": "Game"}, {"maxRestarts": 3, "windowMinutes": 30}, mock.Mock())
        sup.window.closed([{"class": "Waydroid"}])      # the window was seen…
        with mock.patch.object(self.a, "notify", lambda *a, **k: None), \
             mock.patch.object(self.a, "unit_show", lambda *a: {"InvocationID": "run-1"}):
            sup.give_up("Android didn't finish starting")
        for _ in range(5):                               # …and restart() closed it: not you
            self.assertFalse(sup.window.closed([]))

    def test_adb_server_is_its_own_unit(self):
        up, started = [False], []
        def user_unit(verb, unit, *extra, timeout=60):
            started.append((verb, unit))
            up[0] = True
            return True
        with mock.patch.object(self.a, "tcp_ready", lambda hp: up[0]), mock.patch.object(self.a, "user_unit", user_unit):
            self.a.adb_server()
            self.a.adb_server()                          # answering: nothing to start
        self.assertEqual(started, [("start", "hyprazur-adb.service")])
        unit = (REPO / "default/systemd/user/hyprazur-adb.service").read_text()
        self.assertIn("server nodaemon", unit)
        self.assertIn("Restart=always", unit)
        self.assertIn("StartLimitBurst", unit)
        self.assertIn("hyprazur-adb.service", (REPO / "migrations/0015-adb-server-unit-link.sh").read_text())
        self.assertIn("hyprazur-adb.service", (REPO / "default/systemd/user/hyprazur-android.target").read_text())

    def test_health_recovers_only_on_a_new_healthy_run(self):
        h = self.a.Health(3, 1800)
        h.gave_up, h.gave_up_on = True, "run-2"
        good = {"android": True, "adb": True, "booted": True, "androidId": "run-2"}
        self.assertIsNone(h.decide(good, 0))                    # the run it gave up on
        self.assertIsNone(h.decide({**good, "androidId": "run-3", "uiHung": True}, 0))
        self.assertIsNone(h.decide({**good, "androidId": "run-3"}, 0))         # healthy once: not yet
        self.assertIsNone(h.decide({**good, "androidId": "run-4"}, 0))         # another run: counts from 1
        self.assertEqual(h.decide({**good, "androidId": "run-4"}, 0), "recovered")
        self.assertFalse(h.gave_up)
        h.gave_up, h.gave_up_on = True, ""                       # don't know which run: never
        self.assertIsNone(h.decide({**good, "androidId": "run-9"}, 0))

if __name__ == "__main__":
    unittest.main()
