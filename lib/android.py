#!/usr/bin/env python3
"""HyprAzur Android: Android games (Android Studio's emulator) that start, heal and stop as one.

A game is a profile, ~/.config/hyprazur/android/<id>.json:

    {"name": "Azur Lane", "package": "com.YoStarEN.AzurLane", "icon": "~/path/icon.png",
     "companions": [{"id": "alas", "exec": ["~/env/bin/python", "gui.py"], "cwd": "~/AzurLaneAutoScript",
                     "ready": {"tcp": "127.0.0.1:22267"}, "gui": {"webapp": "alas"}}]}

`launch` starts hyprazur-android.target: the emulator (a supervised user unit) and
this file's watchdog. The watchdog waits for Android, opens the game, starts the
companions (bots and the like, which only ever run with their game), restarts
Android when it hangs, crashes or loses internet, and stops everything once you
close the emulator window.

The SDK lives in ~/.local/share/android-sdk, the virtual phone ("AVD") is named
hyprazur; adb sees it as emulator-5554.

Usage: android.py list | status | launch <id> | stop | repair [net|full]
       android.py entry <id>          launcher entry for the game
       android.py setup-user [image]  SDK, emulator and the AVD; first boot (run in a terminal:
                                      Google's licenses are shown for you to accept)
       android.py preflight | emulator-exec | watchdog | companion-exec <id>.<companion>   (units)
"""

import configparser
import hashlib
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
import zipfile
from collections import deque
from pathlib import Path

LIB = Path(__file__).resolve().parent
sys.path.insert(0, str(LIB))

HOME = Path.home()
HYPRAZUR = Path(os.environ.get("HYPRAZUR_PATH", HOME / ".local/share/hyprazur"))
PROFILES = HOME / ".config/hyprazur/android"
STATE = HOME / ".local/state/hyprazur/android"
ACTIVE = STATE / "active.json"
APPS = HOME / ".local/share/applications"
ENTRY_PREFIX = "hyprazur-android-"

SDK = Path(os.environ.get("ANDROID_HOME") or HOME / ".local/share/android-sdk")
AVD = "hyprazur"
AVD_HOME = Path(os.environ.get("ANDROID_AVD_HOME") or HOME / ".android/avd")
AVD_DIR = AVD_HOME / f"{AVD}.avd"
EMULATOR_BIN = SDK / "emulator/emulator"
SDKMANAGER = SDK / "cmdline-tools/latest/bin/sdkmanager"
AVDMANAGER = SDK / "cmdline-tools/latest/bin/avdmanager"
REPOSITORY = "https://dl.google.com/android/repository/"
# Play Store image; x86_64 images from Android 11 on run ARM apps (most games ship only ARM).
IMAGE = "system-images;android-34;google_apis_playstore;x86_64"
FALLBACK_IMAGE = "system-images;android-30;google_apis_playstore;x86_64"
PORT = 5554
SERIAL = f"emulator-{PORT}"
# The emulator's window class (Qt sets it; the emulator has no flag to change it). The
# desktop entries declare it, so App Rules picks a class that matches the game's window.
WINDOW_CLASS = "Emulator"
KVM = Path("/dev/kvm")

TARGET = "hyprazur-android.target"
EMULATOR = "hyprazur-android-emulator.service"
COMPANION = "hyprazur-android-companion@{}.service"

ID_RE = re.compile(r"^[a-z0-9][a-z0-9-]{0,39}$")
PKG_RE = re.compile(r"^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$")
HOSTPORT_RE = re.compile(r"^[A-Za-z0-9.-]+:\d{1,5}$")

TICK = 5            # seconds between checks that the emulator is still open
CHECK_EVERY = 3     # health check every CHECK_EVERY ticks
BOOT_TIMEOUT = 180  # seconds for Android to boot (a cold boot takes ~30-60)
FIRST_BOOT_TIMEOUT = 600
DEFAULTS = {"maxRestarts": 3, "windowMinutes": 30, "width": 1280, "height": 720, "density": 240,
            "memory": 4096, "cores": 4}


# ------------------------------------------------------------------ helpers --

def log(msg: str) -> None:
    print(msg, file=sys.stderr, flush=True)


def run(cmd: list[str], timeout: float = 10) -> subprocess.CompletedProcess | None:
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    except (OSError, subprocess.TimeoutExpired):
        return None


def ok(cmd: list[str], timeout: float = 10) -> bool:
    r = run(cmd, timeout)
    return r is not None and r.returncode == 0


def notify(summary: str, body: str = "", urgency: str = "normal") -> None:
    run(["notify-send", "-a", "HyprAzur", "-i", "applications-games", "-u", urgency, summary, body], 5)


