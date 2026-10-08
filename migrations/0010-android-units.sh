#!/usr/bin/env bash
# Android games: the emulator, watchdog and companion user units.
set -euo pipefail
HYPRAZUR_PATH="${HYPRAZUR_PATH:-$HOME/.local/share/hyprazur}"
mkdir -p "$HOME/.config/systemd/user"
for unit in hyprazur-android.target hyprazur-android-emulator.service \
            hyprazur-android-watchdog.service hyprazur-android-companion@.service; do
  ln -sfn "$HYPRAZUR_PATH/default/systemd/user/$unit" "$HOME/.config/systemd/user/$unit"
done
systemctl --user daemon-reload
