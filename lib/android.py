#!/usr/bin/env python3
"""HyprAzur Android: Android games that start, heal and stop as one.

A game is a profile, ~/.config/hyprazur/android/<id>.json:

    {"name": "Azur Lane", "package": "com.YoStarEN.AzurLane", "icon": "~/path/icon.png",
     "companions": [{"id": "alas", "exec": ["~/env/bin/python", "gui.py"], "cwd": "~/AzurLaneAutoScript",
                     "ready": {"tcp": "127.0.0.1:22267"}, "gui": {"webapp": "alas"}}]}

Android runs in Waydroid, a container (system/apply.sh --only android sets it up). On NVIDIA
it draws on the CPU. adb sees it as 192.168.240.112:5555.

`launch` starts hyprazur-android.target: Android (a supervised user unit) and this file's
watchdog. The watchdog waits for Android, opens the game, starts the companions (bots and
the like, which only ever run with their game), restarts Android when it hangs, crashes or
loses internet, and stops everything once you close Android's window. It is the only thing
that restarts Android: two restarters fight.

Usage: android.py list | status | launch <id> | stop | repair [net|full]
       android.py entry <id>    launcher entry for the game
       android.py setup-user    first boot (adb let in, screen size, ARM games checked)
       android.py preflight | watchdog | companion-exec <id>.<companion>   (units)
"""

import json
import os
import re
import shutil
import socket
import subprocess
import sys
import threading
import time
from collections import deque
from pathlib import Path

LIB = Path(__file__).resolve().parent
sys.path.insert(0, str(LIB))

HOME = Path.home()
HYPRAZUR = Path(os.environ.get("HYPRAZUR_PATH", HOME / ".local/share/hyprazur"))
PROFILES = HOME / ".config/hyprazur/android"
STATE = HOME / ".local/state/hyprazur/android"
ACTIVE = STATE / "active.json"
GAVE_UP = STATE / "gave-up"     # the watchdog stopped repairing: reopening the game starts over
APPS = HOME / ".local/share/applications"
ENTRY_PREFIX = "hyprazur-android-"

WAYDROID_UNIT = "hyprazur-android-waydroid.service"
WAYDROID_IP = "192.168.240.112"          # Waydroid's fixed address on its waydroid0 bridge
SERIAL = f"{WAYDROID_IP}:5555"           # ALAS applies its Waydroid fixes only to an ip:port serial
# The full UI's window class. The desktop entries declare it, so App Rules picks a class that
# matches the game's window.
WINDOW_CLASS = "Waydroid"
WAYDROID_CFG = Path("/var/lib/waydroid/waydroid.cfg")
WAYDROID_SECCOMP = Path("/var/lib/waydroid/lxc/waydroid/waydroid.seccomp")
WAYDROID_DATA = HOME / ".local/share/waydroid/data"
# Android's init sends FS_IOC_SHUTDOWN to /data when it stops; it must never reach a host
# filesystem (waydroid#2438). system/apply.sh adds this seccomp rule and mounts the data image.
SHUTDOWN_IOCTL = "0x8004587d"
# The full UI window, and single apps in multi-window mode ("waydroid.<package>").
WAYDROID_WINDOW_RE = re.compile(r"^[Ww]aydroid(\..+)?$")
WINDOW_GONE_CHECKS = 2  # ticks without Waydroid's window (once seen) before it counts as closed

TARGET = "hyprazur-android.target"
COMPANION = "hyprazur-android-companion@{}.service"

ID_RE = re.compile(r"^[a-z0-9][a-z0-9-]{0,39}$")
PKG_RE = re.compile(r"^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$")
HOSTPORT_RE = re.compile(r"^[A-Za-z0-9.-]+:\d{1,5}$")

TICK = 5            # seconds between checks that Android's window is still open
CHECK_EVERY = 3     # health check every CHECK_EVERY ticks
BOOT_TIMEOUT = 180  # seconds for Android to boot (it takes ~20-60)
OPEN_GRACE = 45     # seconds a companion (bot) gets to open the game itself
DEFAULTS = {"maxRestarts": 3, "windowMinutes": 30, "width": 1280, "height": 720, "performance": True}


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
                    "performance": eff["android.performance"]})
    except Exception as exc:  # noqa: BLE001 - a broken settings.json must not stop the game
        log(f"using default Android settings ({exc})")
    return out