def user_unit(verb: str, unit: str, *extra: str, timeout: float = 60) -> bool:
    return ok(["systemctl", "--user", verb, *extra, unit], timeout)


def unit_active(unit: str) -> bool:
    return ok(["systemctl", "--user", "is-active", "--quiet", unit], 5)


def unit_show(unit: str, *props: str) -> dict:
    r = run(["systemctl", "--user", "show", unit, *(f"-p{p}" for p in props)], 5)
    out = {}
    for line in (r.stdout if r else "").splitlines():
        key, _, value = line.partition("=")
        out[key] = value
    return out


def expand(path: str) -> str:
    return os.path.expandvars(os.path.expanduser(path))


def feature_settings() -> dict:
    """android.* from System Settings, falling back to defaults if settings can't be read."""
    out = dict(DEFAULTS)
    try:
        import settings
        schema = settings.load_schema()
        eff = settings.effective_flat(settings.flatten(settings.load_user(), schema), schema)
        out.update({"maxRestarts": eff["android.repair.maxRestarts"],
                    "windowMinutes": eff["android.repair.windowMinutes"],
                    "width": eff["android.width"], "height": eff["android.height"],
                    "density": eff["android.density"], "memory": eff["android.memory"],
                    "cores": eff["android.cores"]})
    except Exception as exc:  # noqa: BLE001 - a broken settings.json must not stop the game
        log(f"using default Android settings ({exc})")
    return out


# ----------------------------------------------------------------- profiles --

def validate_profile(game_id: str, data) -> dict:
    if not ID_RE.fullmatch(game_id):
        raise ValueError(f"not a game id: {game_id!r} (lowercase letters, digits, dashes)")
    if not isinstance(data, dict):
        raise ValueError(f"{game_id}: the profile must be a JSON object")
    package = data.get("package")
    if not isinstance(package, str) or not PKG_RE.fullmatch(package):
        raise ValueError(f"{game_id}: \"package\" must be an Android package name like com.example.game")
    companions = []
    for c in data.get("companions") or []:
        if not isinstance(c, dict) or not isinstance(c.get("id"), str) or not ID_RE.fullmatch(c["id"]):
            raise ValueError(f"{game_id}: each companion needs an \"id\" (lowercase letters, digits, dashes)")
        cmd = c.get("exec")
        if not isinstance(cmd, list) or not cmd or not all(isinstance(a, str) and a for a in cmd):
            raise ValueError(f"{game_id}.{c['id']}: \"exec\" must be a list like [\"/path/python\", \"gui.py\"]")
        ready = (c.get("ready") or {}).get("tcp", "")
        if ready and not HOSTPORT_RE.match(ready):
            raise ValueError(f"{game_id}.{c['id']}: \"ready.tcp\" must look like 127.0.0.1:22267")
        webapp = (c.get("gui") or {}).get("webapp", "")
        if webapp and not ID_RE.fullmatch(webapp):
            raise ValueError(f"{game_id}.{c['id']}: \"gui.webapp\" must be a web app id")
        companions.append({"id": c["id"], "exec": cmd, "cwd": c.get("cwd") or "~", "ready": ready, "webapp": webapp})
    if len({c["id"] for c in companions}) != len(companions):
        raise ValueError(f"{game_id}: companion ids must be unique")
    return {
        "id": game_id,
        "name": str(data.get("name") or game_id),
        "package": package,
        "icon": str(data.get("icon") or ""),
        # A companion (e.g. a bot) restarts the game itself; two restarters would fight.
        "keepAlive": bool(data.get("keepAlive", not companions)),
        "companions": companions,
        "setup": str(data.get("setup") or ""),
    }


def load_profile(game_id: str) -> dict:
    if not ID_RE.fullmatch(game_id):
        raise ValueError(f"not a game id: {game_id!r}")
    path = PROFILES / f"{game_id}.json"
    if not path.is_file():
        raise ValueError(f"no Android game called {game_id} (expected {path})")
    try:
        data = json.loads(path.read_text())
    except json.JSONDecodeError as exc:
        raise ValueError(f"{path}: {exc}") from None
    return validate_profile(game_id, data)


def profiles() -> list:
    out = []
    for f in sorted(PROFILES.glob("*.json")):
        try:
            p = load_profile(f.stem)
            out.append({"id": p["id"], "name": p["name"], "package": p["package"],
                        "companions": [c["id"] for c in p["companions"]]})
        except ValueError as exc:
            out.append({"id": f.stem, "error": str(exc)})
    return out


