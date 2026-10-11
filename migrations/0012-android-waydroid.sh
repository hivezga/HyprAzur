#!/usr/bin/env bash
# Android games in Waydroid: its user unit (the root side is system/apply.sh --only android).
set -euo pipefail
HYPRAZUR_PATH="${HYPRAZUR_PATH:-$HOME/.local/share/hyprazur}"
mkdir -p "$HOME/.config/systemd/user"
ln -sfn "$HYPRAZUR_PATH/default/systemd/user/hyprazur-android-waydroid.service" \
  "$HOME/.config/systemd/user/hyprazur-android-waydroid.service"
systemctl --user daemon-reload
