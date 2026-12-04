#!/usr/bin/env python3
"""Small helpers for bin/hyprazur that need more than a line of shell. They used to be
inline `python3 -c` snippets there; core/src/tools.rs replaces this file.

Usage: tools.py keys                 `hyprctl binds -j` on stdin -> "KEYS<TAB>description" lines
       tools.py lockout              `faillock --user $USER` on stdin -> a message while locked out
       tools.py mute-window <pid>    `pactl -f json list sink-inputs` on stdin -> mutes or unmutes
                                     that window's sound; prints muted, unmuted or none
"""

import json
import os
import re
import subprocess
import sys
import time
from datetime import datetime


def keys() -> None:
    # Every binding that has a description, as "KEYS<TAB>description".
    # Hyprland reports keycode binds (code:N) with an empty key, so those keys are
    # inferred from their descriptions, and per-workspace binds are collapsed.
    mods = [(64, "SUPER"), (4, "CTRL"), (8, "ALT"), (1, "SHIFT")]
    names = {"mouse:272": "LMB", "mouse:273": "RMB", "mouse_down": "Scroll", "mouse_up": "Scroll",
             "grave": "`", "comma": ",", "BACKSPACE": "Backspace", "RETURN": "Return", "SPACE": "Space",
             "ESCAPE": "Esc", "TAB": "Tab", "PRINT": "Print"}
    seen, workspaces, rows = set(), {}, []
    for b in json.load(sys.stdin):
        desc = b.get("description") or ""
        if not desc:
            continue
        mod = [n for bit, n in mods if b.get("modmask", 0) & bit]
        key = b.get("key", "")
        if not key:
            m = re.match(r"^(.*workspace) (\d+)$", desc)
            if m:
                workspaces.setdefault((tuple(mod), m.group(1)), []).append(int(m.group(2)))
                continue
            key = "-" if desc.startswith("Shrink") else "=" if desc.startswith("Grow") else "?"
        key = names.get(key, key)
        combo = " + ".join(mod + [key])
        if (combo, desc) not in seen:
            seen.add((combo, desc))
            rows.append((combo, desc))
    for (mod, prefix), nums in workspaces.items():
        rows.append((" + ".join(list(mod) + ["1…0"]), f"{prefix} 1–{max(nums)}"))
    for combo, desc in rows:
        print(f"{combo}\t{desc}")


def lockout() -> None:
    # Prints a human message while pam_faillock has the account locked, else nothing.
    conf = {"deny": 3, "unlock_time": 600, "fail_interval": 900}
    try:
        # (Tests point these two at a file and a moment of their own.)
        for line in open(os.environ.get("HYPRAZUR_FAILLOCK_CONF") or "/etc/security/faillock.conf"):
            m = re.match(r"^\s*(deny|unlock_time|fail_interval)\s*=\s*(\d+)", line)
            if m:
                conf[m.group(1)] = int(m.group(2))
    except OSError:
        pass
    now = float(os.environ.get("HYPRAZUR_NOW") or time.time())
    fails = []
    for line in sys.stdin:
        m = re.match(r"^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)\s.*\sV\s*$", line)
        if m:
            t = datetime.strptime(m.group(1), "%Y-%m-%d %H:%M:%S").timestamp()
            if now - t <= conf["fail_interval"]:
                fails.append(t)
    if conf["deny"] and len(fails) >= conf["deny"] and conf["unlock_time"]:
        left = max(fails) + conf["unlock_time"] - now
        if left > 0:
            mins, secs = divmod(int(left) + 1, 60)
            wait = f"{mins} min {secs:02d} s" if mins else f"{secs} s"
            print(f"Too many failed attempts: locked for {wait}. Your password will work after that.")


def mute_window(root: int) -> None:
    # Mute or unmute the sound of one window: its own process and children (browsers play
    # audio from a child process).
    parents = {}
    for d in os.listdir("/proc"):
        if d.isdigit():
            try:
                parents[int(d)] = int(open(f"/proc/{d}/stat").read().rsplit(")", 1)[1].split()[1])
            except (OSError, IndexError, ValueError):
                pass

    def mine(pid):
        while pid and pid != 1:
            if pid == root:
                return True
            pid = parents.get(pid, 0)
        return False

    streams = [s for s in json.load(sys.stdin) if mine(int(s["properties"].get("application.process.id", 0) or 0))]
    if not streams:
        print("none")
        return
    mute = any(not s["mute"] for s in streams)
    for s in streams:
        subprocess.run(["pactl", "set-sink-input-mute", str(s["index"]), "1" if mute else "0"])
    print("muted" if mute else "unmuted")


def main(argv: list[str]) -> int:
    cmd = argv[1] if len(argv) > 1 else ""
    if cmd == "keys":
        keys()
    elif cmd == "lockout":
        lockout()
    elif cmd == "mute-window" and len(argv) == 3:
        mute_window(int(argv[2]))
    else:
        print(__doc__, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
