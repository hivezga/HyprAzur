#!/usr/bin/env bash
# System Settings P4: the terminal moved from launcher.terminal to apps.terminal,
# and fish, kitty, MangoHud and the tearing list now read generated settings.
set -euo pipefail
HYPRAZUR_PATH="${HYPRAZUR_PATH:-$HOME/.local/share/hyprazur}"
python3 - "$HOME/.config/hyprazur/settings.json" <<'PY'
import json, sys
from pathlib import Path
path = Path(sys.argv[1])
if path.exists():
    data = json.loads(path.read_text() or "{}")
    term = (data.get("launcher") or {}).pop("terminal", None)
    if term:
        data.setdefault("apps", {}).setdefault("terminal", term)
        if not data["launcher"]:
            del data["launcher"]
        path.write_text(json.dumps(data, indent=2) + "\n")
PY
python3 "$HYPRAZUR_PATH/lib/settings.py" apply vars fish apps kitty themed >/dev/null