def root_unit(verb: str) -> bool:
    """A fixed repair as root (hyprazur-waydroid-helper), allowed by HyprAzur's polkit rule."""
    return ok(["systemctl", "--no-ask-password", "start", f"hyprazur-waydroid@{verb}.service"], 90)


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


# ------------------------------------------------------------------ android --

def installed() -> bool:
    return bool(shutil.which("waydroid")) and WAYDROID_CFG.is_file()


ADB_UNIT = "hyprazur-adb.service"
# The adb the server unit runs (android-tools): one binary for the unit and every call here.
ADB = "/usr/bin/adb"
_adb = {"warned_at": None, "down_until": 0.0}


def adb_server() -> bool:
    """Is the shared adb server up? It runs as its own unit, hyprazur-adb.service: started by
    some adb client instead, it would live in that client's unit and die when it stops (taking
    the bots' adb with it). Nothing answering on 5037: the unit is started (without waiting on
    systemctl) and given 3 seconds; still nothing is remembered for 30 seconds (no call waits
    again meanwhile) and logged (every 10 minutes at most)."""
    if tcp_ready("127.0.0.1:5037"):
        return True
    if time.monotonic() < _adb["down_until"]:
        return False
    user_unit("start", ADB_UNIT, "--no-block", timeout=5)
    deadline = time.monotonic() + 3
    while time.monotonic() < deadline:
        time.sleep(0.2)
        if tcp_ready("127.0.0.1:5037"):
            return True
    _adb["down_until"] = time.monotonic() + 30
    if _adb["warned_at"] is None or time.monotonic() - _adb["warned_at"] > 600:
        _adb["warned_at"] = time.monotonic()
        log(f"adb server: {ADB_UNIT} isn't listening (systemctl --user status hyprazur-adb); adb waits for it")
    return False


def adb(*args: str, timeout: float = 10) -> subprocess.CompletedProcess | None:
    """adb, only through the shared server: if it isn't up, no adb runs (the client would start
    a server of its own inside the caller's unit); None, like a call that failed."""
    if not adb_server():
        return None
    return run([ADB, *args], timeout)


def adb_shell(command: str, timeout: float = 8) -> str | None:
    r = adb("-s", SERIAL, "shell", command, timeout=timeout)
    if r is None or r.returncode != 0:
        # Android drops off adb (a network device) when it restarts: connect again. Never
        # disconnect or kill the server: the bots share it.
        adb("connect", SERIAL, timeout=5)
        r = adb("-s", SERIAL, "shell", command, timeout=timeout)
    if r is None or r.returncode != 0:
        return None
    return r.stdout.strip()


def host_online() -> bool:
    return ok(["ping", "-c1", "-W2", "1.1.1.1"], 5)


def guest_online() -> bool:
    # A hostname, so Android's DNS is tested too.
    return adb_shell("ping -c1 -W3 connectivitycheck.gstatic.com >/dev/null 2>&1 && echo ok", 10) == "ok"


def net_repair() -> None:
    # Waydroid's network is the host's bridge, NAT and dnsmasq: rebuilt as root.
    root_unit("net-repair")


def open_game(package: str) -> bool:
    out = adb_shell(f"am start -n $(cmd package resolve-activity --brief "
                    f"-c android.intent.category.LAUNCHER {package} | tail -n1)", 20)
    return out is not None and "Error" not in out


def stay_awake() -> None:
    # Android's own screen-off pauses the game (and anything automating it).
    adb_shell("svc power stayon true; settings put system screen_off_timeout 2147483647", 10)


def android_gave_up() -> bool:
    """Android's unit failed: crashed, or its preflight refused to start it."""
    return unit_show(WAYDROID_UNIT, "ActiveState").get("ActiveState") == "failed"


def session_ending(wait: float = 35) -> bool:
    """The session is still up but Android is gone (closed, or crashed): the watchdog notices
    within TICK seconds and stops or restarts it. Waits out an Android that's still shutting down."""
    deadline = time.monotonic() + wait
    while True:
        s = unit_show(WAYDROID_UNIT, "ActiveState", "Result", "Job")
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


