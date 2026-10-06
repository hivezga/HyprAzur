#!/usr/bin/env bash
# UI: volume, network and Bluetooth buttons in the bar became one control-center
# button. A layout that has them gets the control center where the first one was.
set -euo pipefail
python3 - "$HOME/.config/hyprazur/settings.json" <<'PY'
import json, sys
from pathlib import Path
path = Path(sys.argv[1])
if not path.exists():
    sys.exit(0)
data = json.loads(path.read_text() or "{}")
layout = (data.get("bar") or {}).get("layout")
if not isinstance(layout, dict) or any("controlCenter" in (layout.get(z) or []) for z in layout):
    sys.exit(0)
old = {"audio", "network", "bluetooth"}
done = False
for zone, mods in layout.items():
    out = []
    for m in mods:
        if m in old:
            if not done:
                out.append("controlCenter")
                done = True
            continue
        out.append(m)
    layout[zone] = out
if done:
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
PY
