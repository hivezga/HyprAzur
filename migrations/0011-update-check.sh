#!/usr/bin/env bash
# Check after package updates: a restart needed (new NVIDIA driver, kernel), a login theme that no longer loads.
set -euo pipefail
HYPRAZUR_PATH="${HYPRAZUR_PATH:-$HOME/.local/share/hyprazur}"
mkdir -p "$HOME/.config/systemd/user"
for unit in hyprazur-update-check.path hyprazur-update-check.service; do
  ln -sfn "$HYPRAZUR_PATH/default/systemd/user/$unit" "$HOME/.config/systemd/user/$unit"
done
systemctl --user daemon-reload 2>/dev/null || exit 0   # no session bus here: install.sh links it at the next login
systemctl --user enable hyprazur-update-check.path
systemctl --user start hyprazur-update-check.path 2>/dev/null || true