def read_active() -> str:
    try:
        game = json.loads(ACTIVE.read_text()).get("game", "")
        return game if ID_RE.fullmatch(game) else ""
    except (OSError, ValueError, AttributeError):
        return ""


# ----------------------------------------------------------------- emulator --

def installed() -> bool:
    return EMULATOR_BIN.is_file() and (AVD_DIR / "config.ini").is_file()


def platform_tools_shim() -> None:
    """The emulator calls an SDK without platform-tools/ invalid and won't start. Rather than install
    Google's (a second adb that keeps killing the system one's server), point it at the system adb."""
    tools = SDK / "platform-tools"
    adb = tools / "adb"
    system_adb = shutil.which("adb")
    tools.mkdir(parents=True, exist_ok=True)
    if system_adb and not adb.exists():
        adb.unlink(missing_ok=True)  # a dangling link
        adb.symlink_to(system_adb)


def read_ini(path: Path) -> dict:
    """AVD .ini files: key=value lines, no sections."""
    out = {}
    try:
        for line in path.read_text().splitlines():
            key, sep, value = line.partition("=")
            if sep:
                out[key.strip()] = value.strip()
    except OSError:
        pass
    return out


def avd_config(cfg: dict) -> dict:
    """The AVD hardware HyprAzur manages; everything else in config.ini is left alone."""
    return {
        "hw.lcd.width": str(cfg["width"]), "hw.lcd.height": str(cfg["height"]),
        "hw.lcd.density": str(cfg["density"]),
        "hw.ramSize": f"{cfg['memory']}M", "hw.cpu.ncore": str(cfg["cores"]),
        "hw.gpu.enabled": "yes", "hw.gpu.mode": "host",
        "hw.keyboard": "yes", "hw.mainKeys": "no", "showDeviceFrame": "no",
        # No virtual mic: otherwise qemu holds a capture stream open on the host's mic for as
        # long as the emulator runs, and the mic-in-use indicator never goes off.
        "hw.audioInput": "no",
        "disk.dataPartition.size": "64G",  # games download many GB of assets (Azur Lane: 28 GB)
        "fastboot.forceColdBoot": "yes",
    }


def write_avd_config(cfg: dict) -> bool:
    """Merge avd_config() into the AVD's config.ini. True if something changed."""
    path = AVD_DIR / "config.ini"
    current = read_ini(path)
    want = avd_config(cfg)
    if all(current.get(k) == v for k, v in want.items()):
        return False
    lines = []
    for line in path.read_text().splitlines():
        key = line.partition("=")[0].strip()
        if key in want:
            continue
        lines.append(line)
    lines += [f"{k}={v}" for k, v in want.items()]
    path.write_text("\n".join(lines) + "\n")
    return True


def emulator_args() -> list[str]:
    # -no-snapshot: always a cold boot. A quick-boot snapshot can save a hung Android and
    # bring it back next time, or roll game data back to the snapshot.
    # -WiFiPacketStream: Wi-Fi through the emulator's own virtio network instead of netsimd,
    # which otherwise burns ~2 cores relaying a game's downloads.
    return [str(EMULATOR_BIN), "-avd", AVD, "-port", str(PORT), "-no-snapshot", "-gpu", "host",
            "-no-boot-anim", "-netdelay", "none", "-netspeed", "full", "-feature", "-WiFiPacketStream"]


def adb_shell(command: str, timeout: float = 8) -> str | None:
    r = run(["adb", "-s", SERIAL, "shell", command], timeout)
    if r is None or r.returncode != 0:
        return None
    return r.stdout.strip()


def host_online() -> bool:
    return ok(["ping", "-c1", "-W2", "1.1.1.1"], 5)


def guest_online() -> bool:
    # A hostname, so the emulator's DNS is tested too.
    return adb_shell("ping -c1 -W3 connectivitycheck.gstatic.com >/dev/null 2>&1 && echo ok", 10) == "ok"


def net_repair() -> None:
    """The emulator's network is its own (no host setup to repair): reconnect Android's side."""
    adb_shell("cmd connectivity airplane-mode enable; sleep 2; cmd connectivity airplane-mode disable", 15)


def open_game(package: str) -> bool:
    out = adb_shell(f"am start -n $(cmd package resolve-activity --brief "
                    f"-c android.intent.category.LAUNCHER {package} | tail -n1)", 20)
    return out is not None and "Error" not in out


def stay_awake() -> None:
    # Android's own screen-off pauses the game (and anything automating it).
    adb_shell("svc power stayon true; settings put system screen_off_timeout 2147483647", 10)


