#!/usr/bin/env bash
# Sound 2.0: the equalizer runs as its own user unit (hyprazur-eq.service).
set -euo pipefail
HYPRAZUR_PATH="${HYPRAZUR_PATH:-$HOME/.local/share/hyprazur}"
mkdir -p "$HOME/.config/systemd/user"
ln -sfn "$HYPRAZUR_PATH/default/systemd/user/hyprazur-eq.service" "$HOME/.config/systemd/user/hyprazur-eq.service"
systemctl --user daemon-reload 2>/dev/null || true   # no session bus (SSH/TTY): loaded at the next login
