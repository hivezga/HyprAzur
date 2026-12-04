#!/usr/bin/env bash
# System Settings P3: default bindings became a registry (az.def ids); regenerate
# settings files so late.lua writes keybinds.json for the Shortcuts page.
set -euo pipefail
export HYPRAZUR_PATH="${HYPRAZUR_PATH:-$HOME/.local/share/hyprazur}"
"$HYPRAZUR_PATH/bin/hyprazur" settings apply hyprland displays >/dev/null
