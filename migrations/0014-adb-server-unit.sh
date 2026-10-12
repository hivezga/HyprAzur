#!/usr/bin/env bash
# The shared adb server runs as its own unit (hyprazur-adb.service), wanted by the Android
# game session: install.sh links it; systemd needs to read it.
set -euo pipefail
systemctl --user daemon-reload
