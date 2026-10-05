#!/usr/bin/env bash
# System Settings: move an old shell.json into settings.json, generate the files
# Hyprland, kitty, uwsm and the shell now include, and register the app entry.
set -euo pipefail
HYPRAZUR_PATH="${HYPRAZUR_PATH:-$HOME/.local/share/hyprazur}"

python3 "$HYPRAZUR_PATH/lib/settings.py" import-legacy >/dev/null
python3 "$HYPRAZUR_PATH/lib/settings.py" apply --all >/dev/null

mkdir -p "$HOME/.local/share/applications"
ln -sfn "$HYPRAZUR_PATH/default/applications/hyprazur-settings.desktop" \
  "$HOME/.local/share/applications/hyprazur-settings.desktop"

# hyprazur-shell.service gained an EnvironmentFile (icon theme).
systemctl --user daemon-reload 2>/dev/null || true
