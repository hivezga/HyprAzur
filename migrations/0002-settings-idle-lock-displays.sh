#!/usr/bin/env bash
# System Settings P2: hypridle/hyprsunset/hyprlock now source generated files,
# and toggles.lua pulls in the display layout. Generate them all.
set -euo pipefail
export HYPRAZUR_PATH="${HYPRAZUR_PATH:-$HOME/.local/share/hyprazur}"
"$HYPRAZUR_PATH/bin/hyprazur" settings apply --all >/dev/null

# hyprsunset reads the generated config through a drop-in (it can't `source`).
mkdir -p "$HOME/.config/systemd/user"
ln -sfn "$HYPRAZUR_PATH/default/systemd/user/hyprsunset.service.d" "$HOME/.config/systemd/user/hyprsunset.service.d"
systemctl --user daemon-reload 2>/dev/null || true
