#!/usr/bin/env bash
# Bar 2.0: the on/off switches under bar.widgets became a module layout (bar.layout).
# Modules you had turned off stay out of the bar.
set -euo pipefail
python3 - "$HOME/.config/hyprazur/settings.json" <<'PY'
import json, sys
from pathlib import Path
path = Path(sys.argv[1])
if not path.exists():
    sys.exit(0)
data = json.loads(path.read_text() or "{}")
bar = data.get("bar") or {}
widgets = bar.pop("widgets", None)
if widgets is None:
    sys.exit(0)
if "layout" not in bar:
    layout = {
        "start": ["logo", "workspaces", "windowTitle"],
        "center": ["media", "clock", "weather"],
        "end": ["privacy", "recording", "keyboard", "updates", "tray", "stats", "caffeine",
                "audio", "network", "bluetooth", "notifications", "power"],
    }
    off = {k for k, v in widgets.items() if v is False}
    if off:
        bar["layout"] = {zone: [m for m in mods if m not in off] for zone, mods in layout.items()}
data["bar"] = bar
path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
PY