def emulator_closed() -> bool:
    """The emulator exited cleanly: its window was closed (a crash leaves the unit failed or restarting)."""
    s = unit_show(EMULATOR, "ActiveState", "Result")
    return s.get("ActiveState") == "inactive" and s.get("Result") == "success"


def emulator_gave_up() -> bool:
    """The emulator crashed and systemd stopped restarting it (start limit hit, or preflight refused)."""
    return unit_show(EMULATOR, "ActiveState").get("ActiveState") == "failed"


def session_ending(wait: float = 35) -> bool:
    """The session is still up but its emulator is gone (closed, or crashed for good): the watchdog
    notices within TICK seconds and stops it. Waits out an emulator that's still shutting down."""
    deadline = time.monotonic() + wait
    while True:
        s = unit_show(EMULATOR, "ActiveState", "Result", "Job")
        if s.get("Job"):                     # being started (or stopped and restarted): not ending
            return False
        state = s.get("ActiveState")
        if state != "deactivating" or time.monotonic() > deadline:
            return state == "failed" or (state == "inactive" and s.get("Result") == "success")
        time.sleep(0.5)


def hypr_clients() -> list | None:
    try:
        import settings
        raw = settings.hypr_request("j/clients")
    except Exception:  # noqa: BLE001
        raw = None
    if raw is None:
        r = run(["hyprctl", "clients", "-j"], 5)
        raw = r.stdout if r and r.returncode == 0 else None
    try:
        return json.loads(raw) if raw else None
    except ValueError:
        return None


def close_windows(window_class: str) -> None:
    for c in hypr_clients() or []:
        if window_class and c.get("class") == window_class and c.get("address"):
            run(["hyprctl", "dispatch", f'hl.dsp.window.close({{ window = "address:{c["address"]}" }})'], 5)


def webapp_class(webapp: str) -> str:
    try:
        import webapps
        return next((e["windowClass"] for e in webapps.entries() if e["id"] == webapp), "")
    except Exception:  # noqa: BLE001
        return ""


def tcp_ready(hostport: str) -> bool:
    host, _, port = hostport.rpartition(":")
    try:
        with socket.create_connection((host, int(port)), timeout=2):
            return True
    except OSError:
        return False


# --------------------------------------------------------------- the logic --

class Health:
    """Turns probe results into one repair action. No I/O, so tests drive it with fake probes.

    probe: {"emulator": bool, "emulatorId": str, "adb": bool, "booted": bool, "sf": str,
            "sfHung": bool, "net": bool|None (None = not checked)}
    actions: net-repair | relaunch | restart | give-up | None
    """

    def __init__(self, max_restarts: int, window_s: float):
        self.max_restarts = max_restarts
        self.window_s = window_s
        self.restarts = deque()
        self.emulator_id = ""
        self.gave_up = False
        self.dead = 0
        self.net_fails = 0
        self.net_repairs = 0
        self.sf_pid = ""
        self.sf_changes = deque()

    def started(self, emulator_id: str, sf_pid: str = "") -> None:
        """Called after a (re)launch: a new baseline."""
        self.emulator_id, self.sf_pid = emulator_id, sf_pid
        self.dead = self.net_fails = 0
        self.sf_changes.clear()

    def _sf_flapping(self, pid: str, now: float) -> bool:
        if pid and self.sf_pid and pid != self.sf_pid:
            self.sf_changes.append(now)
        if pid:
            self.sf_pid = pid
        while self.sf_changes and now - self.sf_changes[0] > 120:
            self.sf_changes.popleft()
        return len(self.sf_changes) >= 3

    def allow_restart(self, now: float) -> bool:
        while self.restarts and now - self.restarts[0] > self.window_s:
            self.restarts.popleft()
        if len(self.restarts) >= self.max_restarts:
            self.gave_up = True
            return False
        self.restarts.append(now)
        return True

    def _restart(self, action: str, now: float) -> str:
        self.dead = self.net_fails = self.net_repairs = 0
        return action if self.allow_restart(now) else "give-up"

    def decide(self, p: dict, now: float) -> str | None:
        if self.gave_up:
            return None
        # The emulator crashed and systemd restarted it: Android is back, the game isn't.
        if p.get("emulator") and p.get("emulatorId") and self.emulator_id and p["emulatorId"] != self.emulator_id:
            return self._restart("relaunch", now)
        dead = (not p.get("emulator") or not p.get("adb") or not p.get("booted") or p.get("sfHung")
                or self._sf_flapping(p.get("sf", ""), now))
        self.dead = self.dead + 1 if dead else 0
        if self.dead >= 2:
            return self._restart("restart", now)
        if dead:
            return None
        if p.get("net") is False:
            self.net_fails += 1
            if self.net_fails >= 2:
                self.net_fails = 0
                self.net_repairs += 1
                if self.net_repairs > 2:
                    return self._restart("restart", now)
                return "net-repair"
        elif p.get("net"):
            self.net_fails = self.net_repairs = 0
        return None