# ----------------------------------------------------------------- waydroid --

def waydroid_unsafe() -> str:
    """Why Waydroid must not start, or "": the protections system/apply.sh sets up are missing."""
    fix = "run ~/HyprAzur/system/apply.sh --only android"
    if not installed():
        return f"Waydroid isn't set up: {fix}"
    if not os.path.ismount(WAYDROID_DATA):
        return f"Android's data filesystem isn't mounted on {WAYDROID_DATA}: {fix}"
    try:
        guarded = SHUTDOWN_IOCTL in WAYDROID_SECCOMP.read_text()
    except OSError:
        guarded = False
    if not guarded:
        return f"Waydroid's filesystem-shutdown rule is missing: {fix}"
    return ""


def container_restart() -> bool:
    """Waydroid's container (root; allowed by HyprAzur's polkit rule)."""
    return ok(["systemctl", "--no-ask-password", "restart", "waydroid-container.service"], 90)


def authorize_adb() -> None:
    """Waydroid's adb asks on screen before letting a computer in, and nobody is there to tap
    "Allow": put our key in Android's list (as root), then connect again."""
    if not (WAYDROID_DATA / "misc/adb").is_dir():
        return  # Android hasn't created its data yet
    if root_unit("adb-key"):
        adb("disconnect", SERIAL, timeout=5)
        adb("connect", SERIAL, timeout=5)


def waydroid_props(cfg: dict) -> dict:
    return {
        # Android's screen is exactly this, whatever the window (bots need 1280x720).
        "persist.waydroid.width": str(cfg["width"]), "persist.waydroid.height": str(cfg["height"]),
        # One window for the whole of Android (the game and bots expect a full screen).
        "persist.waydroid.multi_windows": "false",
        # Waydroid would freeze the container when Android's screen sleeps, which also drops
        # its network.
        "persist.waydroid.suspend": "false",
    }


def apply_waydroid_props(cfg: dict) -> bool:
    """Set the props that differ. True if any did: they apply when the session starts again."""
    want = waydroid_props(cfg)
    out = adb_shell("; ".join(f"getprop {k}" for k in want), 10)
    if out is None:
        return False
    current = out.splitlines() + [""] * len(want)
    changed = False
    for (key, value), now in zip(want.items(), current):
        if now.strip() != value:
            changed = ok(["waydroid", "prop", "set", key, value], 20) or changed
    return changed


