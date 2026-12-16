#!/usr/bin/env bash
# 0016 took Android games out but left their launcher entries ("Azur Lane", which runs the
# removed `hyprazur android launch` and fails). Remove them.
set -euo pipefail
apps="$HOME/.local/share/applications"
shopt -s nullglob
entries=("$apps"/hyprazur-android-*.desktop)
(( ${#entries[@]} )) || exit 0
rm -f "${entries[@]}"
command -v update-desktop-database >/dev/null && update-desktop-database "$apps" 2>/dev/null || true
