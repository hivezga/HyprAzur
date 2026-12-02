#!/usr/bin/env bash
# Android games are no longer part of HyprAzur: stop and unlink their user units
# (game session, watchdog, companions, adb server, and the old emulator's). Game
# profiles, ALAS and Waydroid itself stay; the root side isn't touched here.
set -euo pipefail
dir="$HOME/.config/systemd/user"
units=(hyprazur-android.target hyprazur-android-watchdog.service hyprazur-android-waydroid.service
       hyprazur-android-companion@.service hyprazur-adb.service hyprazur-android-emulator.service)
systemctl --user stop hyprazur-android.target 'hyprazur-android-*' hyprazur-adb.service 2>/dev/null || true
changed=0
for u in "${units[@]}"; do
  systemctl --user disable "$u" 2>/dev/null || true
  if [[ -L $dir/$u ]]; then rm -f "$dir/$u"; changed=1; fi
done
if (( changed )); then
  systemctl --user daemon-reload 2>/dev/null || exit 0   # no session bus here: install.sh links it at the next login
  systemctl --user reset-failed 2>/dev/null || true
fi