class Supervisor:
    def __init__(self, profile: dict, cfg: dict):
        self.p = profile
        self.cfg = cfg
        self.health = Health(int(cfg["maxRestarts"]), float(cfg["windowMinutes"]) * 60)
        self.gui_opened: set[str] = set()

    # -- bring-up ---------------------------------------------------------
    def wait_boot(self, deadline: float) -> bool:
        while time.monotonic() < deadline:
            if adb_shell("getprop sys.boot_completed", 5) == "1":
                return True
            if emulator_closed() or emulator_gave_up():
                return False
            time.sleep(3)
        return False

    def bring_up(self) -> bool:
        """Emulator running -> Android booted -> game open -> companions. False if Android never booted."""
        if not unit_active(EMULATOR):
            user_unit("reset-failed", EMULATOR)
            user_unit("start", EMULATOR, "--no-block")
        if not self.wait_boot(time.monotonic() + BOOT_TIMEOUT):
            return False
        stay_awake()
        if not open_game(self.p["package"]):
            notify(f"{self.p['name']}: couldn't open the game", f"Is {self.p['package']} installed?")
        for c in self.p["companions"]:
            user_unit("restart", COMPANION.format(f"{self.p['id']}.{c['id']}"), "--no-block")
            if c["webapp"]:
                threading.Thread(target=self.open_gui, args=(c,), daemon=True).start()
        sf = adb_shell("pidof surfaceflinger") or ""
        self.health.started(unit_show(EMULATOR, "InvocationID").get("InvocationID", ""), sf)
        return True

    def open_gui(self, c: dict) -> None:
        """Open a companion's web GUI once it answers (and only if it isn't open already)."""
        deadline = time.monotonic() + 300
        while time.monotonic() < deadline:
            if not c["ready"] or tcp_ready(c["ready"]):
                cls = webapp_class(c["webapp"])
                if not (cls and any(w.get("class") == cls for w in hypr_clients() or [])):
                    run([str(HYPRAZUR / "bin/hyprazur"), "webapp", "open", c["webapp"]], 15)
                self.gui_opened.add(c["webapp"])
                return
            time.sleep(3)
        log(f"{c['id']} never answered on {c['ready']}")

    # -- repairs -------------------------------------------------------------
    def stop_companions(self) -> None:
        user_unit("stop", COMPANION.format(f"{self.p['id']}.*"))

    def restart(self, reason: str, stop_emulator: bool = True) -> None:
        notify(f"{self.p['name']}: restarting Android", reason)
        log(f"restart ({'full' if stop_emulator else 'relaunch'}): {reason}")
        self.stop_companions()
        if stop_emulator:
            user_unit("stop", EMULATOR, timeout=45)
        while not self.bring_up():
            if emulator_closed() and not stop_emulator:
                return
            if not self.health.allow_restart(time.monotonic()):
                self.give_up("Android didn't finish starting")
                return
            notify(f"{self.p['name']}: Android didn't start", "Trying again…")
            user_unit("stop", EMULATOR, timeout=45)

    def give_up(self, why: str) -> None:
        notify(f"{self.p['name']}: stopped repairing Android",
               f"{why}. Too many restarts in {self.cfg['windowMinutes']} minutes; "
               "close and reopen the game, or run: hyprazur android repair full", "critical")

    def probe(self) -> dict:
        s = unit_show(EMULATOR, "ActiveState", "InvocationID")
        p = {"emulator": s.get("ActiveState") == "active", "emulatorId": s.get("InvocationID", ""),
             "adb": False, "booted": False, "sf": "", "sfHung": False, "net": None}
        if p["emulator"]:
            # A hung SurfaceFlinger is alive but draws nothing: its dump times out.
            out = adb_shell("getprop sys.boot_completed; pidof surfaceflinger; "
                            "dumpsys -t 3 SurfaceFlinger --list 2>&1 | grep -c 'DUMP TIMEOUT'; true")
            if out is not None:
                lines = out.splitlines() + ["", "", ""]
                p.update(adb=True, booted=lines[0].strip() == "1", sf=lines[1].strip(),
                         sfHung=lines[2].strip() not in ("", "0"))
                if host_online():
                    p["net"] = guest_online()
        return p

    def app_running(self) -> bool:
        return bool(adb_shell(f"pidof {self.p['package']}"))

    # -- main loop -------------------------------------------------------------
    def shutdown(self) -> None:
        log("emulator closed: stopping")
        self.stop_companions()
        for c in self.p["companions"]:
            if c["webapp"] in self.gui_opened:
                close_windows(webapp_class(c["webapp"]))
        notify(f"{self.p['name']} closed", "Android and its companions were stopped.")
        user_unit("stop", TARGET, "--no-block")

    def run(self) -> int:
        notify(f"Starting {self.p['name']}…", "Android is booting.")
        if not self.bring_up():
            if emulator_closed():
                self.shutdown()
                return 0
            if not self.health.allow_restart(time.monotonic()):
                self.give_up("Android didn't finish starting")
            else:
                self.restart("Android didn't finish starting")
        tick = 0
        while True:
            time.sleep(TICK)
            if emulator_closed():
                self.shutdown()
                return 0
            tick += 1
            if tick % CHECK_EVERY:
                continue
            now = time.monotonic()
            probe = self.probe()
            action = self.health.decide(probe, now)
            if action:
                log(f"probe {json.dumps(probe)} -> {action}")
            if action == "net-repair":
                notify(f"{self.p['name']}: Android lost internet", "Reconnecting…")
                net_repair()
            elif action == "relaunch":
                self.restart("Android restarted by itself", stop_emulator=False)
            elif action == "restart":
                self.restart("Android stopped responding")
            elif action == "give-up":
                self.give_up("Android keeps failing")
            elif probe.get("booted") and self.p["keepAlive"] and not self.app_running():
                open_game(self.p["package"])


