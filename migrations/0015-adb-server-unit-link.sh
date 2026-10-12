#!/usr/bin/env bash
# The shared adb server's unit (hyprazur-adb.service, wanted by the Android game session):
# linked here too, for installs that update without re-running install.sh.
set -euo pipefail
HYPRAZUR_PATH="${HYPRAZUR_PATH:-$HOME/.local/share/hyprazur}"
mkdir -p "$HOME/.config/systemd/user"
ln -sfn "$HYPRAZUR_PATH/default/systemd/user/hyprazur-adb.service" "$HOME/.config/systemd/user/hyprazur-adb.service"
systemctl --user daemon-reload