def show_ui() -> None:
    """Waydroid's full UI window; the game draws in it."""
    try:
        subprocess.Popen(["waydroid", "show-full-ui"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)
    except OSError:
        pass


def hide_waydroid_entry(package: str) -> None:
    """Waydroid adds a launcher entry per Android app; the game already has HyprAzur's."""
    path = APPS / f"waydroid.{package}.desktop"
    try:
        text = path.read_text()
    except OSError:
        return
    if "\nNoDisplay=true" not in text:
        path.write_text(text.replace("[Desktop Entry]\n", "[Desktop Entry]\nNoDisplay=true\n", 1))


class WindowWatch:
    """Waydroid's session outlives its window, so closing the window is what says "stop the game":
    once the window has been seen, it stays gone for WINDOW_GONE_CHECKS ticks. No I/O."""

    def __init__(self):
        self.reset()

    def reset(self) -> None:
        self.seen, self.gone = False, 0

    def closed(self, clients: list | None) -> bool:
        if clients is None:
            return False  # Hyprland didn't answer: no verdict
        if any(WAYDROID_WINDOW_RE.match(c.get("class") or "") for c in clients):
            self.seen, self.gone = True, 0
            return False
        if not self.seen:
            return False
        self.gone += 1
        return self.gone >= WINDOW_GONE_CHECKS


# --------------------------------------------------------------- the logic --

class Health:
    """Turns probe results into one repair action. No I/O, so tests drive it with fake probes.

    probe: {"android": bool (its unit runs), "androidId": str (that unit's invocation), "adb": bool,
            "booted": bool, "sf": str, "sfHung": bool, "uiHung": bool, "net": bool|None (None = not checked)}
    actions: net-repair | relaunch | restart | give-up | None
    """

    def __init__(self, max_restarts: int, window_s: float):
        self.max_restarts = max_restarts
        self.window_s = window_s
        self.restarts = deque()
        self.android_id = ""
        self.gave_up = False
        self.dead = 0
        self.net_fails = 0
        self.net_repairs = 0
        self.sf_pid = ""
        self.sf_changes = deque()

    def started(self, android_id: str, sf_pid: str = "") -> None:
        """Called after a (re)launch: a new baseline."""
        self.android_id, self.sf_pid = android_id, sf_pid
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
        # Android's unit was started again underneath us (e.g. by hand): Android is back, the game isn't.
        if p.get("android") and p.get("androidId") and self.android_id and p["androidId"] != self.android_id:
            return self._restart("relaunch", now)
        dead = (not p.get("android") or not p.get("adb") or not p.get("booted") or p.get("sfHung") or p.get("uiHung")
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
    def __init__(self, profile: dict, cfg: dict, hold=None):
        self.p = profile
        self.cfg = cfg
        self.hold = hold            # PerformanceHold: let go of when Android is given up on
        self.ended = False          # given up before Android's window ever showed: end the session
        self.health = Health(int(cfg["maxRestarts"]), float(cfg["windowMinutes"]) * 60)
        self.gui_opened: set[str] = set()
        self.window = WindowWatch()
        self.game_anr = 0

    # -- bring-up ---------------------------------------------------------
    def wait_boot(self, deadline: float) -> bool:
        authorized = False
        while time.monotonic() < deadline:
            if adb_shell("getprop sys.boot_completed", 5) == "1":
                return True
            if android_gave_up():
                return False
            if not authorized and (WAYDROID_DATA / "misc/adb").is_dir():
                authorize_adb()
                authorized = True
            time.sleep(3)
        return False

    def start_android(self) -> bool:
        """Android's unit running and booted; on Waydroid, with its props and its window."""
        if not unit_active(WAYDROID_UNIT):
            user_unit("reset-failed", WAYDROID_UNIT)
            user_unit("start", WAYDROID_UNIT, "--no-block")
        if not self.wait_boot(time.monotonic() + BOOT_TIMEOUT):
            return False
        if apply_waydroid_props(self.cfg):
            log("Waydroid props changed: starting the session again")
            user_unit("restart", WAYDROID_UNIT, timeout=60)
            if not self.wait_boot(time.monotonic() + BOOT_TIMEOUT):
                return False
        # Unity games write their downloads under Android/data and Android/obb.
        root_unit("media-perms")
        self.window.reset()
        show_ui()
        hide_waydroid_entry(self.p["package"])
        return True

    def bring_up(self) -> bool:
        """Android booted -> companions + game open. False if Android never booted."""
        if not self.start_android():
            return False
        stay_awake()
        for c in self.p["companions"]:
            user_unit("restart", COMPANION.format(f"{self.p['id']}.{c['id']}"), "--no-block")
            if c["webapp"]:
                threading.Thread(target=self.open_gui, args=(c,), daemon=True).start()
        if self.p["companions"]:
            threading.Thread(target=self.open_game, args=(OPEN_GRACE,), daemon=True).start()
        else:
            self.open_game()
        sf = adb_shell("pidof surfaceflinger") or ""
        self.health.started(unit_show(WAYDROID_UNIT, "InvocationID").get("InvocationID", ""), sf)
        self.game_anr = 0
        return True

    def open_game(self, grace: float = 0) -> None:
        """Open the game, unless a companion opens it within `grace` seconds. A bot opens the game
        itself and waits out its loading screens; opened under it, the game sits on a loading screen
        the bot doesn't recognize, and ALAS stops for good ("Game page unknown")."""
        deadline = time.monotonic() + grace
        while time.monotonic() < deadline:
            if self.app_running():
                return
            time.sleep(3)
        if not self.app_running() and not open_game(self.p["package"]):
            notify(f"{self.p['name']}: couldn't open the game", f"Is {self.p['package']} installed?")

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

    def stop_android(self) -> None:
        # Stopping Android closes its window: that isn't you closing the game. The watch starts
        # over, so a restart that never gets the window back ends as "didn't start".
        self.window.reset()
        user_unit("stop", WAYDROID_UNIT, timeout=45)
        user_unit("reset-failed", WAYDROID_UNIT)  # a crash while stopping is not "gave up"
        container_restart()  # a hung container survives its session

    def restart(self, reason: str, stop_android: bool = True) -> None:
        notify(f"{self.p['name']}: restarting Android", reason)
        log(f"restart ({'full' if stop_android else 'relaunch'}): {reason}")
        self.stop_companions()
        if stop_android:
            self.stop_android()
        while not self.bring_up():
            if not self.health.allow_restart(time.monotonic()):
                self.give_up("Android didn't finish starting")
                return
            notify(f"{self.p['name']}: Android didn't start", "Trying again…")
            self.stop_android()

    def give_up(self, why: str) -> None:
        """Stop repairing and let go of the Performance mode. If Android's window isn't up
        there's nothing to look at or close: the session ends. Otherwise it stays until you close
        the window; reopening the game (GAVE_UP) starts a fresh session either way."""
        self.health.gave_up = True
        if self.hold:
            self.hold.release()     # no top clocks for an Android that's known to be broken
        try:
            STATE.mkdir(parents=True, exist_ok=True)
            GAVE_UP.write_text(f"{time.time()}\n")
        except OSError as exc:
            log(f"couldn't note the give-up ({exc}): reopening the game won't restart the session")
        if not self.window.seen:
            self.ended = True
            notify(f"{self.p['name']}: Android didn't start",
                   f"{why}. Too many restarts in {self.cfg['windowMinutes']} minutes; open the game again to "
                   "try once more, or run: hyprazur android repair full", "critical")
            return
        notify(f"{self.p['name']}: stopped repairing Android",
               f"{why}. Too many restarts in {self.cfg['windowMinutes']} minutes; "
               "close and reopen the game, or run: hyprazur android repair full", "critical")

    def probe(self) -> dict:
        s = unit_show(WAYDROID_UNIT, "ActiveState", "InvocationID")
        p = {"android": s.get("ActiveState") == "active", "androidId": s.get("InvocationID", ""),
             "adb": False, "booted": False, "sf": "", "sfHung": False, "uiHung": False, "gameHung": False,
             "net": None}
        if p["android"]:
            # A hung SurfaceFlinger is alive but draws nothing: its dump times out. When the guest's
            # drawing stalls with SurfaceFlinger still answering, System UI stops responding instead
            # (seen 2026-10-11): its "isn't responding" dialog then covers the game.
            anr = "dumpsys window | grep -c 'Application Not Responding: {}'"
            out = adb_shell("getprop sys.boot_completed; pidof surfaceflinger; "
                            "dumpsys -t 3 SurfaceFlinger --list 2>&1 | grep -c 'DUMP TIMEOUT'; "
                            f"{anr.format('com.android.systemui')}; {anr.format(self.p['package'])}; true")
            if out is not None:
                lines = out.splitlines() + ["", "", "", "", ""]
                hung = [lines[i].strip() not in ("", "0") for i in (2, 3, 4)]
                p.update(adb=True, booted=lines[0].strip() == "1", sf=lines[1].strip(),
                         sfHung=hung[0], uiHung=hung[1], gameHung=hung[2])
                if host_online():
                    p["net"] = guest_online()
        return p

    def app_running(self) -> bool:
        return bool(adb_shell(f"pidof {self.p['package']}"))

    # -- main loop -------------------------------------------------------------
    def closed(self) -> bool:
        """You closed Android's window (Waydroid's session outlives it)."""
        return self.window.closed(hypr_clients())

    def shutdown(self) -> None:
        log("Android's window closed: stopping")
        self.stop_companions()
        for c in self.p["companions"]:
            if c["webapp"] in self.gui_opened:
                close_windows(webapp_class(c["webapp"]))
        notify(f"{self.p['name']} closed", "Android and its companions were stopped.")
        user_unit("stop", TARGET, "--no-block")

    def end(self) -> None:
        """The session ends without a window to close (given up before Android showed)."""
        log("given up before Android's window showed: ending the session")
        self.stop_companions()
        user_unit("stop", TARGET, "--no-block")

    def run(self) -> int:
        notify(f"Starting {self.p['name']}…", "Android is booting.")
        if not self.bring_up():
            if self.closed():
                self.shutdown()
                return 0
            if not self.health.allow_restart(time.monotonic()):
                self.give_up("Android didn't finish starting")
            else:
                self.restart("Android didn't finish starting")
        tick = 0
        while True:
            if self.ended:          # given up before Android's window ever showed
                self.end()
                return 0
            time.sleep(TICK)
            if self.closed():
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
            self.game_anr = self.game_anr + 1 if probe.get("gameHung") else 0
            if self.hold:
                self.hold.check()
            if action == "net-repair":
                notify(f"{self.p['name']}: Android lost internet", "Reconnecting…")
                net_repair()
            elif action == "relaunch":
                self.restart("Android restarted by itself", stop_android=False)
            elif action == "restart":
                self.restart("Android stopped responding")
            elif action == "give-up":
                self.give_up("Android keeps failing")
            elif self.health.gave_up:
                pass                # given up: hands off the game until it's opened again
            elif self.game_anr >= 2:
                # Its "isn't responding" dialog has stayed up for two checks (a slow load clears it).
                self.game_anr = 0
                self.restart_game("the game stopped responding")
            elif probe.get("booted") and self.p["keepAlive"] and not self.app_running():
                open_game(self.p["package"])

    def restart_game(self, why: str) -> None:
        """Close the game and open it again (a bot reopens it itself, like after any game crash)."""
        log(f"restarting the game: {why}")
        adb_shell(f"am force-stop {self.p['package']}", 15)
        if self.p["companions"]:
            threading.Thread(target=self.open_game, args=(OPEN_GRACE,), daemon=True).start()
        else:
            self.open_game()


# ---------------------------------------------------------------- commands --

class PerformanceHold:
    """The Performance power mode while an Android game runs (Android draws on the CPU), like
    Steam games under CachyOS's game-performance — held by the watchdog itself through a small
    `powerprofilesctl launch -p performance -- sleep infinity` (systemd stopping the unit ends
    it). It counts as held only once power-profiles-daemon lists the hold (its
    ActiveProfileHolds, read with busctl), and it is taken in the background so it never
    delays the game. Anything missing or refused: logged, and the game runs without it. The
    screen still locks when idle (a bot plays for hours alone).

    check() (every health check): a holder that died is replaced; a hold the daemon no longer
    lists while the holder lives means a profile was chosen by hand (or the daemon restarted)
    — logged, and not taken back: your choice wins. Not being able to ask changes nothing.
    release() (a give-up, the end of the session) never waits on a take in progress: it
    cancels it and the take cleans up after itself."""

    REASON = "HyprAzur: Android game"
    CONFIRM = 15            # seconds for power-profiles-daemon to list the hold
    HOLDS = ["busctl", "--system", "get-property", "net.hadess.PowerProfiles", "/net/hadess/PowerProfiles",
             "net.hadess.PowerProfiles", "ActiveProfileHolds"]

    def __init__(self, enabled: bool):
        self.enabled = enabled
        self.proc = None
        self.dropped = False    # released by the daemon (your choice): stays released
        self.lock = threading.Lock()
        self.cancel = threading.Event()     # this take's token (a new one per start())

    def held(self) -> bool | None:
        """Is our hold listed? None: couldn't ask (busy bus, slow daemon) — not an answer."""
        r = run(self.HOLDS, 5)
        if r is None or r.returncode != 0:
            return None
        return f'"{self.REASON}"' in r.stdout

    def start(self) -> None:
        if self.enabled and not self.dropped:
            self.cancel = threading.Event()  # a fresh token: an older, cancelled take stays cancelled
            threading.Thread(target=self.take, args=(self.cancel,), daemon=True).start()

    def take(self, token: threading.Event | None = None) -> bool:
        token = token or self.cancel
        with self.lock:
            if self.dropped or token.is_set():
                return False
            if self.proc and self.proc.poll() is None:
                return True
            r = run(["powerprofilesctl", "list"], 10)
            if r is None or r.returncode != 0 or "performance:" not in r.stdout:
                log("performance mode: not available here; running without it")
                return False
            try:
                proc = subprocess.Popen(["powerprofilesctl", "launch", "-p", "performance", "-r", self.REASON,
                                         "--", "sleep", "infinity"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                        start_new_session=True)   # its own group: see _end()
            except OSError as exc:
                log(f"performance mode: {exc}; running without it")
                return False
            deadline = time.monotonic() + self.CONFIRM
            while time.monotonic() < deadline and not token.is_set():
                if proc.poll() is not None:
                    log(f"performance mode refused (powerprofilesctl exited {proc.returncode}); running without it")
                    self._end(proc)
                    return False
                if self.held():
                    if token.is_set():
                        break
                    # A release that comes in now can't take the lock: it leaves the holder
                    # to _finish(), which runs once this take lets go.
                    self.proc = proc
                    log("performance mode: on")
                    return True
                time.sleep(0.5)
            self._end(proc)
            if not token.is_set():
                log("performance mode: not confirmed by power-profiles-daemon; running without it")
            return False

    def check(self) -> None:
        if not self.lock.acquire(blocking=False):      # still being taken
            return
        retake = False
        try:
            if not self.proc:
                return
            if self.proc.poll() is not None:
                log("performance mode: its holder ended; taking it again")
                self._end(self.proc)            # whatever it left behind in its group
                self.proc, retake = None, True
            elif self.held() is False:
                log("performance mode: released by power-profiles-daemon (a profile chosen by hand, "
                    "or the daemon restarted); not taking it back")
                self._end(self.proc)
                self.proc, self.dropped = None, True
        finally:
            self.lock.release()
        if retake:
            self.start()

    def release(self) -> None:
        """Never waits: a take in progress is cancelled, and whatever it ends up holding is let
        go right after it (in the background)."""
        self.cancel.set()
        if not self.lock.acquire(blocking=False):
            threading.Thread(target=self._finish, args=(self.cancel,), daemon=True).start()
            return
        try:
            self._drop()
        finally:
            self.lock.release()

    def _finish(self, token: threading.Event) -> None:
        with self.lock:
            # Still the same cancelled state (no start() since): let go of what the take held.
            if token.is_set() and self.cancel is token:
                self._drop()

    def _drop(self) -> None:
        if self.proc:
            self._end(self.proc)
            self.proc = None
            log("performance mode: off")

    @staticmethod
    def _end(proc) -> None:
        """The holder and its `sleep` (a holder ended before it set up its signal handler would
        leave the sleep behind). Only processes found in its group in /proc are signalled, so
        a process id reused after they're gone is never hit."""
        import signal
        group = proc.pid                    # start_new_session: the holder leads its own group
        reaped = proc.returncode is not None
        for sig in (signal.SIGTERM, signal.SIGKILL):
            for pid in _group_members(group, sleep_only=reaped):
                try:
                    os.kill(pid, sig)
                except (ProcessLookupError, PermissionError):
                    pass
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                continue
            if not _group_members(group, sleep_only=reaped):
                return


def _group_members(pgid: int, sleep_only: bool = False) -> list[int]:
    """Our processes in process group `pgid` (from /proc); `sleep_only`: just a leftover
    `sleep infinity` (the group's leader is gone, so its id may be someone else's by now)."""
    out = []
    for d in Path("/proc").iterdir():
        if not d.name.isdigit():
            continue
        try:
            stat = (d / "stat").read_text()
            fields = stat[stat.rindex(")") + 2:].split()
            if int(fields[2]) == pgid and d.stat().st_uid == os.getuid():
                if sleep_only and (d / "cmdline").read_bytes() != b"sleep\0infinity\0":
                    continue
                out.append(int(d.name))
        except (OSError, ValueError, IndexError):
            continue
    return out


def cmd_watchdog() -> int:
    cfg = feature_settings()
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
    GAVE_UP.unlink(missing_ok=True)
    adb_server()                    # normally up already: the session's target wants it
    hold = PerformanceHold(bool(cfg["performance"]))
    hold.start()                    # in the background: Android starts booting meanwhile
    try:
        return Supervisor(profile, cfg, hold).run()
    finally:
        hold.release()


def gave_up_now() -> bool:
    """The running watchdog gave up (a note from before it started is a leftover)."""
    try:
        noted = float(GAVE_UP.read_text().split()[0])
    except (OSError, ValueError, IndexError):
        return False
    started = unit_show("hyprazur-android-watchdog.service", "ExecMainStartTimestampMonotonic").get(
        "ExecMainStartTimestampMonotonic", "")
    if not started.isdigit() or int(started) == 0:
        return False
    # The note's wall-clock time against the watchdog's start, both as "seconds ago".
    started_ago = time.monotonic() - int(started) / 1e6
    return time.time() - noted < started_ago


def cmd_launch(game_id: str) -> dict:
    profile = load_profile(game_id)
    if not installed():
        raise ValueError("Android (Waydroid) isn't set up yet: run hyprazur android setup")
    if not os.access(ADB, os.X_OK):
        raise ValueError("adb is missing (android-tools): run hyprazur android setup")
    current = read_active()
    if unit_active(TARGET) and current and current != game_id:
        raise ValueError(f"{current} is running; close it first (hyprazur android stop)")
    if unit_active(TARGET) and (gave_up_now() or session_ending()):
        # Reopened after the watchdog gave up, or right after closing the window: finish that
        # session, then start over.
        user_unit("stop", TARGET, timeout=60)
    GAVE_UP.unlink(missing_ok=True)
    if unit_active(TARGET):
        # Already up: bring the game to the front.
        show_ui()
        open_game(profile["package"])
        return {"ok": True, "game": game_id, "already": True}
    STATE.mkdir(parents=True, exist_ok=True)
    ACTIVE.write_text(json.dumps({"game": game_id, "started": int(time.time())}) + "\n")
    user_unit("reset-failed", WAYDROID_UNIT)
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
    running = unit_active(WAYDROID_UNIT)
    return {
        "installed": installed(),
        "running": unit_active(TARGET),
        "game": read_active(),
        "unit": WAYDROID_UNIT,
        "android": running,
        "booted": running and adb_shell("getprop sys.boot_completed", 5) == "1",
        "serial": SERIAL,
        "games": profiles(),
    }


def cmd_repair(kind: str) -> dict:
    if kind == "net":
        net_repair()
        return {"ok": True}
    if kind == "full":
        user_unit("stop", WAYDROID_UNIT, timeout=45)
        user_unit("reset-failed", WAYDROID_UNIT)
        container_restart()
        good = user_unit("restart", "hyprazur-android-watchdog.service") if unit_active(TARGET) else True
        return {"ok": good}
    raise ValueError("usage: android.py repair net|full")


def cmd_preflight() -> int:
    """ExecStartPre of Android's unit: refuse clearly before Android starts."""
    why = waydroid_unsafe()
    if not why and not ok(["systemctl", "is-active", "--quiet", "waydroid-container.service"], 5) \
            and not ok(["systemctl", "--no-ask-password", "start", "waydroid-container.service"], 90):
        why = "Waydroid's container service doesn't start (journalctl -u waydroid-container)"
    if why:
        log(why)
        notify("Android can't start", why, "critical")
        return 1
    return 0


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

def cmd_setup_user() -> dict:
    """First boot of Waydroid (system/apply.sh installed it): adb let in, screen props set, ARM
    translation checked. Safe to re-run."""
    cfg = feature_settings()
    why = waydroid_unsafe()
    if why:
        raise ValueError(why)
    started_here = not unit_active(WAYDROID_UNIT)
    print("    starting Android (the first boot takes a minute or two)…", flush=True)
    sup = Supervisor({"name": "Android", "package": "android", "keepAlive": False, "companions": [],
                      "id": "setup", "icon": "", "setup": ""}, cfg)
    if not sup.start_android():
        raise ValueError(f"Android didn't finish starting (see: journalctl --user -u {WAYDROID_UNIT})")
    stay_awake()
    abis = adb_shell("getprop ro.product.cpu.abilist") or ""
    if started_here and not unit_active(TARGET):
        user_unit("stop", WAYDROID_UNIT, timeout=45)
    if "arm64-v8a" not in abis.split(","):
        raise ValueError(f"Android can't run ARM games (ABIs: {abis}): run system/apply.sh --only android "
                         "(it installs libndk)")
    return {"ok": True, "serial": SERIAL, "abis": abis}


def main(argv: list[str]) -> int:
    cmd = argv[1] if len(argv) > 1 else ""
    args = argv[2:]
    try:
        if cmd == "watchdog":
            return cmd_watchdog()
        if cmd == "preflight":
            return cmd_preflight()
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
            result = cmd_setup_user()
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
