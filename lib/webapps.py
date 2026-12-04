#!/usr/bin/env python3
"""HyprAzur web apps: websites as their own apps (own window, launcher entry, icon).

Each web app is a desktop entry that opens the site with a Chromium-based
browser's --app mode (no tabs or address bar). StartupWMClass matches the
window Chromium makes, so the bar and launcher show the right icon.

Usage: webapps.py list                                    JSON list of your web apps
       webapps.py add <name> <url> [--icon <file|url|slug>] [--separate-profile] [--hidden]
                  (--hidden: not in the launcher; opened by something else, e.g. a script)
       webapps.py remove <id> [--keep-data]
       webapps.py browser                                 the browser web apps open in (JSON)
"""

import json
import os
import re
import shutil
import subprocess
import sys
import urllib.parse
import urllib.request
from pathlib import Path

HOME = Path.home()
APPS = HOME / ".local/share/applications"
# Outside ~/.local/share/hyprazur: that's HyprAzur's own code, replaced on every update.
DATA = HOME / ".local/share/hyprazur-webapps"
ICONS = DATA / "icons"
PROFILES = DATA / "profiles"
PREFIX = "hyprazur-webapp-"
ICON_CDN = "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/{}.png"

# Chromium-based browsers: desktop id prefix -> (command, window-class prefix of --app windows).
BROWSERS = [
    ("brave", None, "brave"),
    ("google-chrome", None, "chrome"),
    ("chromium", None, "chromium"),
    ("microsoft-edge", None, "msedge"),
    ("vivaldi", None, "vivaldi"),
    ("helium", None, "helium"),
    ("thorium", None, "thorium"),
]
FALLBACKS = ["chromium", "google-chrome-stable", "brave", "brave-browser", "brave-origin", "vivaldi-stable",
             "microsoft-edge-stable", "helium-browser", "thorium-browser"]


def run(cmd: list[str], timeout: int = 10) -> str:
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout).stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return ""


def desktop_exec(desktop_id: str) -> str:
    for d in (HOME / ".local/share/applications", Path("/usr/share/applications"), Path("/var/lib/flatpak/exports/share/applications")):
        f = d / desktop_id
        if f.is_file():
            m = re.search(r"^Exec=(\S+)", f.read_text(errors="replace"), re.M)
            if m:
                return m.group(1)
    return ""


def browser() -> dict:
    """The default browser if it's Chromium-based, else the first installed one."""
    default = run(["xdg-settings", "get", "default-web-browser"])
    for prefix, _, cls in BROWSERS:
        if default.startswith(prefix):
            cmd = desktop_exec(default)
            if cmd and shutil.which(cmd):
                return {"command": cmd, "classPrefix": cls, "name": default.removesuffix(".desktop"), "default": True}
    for cmd in FALLBACKS:
        if shutil.which(cmd):
            cls = next((c for p, _, c in BROWSERS if cmd.startswith(p)), "")
            return {"command": cmd, "classPrefix": cls, "name": cmd, "default": False}
    return {}


def slug(text: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")[:40]


def normalize_url(url: str) -> str:
    url = url.strip()
    if not re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*:", url):
        url = "https://" + url
    parts = urllib.parse.urlsplit(url)
    # --app treats javascript:, file: and data: as documents to run: only allow web pages.
    if parts.scheme.lower() not in ("http", "https") or not parts.netloc or re.search(r"\s", url):
        raise ValueError("Use a web address like https://web.whatsapp.com")
    return url


def window_class(url: str, prefix: str) -> str:
    """The Wayland app id Chromium gives an --app window: <browser>-<host>_<path, / as _>-Default."""
    if not prefix:
        return ""
    parts = urllib.parse.urlsplit(url)
    return f"{prefix}-{parts.hostname}_{(parts.path or '/').replace('/', '_')}-Default"


def desktop_escape(value: str) -> str:
    """A Desktop Entry string: no raw newlines/tabs (they'd start a new key)."""
    value = value.replace("\\", "\\\\").replace("\t", "\\t").replace("\r", "\\r").replace("\n", "\\n")
    return "\\s" + value[1:] if value.startswith(" ") else value


def exec_arg(value: str) -> str:
    """One quoted Exec argument (freedesktop Exec spec: escape " ` $ \\, double %)."""
    escaped = re.sub(r'(["`$\\])', r"\\\1", value).replace("%", "%%")
    return f'"{escaped}"'


def download(url: str, dest: Path) -> bool:
    # Tests never reach for the network.
    if os.environ.get("HYPRAZUR_OFFLINE"):
        return False
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 HyprAzur"})
        with urllib.request.urlopen(req, timeout=8) as r:
            data = r.read(2_000_000)
            kind = r.headers.get("Content-Type", "")
        if len(data) < 100 or not (kind.startswith("image/") or data[:8] == b"\x89PNG\r\n\x1a\n"):
            return False
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)
        return True
    except Exception:
        return False