# ---------------------------------------------------------------- commands --

def cmd_watchdog() -> int:
    game = read_active()
    try:
        profile = load_profile(game) if game else None
    except ValueError as exc:
        notify("Android game didn't start", str(exc), "critical")
        profile = None
    if profile is None:
        log("no valid active game; stopping")
        user_unit("stop", TARGET, "--no-block")
        return 0
    return Supervisor(profile, feature_settings()).run()


def cmd_launch(game_id: str) -> dict:
    profile = load_profile(game_id)
    if not installed():
        raise ValueError("The Android emulator isn't set up yet: run hyprazur android setup")
    if not shutil.which("adb"):
        raise ValueError("adb is missing: run hyprazur android setup")
    current = read_active()
    if unit_active(TARGET) and session_ending():
        # Reopened right after closing the window: finish that shutdown, then start over.
        user_unit("stop", TARGET, timeout=60)
    if unit_active(TARGET):
        if current and current != game_id:
            raise ValueError(f"{current} is running; close it first (hyprazur android stop)")
        # Already up: bring the game to the front.
        open_game(profile["package"])
        return {"ok": True, "game": game_id, "already": True}
    STATE.mkdir(parents=True, exist_ok=True)
    ACTIVE.write_text(json.dumps({"game": game_id, "started": int(time.time())}) + "\n")
    user_unit("reset-failed", EMULATOR)
    if not user_unit("start", TARGET, "--no-block"):
        raise ValueError(f"couldn't start {TARGET} (run: hyprazur migrate)")
    return {"ok": True, "game": game_id}


def cmd_stop() -> dict:
    game = read_active()
    if game:
        try:
            for c in load_profile(game)["companions"]:
                if c["webapp"]:
                    close_windows(webapp_class(c["webapp"]))
        except ValueError:
            pass
    user_unit("stop", TARGET, timeout=60)
    return {"ok": True}


def cmd_status() -> dict:
    running = unit_active(EMULATOR)
    return {
        "installed": installed(),
        "running": unit_active(TARGET),
        "game": read_active(),
        "emulator": running,
        "booted": running and adb_shell("getprop sys.boot_completed", 5) == "1",
        "serial": SERIAL,
        "games": profiles(),
    }


def cmd_repair(kind: str) -> dict:
    if kind == "net":
        net_repair()
        return {"ok": True}
    if kind == "full":
        user_unit("stop", EMULATOR, timeout=45)
        user_unit("reset-failed", EMULATOR)
        good = user_unit("restart", "hyprazur-android-watchdog.service") if unit_active(TARGET) else True
        return {"ok": good}
    raise ValueError("usage: android.py repair net|full")


def check_kvm() -> None:
    if not os.access(KVM, os.R_OK | os.W_OK):
        raise ValueError(f"no access to {KVM} (hardware virtualization): run system/apply.sh --only android, "
                         "then log out and back in")


