#!/usr/bin/env bash
# app2unit 1.5.2 shows "Invalid slice choice" as a critical notification on every launch unless
# APP2UNIT_SLICES is set. The session env sets it from the next login on; this gives the running
# session the same value (systemd user manager, Hyprland, the shell), so the error stops right away.
set -euo pipefail
HYPRAZUR_PATH="${HYPRAZUR_PATH:-$HOME/.local/share/hyprazur}"
env_file="$HOME/.config/uwsm/env"
[[ -r $env_file ]] || env_file="$HYPRAZUR_PATH/default/uwsm/env"
# The value the next login will have (the user's overrides included), as uwsm reads it.
slices=$(env -i HOME="$HOME" /bin/sh -c '. "$1" >/dev/null 2>&1; printf %s "${APP2UNIT_SLICES:-}"' sh "$env_file")
[[ -n $slices ]] || exit 0
systemctl --user set-environment "APP2UNIT_SLICES=$slices" 2>/dev/null || exit 0   # no session bus here
lua=${slices//\\/\\\\}
lua=${lua//\"/\\\"}
hyprctl eval "hl.env(\"APP2UNIT_SLICES\", \"$lua\")" >/dev/null 2>&1 || true
# Quickshell keeps the environment it started with: restart it only if it lacks the value.
pid=$(systemctl --user show -p MainPID --value hyprazur-shell.service 2>/dev/null || true)
if [[ $pid =~ ^[1-9][0-9]*$ ]]; then
  shell_env=$(tr '\0' '\n' <"/proc/$pid/environ" 2>/dev/null || true)
  grep -qxF "APP2UNIT_SLICES=$slices" <<<"$shell_env" || systemctl --user try-restart hyprazur-shell.service 2>/dev/null || true
fi
