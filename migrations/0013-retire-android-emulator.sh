#!/usr/bin/env bash
# Android games run in Waydroid only: retire the emulator's user unit. Its SDK and virtual
# phone (~/.local/share/android-sdk, ~/.android/avd/hyprazur.avd) stay; delete them yourself.
set -euo pipefail
unit="$HOME/.config/systemd/user/hyprazur-android-emulator.service"
systemctl --user stop hyprazur-android-emulator.service 2>/dev/null || true
if [[ -L $unit ]]; then
  rm -f "$unit"
  systemctl --user reset-failed hyprazur-android-emulator.service 2>/dev/null || true
  systemctl --user daemon-reload
fi