def cmd_preflight() -> int:
    """ExecStartPre of the emulator unit: refuse clearly before the emulator starts."""
    try:
        if not installed():
            raise ValueError("The Android emulator isn't set up: run hyprazur android setup")
        check_kvm()
    except ValueError as exc:
        log(str(exc))
        notify("Android can't start", str(exc), "critical")
        return 1
    platform_tools_shim()  # setups from before the shim existed
    if write_avd_config(feature_settings()):
        log("AVD hardware updated from settings")
    # An emulator started outside our unit (Android Studio) would take our port and AVD.
    if ok(["pgrep", "-f", f"qemu-system-.*-avd {AVD}( |$)"], 5):
        log(f"the {AVD} AVD is already running outside HyprAzur; close it first")
        notify("Android is already running", f"Close the other emulator using the {AVD} AVD.", "critical")
        return 1
    return 0


def cmd_emulator_exec() -> int:
    env = dict(os.environ, ANDROID_HOME=str(SDK), ANDROID_SDK_ROOT=str(SDK), ANDROID_AVD_HOME=str(AVD_HOME))
    # The emulator's bundled Qt only ships the X11 platform plugin.
    env["QT_QPA_PLATFORM"] = "xcb"
    args = emulator_args()
    os.execve(args[0], args, env)
    return 1  # not reached


def cmd_companion_exec(instance: str) -> int:
    game_id, _, cid = instance.partition(".")
    profile = load_profile(game_id)
    c = next((c for c in profile["companions"] if c["id"] == cid), None)
    if c is None:
        raise ValueError(f"{game_id} has no companion called {cid!r}")
    os.chdir(expand(c["cwd"]))
    args = [expand(a) for a in c["exec"]]
    os.execvp(args[0], args)
    return 1  # not reached


def cmd_entry(game_id: str) -> dict:
    from webapps import desktop_escape, exec_arg
    p = load_profile(game_id)
    icon = Path(expand(p["icon"])) if p["icon"] else None
    cli = HOME / ".local/bin/hyprazur"
    cli = str(cli) if cli.exists() else "hyprazur"
    lines = [
        "[Desktop Entry]", "Type=Application", f"Name={desktop_escape(p['name'])}",
        "Comment=Android game" + (", with " + ", ".join(c["id"] for c in p["companions"]) if p["companions"] else ""),
        f"Exec={exec_arg(cli)} android launch {game_id}",
        f"Icon={desktop_escape(str(icon)) if icon and icon.is_file() else 'applications-games'}",
        "Terminal=false", "Categories=Game;", f"StartupWMClass={WINDOW_CLASS}", "Actions=stop;",
        f"X-HyprAzur-Android={game_id}",
        "", "[Desktop Action stop]", f"Name=Stop {desktop_escape(p['name'])}",
        f"Exec={exec_arg(cli)} android stop",
    ]
    APPS.mkdir(parents=True, exist_ok=True)
    path = APPS / f"{ENTRY_PREFIX}{game_id}.desktop"
    path.write_text("\n".join(lines) + "\n")
    run(["update-desktop-database", str(APPS)])
    return {"ok": True, "desktop": path.name, "icon": bool(icon and icon.is_file())}


# -------------------------------------------------------------------- setup --

def latest_cmdline_tools() -> tuple[str, str]:
    """URL and SHA-1 of the newest stable command-line tools for Linux, from Google's repository."""
    import xml.etree.ElementTree as ET
    with urllib.request.urlopen(REPOSITORY + "repository2-3.xml", timeout=30) as r:
        root = ET.fromstring(r.read())
    stable = next((c.get("id") for c in root.iter("channel") if (c.text or "").strip() == "stable"), "channel-0")
    for pkg in root.iter("remotePackage"):
        ref = pkg.find("channelRef")
        if pkg.get("path") != "cmdline-tools;latest" or (ref is not None and ref.get("ref") != stable):
            continue
        for a in pkg.iter("archive"):
            if a.findtext("host-os") == "linux":
                return REPOSITORY + a.findtext("complete/url"), a.findtext("complete/checksum")
    raise ValueError("couldn't find Google's command-line tools for Linux")


def install_cmdline_tools() -> None:
    if SDKMANAGER.is_file():
        return
    url, sha1 = latest_cmdline_tools()
    print(f"    downloading {url.rsplit('/', 1)[-1]}", flush=True)
    SDK.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=SDK) as tmp:
        archive = Path(tmp) / "cmdline-tools.zip"
        digest = hashlib.sha1()
        with urllib.request.urlopen(url, timeout=60) as r, archive.open("wb") as f:
            while chunk := r.read(1 << 20):
                digest.update(chunk)
                f.write(chunk)
        if digest.hexdigest() != sha1:
            raise ValueError("the command-line tools download is corrupt (checksum mismatch); try again")
        with zipfile.ZipFile(archive) as z:
            z.extractall(tmp)
        for f in (Path(tmp) / "cmdline-tools/bin").iterdir():
            f.chmod(0o755)
        dest = SDK / "cmdline-tools/latest"
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.rmtree(dest, ignore_errors=True)
        shutil.move(str(Path(tmp) / "cmdline-tools"), dest)