def site_icon(url: str, dest: Path) -> bool:
    """The site's own large icon (apple-touch-icon), then Google's favicon service."""
    if os.environ.get("HYPRAZUR_OFFLINE"):
        return False
    parts = urllib.parse.urlsplit(url)
    origin = f"{parts.scheme}://{parts.netloc}"
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 HyprAzur"})
        with urllib.request.urlopen(req, timeout=6) as r:
            page = r.read(150_000).decode(errors="replace")
        m = re.search(r"<link[^>]*rel=[\"'][^\"']*apple-touch-icon[^\"']*[\"'][^>]*>", page, re.I)
        href = re.search(r"href=[\"']([^\"']+)", m.group(0), re.I).group(1) if m else ""
        if href and download(urllib.parse.urljoin(origin + "/", href), dest):
            return True
    except Exception:
        pass
    return download(origin + "/apple-touch-icon.png", dest) or \
        download(f"https://www.google.com/s2/favicons?domain={parts.netloc}&sz=256", dest)


def get_icon(app_id: str, url: str, icon: str | None) -> str:
    dest = ICONS / f"{app_id}.png"
    if icon:
        if Path(icon).expanduser().is_file():
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(Path(icon).expanduser(), dest)
            return str(dest)
        if re.match(r"^https?://", icon) and download(icon, dest):
            return str(dest)
        if re.fullmatch(r"[a-z0-9-]+", icon) and download(ICON_CDN.format(icon), dest):
            return str(dest)
    if download(ICON_CDN.format(app_id), dest) or site_icon(url, dest):
        return str(dest)
    return "applications-internet"


def entries() -> list:
    out = []
    for f in sorted(APPS.glob(PREFIX + "*.desktop")):
        text = f.read_text(errors="replace")
        get = lambda k: (re.search(rf"^{re.escape(k)}=(.*)$", text, re.M) or [None, ""])[1]
        out.append({"id": f.name[len(PREFIX):-len(".desktop")], "name": get("Name"), "url": get("X-HyprAzur-Url"),
                    "icon": get("Icon"), "separateProfile": get("X-HyprAzur-Profile") == "separate",
                    "desktop": f.name, "windowClass": get("StartupWMClass"), "hidden": get("NoDisplay") == "true"})
    return out


def add(name: str, url: str, icon: str | None = None, separate: bool = False, hidden: bool = False) -> dict:
    name = name.strip()
    if not name or "/" in name or len(name) > 60:
        raise ValueError("Give the web app a short name (no slashes)")
    url = normalize_url(url)
    b = browser()
    if not b:
        raise ValueError("Web apps need a Chromium-based browser (Chromium, Chrome, Brave, Edge, Vivaldi). Install one first.")
    app_id = slug(name) or "webapp"
    icon_path = get_icon(app_id, url, icon)
    args = [b["command"], exec_arg(f"--app={url}")]
    if separate:
        profile = PROFILES / app_id
        profile.mkdir(parents=True, exist_ok=True)
        args.append(exec_arg(f"--user-data-dir={profile}"))
    lines = [
        "[Desktop Entry]", "Version=1.0", "Type=Application",
        f"Name={desktop_escape(name)}",
        f"Comment={desktop_escape(urllib.parse.urlsplit(url).netloc)} — web app",
        "Exec=" + " ".join(args),
        f"Icon={desktop_escape(icon_path)}",
        "Terminal=false", "Categories=Network;WebBrowser;", "StartupNotify=true",
    ]
    if hidden:
        lines.append("NoDisplay=true")
    cls = window_class(url, b["classPrefix"])
    if cls:
        lines.append(f"StartupWMClass={cls}")
    lines += ["X-HyprAzur-WebApp=true", f"X-HyprAzur-Url={desktop_escape(url)}",
              f"X-HyprAzur-Profile={'separate' if separate else 'shared'}"]
    APPS.mkdir(parents=True, exist_ok=True)
    path = APPS / f"{PREFIX}{app_id}.desktop"
    path.write_text("\n".join(lines) + "\n")
    run(["update-desktop-database", str(APPS)])
    return {"ok": True, "id": app_id, "desktop": path.name, "icon": icon_path, "browser": b["name"]}


def remove(app_id: str, keep_data: bool = False) -> dict:
    if not re.fullmatch(r"[a-z0-9-]+", app_id):
        raise ValueError(f"not a web app id: {app_id}")
    (APPS / f"{PREFIX}{app_id}.desktop").unlink(missing_ok=True)
    (ICONS / f"{app_id}.png").unlink(missing_ok=True)
    if not keep_data:
        shutil.rmtree(PROFILES / app_id, ignore_errors=True)
    run(["update-desktop-database", str(APPS)])
    return {"ok": True}


def main(argv: list[str]) -> int:
    cmd = argv[1] if len(argv) > 1 else ""
    args = argv[2:]
    try:
        if cmd == "list":
            print(json.dumps(entries()))
        elif cmd == "browser":
            print(json.dumps(browser()))
        elif cmd == "add" and len(args) >= 2:
            icon = args[args.index("--icon") + 1] if "--icon" in args else None
            print(json.dumps(add(args[0], args[1], icon, "--separate-profile" in args, "--hidden" in args)))
        elif cmd == "remove" and args:
            print(json.dumps(remove(args[0], "--keep-data" in args)))
        else:
            print(__doc__, file=sys.stderr)
            return 2
    except (ValueError, OSError) as exc:
        print(json.dumps({"ok": False, "error": str(exc)}))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