def sdk_env() -> dict:
    return dict(os.environ, ANDROID_HOME=str(SDK), ANDROID_SDK_ROOT=str(SDK), ANDROID_AVD_HOME=str(AVD_HOME))


def cmd_setup_user(image: str = "") -> dict:
    """SDK, emulator, system image and the AVD, then a first boot. Interactive: sdkmanager shows
    Google's licenses for you to accept. Safe to re-run."""
    image = image or IMAGE
    if not shutil.which("java"):
        raise ValueError("Java is missing (Google's SDK tools need it): run system/apply.sh --only android")
    check_kvm()
    install_cmdline_tools()
    # No Google platform-tools: the system adb (android-tools) is the one everything shares; two adb
    # versions would keep killing each other's server. The shim satisfies the emulator.
    platform_tools_shim()
    print(f"    SDK: {SDK}\n    installing the emulator and {image} (about 2 GB)", flush=True)
    r = subprocess.run([str(SDKMANAGER), f"--sdk_root={SDK}", "emulator", image], env=sdk_env())
    if r.returncode != 0:
        raise ValueError("sdkmanager failed (were the licenses accepted?)")
    config = AVD_DIR / "config.ini"
    current = read_ini(config).get("image.sysdir.1", "")
    want_sysdir = image.replace(";", "/") + "/"
    if not config.is_file() or current != want_sysdir:
        print(f"    creating the {AVD} virtual device", flush=True)
        r = subprocess.run([str(AVDMANAGER), "create", "avd", "--force", "-n", AVD, "-k", image],
                           input="no\n", text=True, env=sdk_env(), capture_output=True)
        if r.returncode != 0:
            raise ValueError(f"avdmanager failed: {(r.stderr or r.stdout).strip()}")
    write_avd_config(feature_settings())
    started_here = not unit_active(EMULATOR)
    if started_here:
        user_unit("reset-failed", EMULATOR)
        if not user_unit("start", EMULATOR, "--no-block"):
            raise ValueError(f"couldn't start {EMULATOR} (run: hyprazur migrate)")
    print("    first boot (Android sets itself up; a minute or two)…", flush=True)
    sup = Supervisor({"name": "Android", "package": "android", "keepAlive": False, "companions": [],
                      "id": "setup", "icon": "", "setup": ""}, feature_settings())
    if not sup.wait_boot(time.monotonic() + FIRST_BOOT_TIMEOUT):
        raise ValueError(f"Android didn't finish starting (see: journalctl --user -u {EMULATOR})")
    stay_awake()
    abis = adb_shell("getprop ro.product.cpu.abilist") or ""
    if started_here and not unit_active(TARGET):
        user_unit("stop", EMULATOR, timeout=45)
    if "arm64-v8a" not in abis.split(","):
        raise ValueError(f"this Android image can't run ARM games (ABIs: {abis}); "
                         f"try: android.py setup-user {FALLBACK_IMAGE}")
    return {"ok": True, "serial": SERIAL, "image": image, "abis": abis}


def main(argv: list[str]) -> int:
    cmd = argv[1] if len(argv) > 1 else ""
    args = argv[2:]
    try:
        if cmd == "watchdog":
            return cmd_watchdog()
        if cmd == "preflight":
            return cmd_preflight()
        if cmd == "emulator-exec":
            return cmd_emulator_exec()
        if cmd == "companion-exec" and args:
            return cmd_companion_exec(args[0])
        if cmd == "list":
            result = profiles()
        elif cmd == "status":
            result = cmd_status()
        elif cmd == "launch" and args:
            result = cmd_launch(args[0])
        elif cmd == "stop":
            result = cmd_stop()
        elif cmd == "repair":
            result = cmd_repair(args[0] if args else "full")
        elif cmd == "entry" and args:
            result = cmd_entry(args[0])
        elif cmd == "setup-user":
            result = cmd_setup_user(args[0] if args else "")
        else:
            print(__doc__, file=sys.stderr)
            return 2
    except (ValueError, OSError) as exc:
        print(json.dumps({"ok": False, "error": str(exc)}))
        return 1
    print(json.dumps(result))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
