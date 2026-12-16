#!/usr/bin/env bash
# Smoke tests for bin/hyprazur, the bash front end: everyday commands run in a throwaway $HOME
# with no session bus and stand-ins for the programs that reach the running desktop. Each case
# checks the exit code and, where it matters, what was printed or written.
#
#   tests/cli/run.sh
set -euo pipefail

HERE=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
CORE=${HYPRAZUR_CORE:-$REPO/core/target/release/hyprazur-core}
[[ -x $CORE ]] || { echo "cli: $CORE not built (cargo build --release in core/)" >&2; exit 2; }

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
stubs=$WORK/bin home=$WORK/home tree=$WORK/hyprazur
mkdir -p "$stubs" "$home/.local/share" "$tree/core/target/release"
for program in systemctl hyprctl notify-send qs pkill pgrep app2unit uwsm makoctl swww; do
  printf '#!/bin/sh\necho "%s $*" >>"$HOME/calls.log"\n[ "%s" = pgrep ] && exit 1\nexit 0\n' "$program" "$program" >"$stubs/$program"
  chmod +x "$stubs/$program"
done
for dir in bin default config migrations themes shell packages system VERSION; do ln -s "$REPO/$dir" "$tree/$dir"; done
cp "$CORE" "$tree/core/target/release/hyprazur-core"
ln -s "$tree" "$home/.local/share/hyprazur"

failed=0
hz() { env -i HOME="$home" PATH="$stubs:/usr/bin:/bin" HYPRAZUR_PATH="$tree" LANG=C.UTF-8 TZ=UTC bash "$tree/bin/hyprazur" "$@"; }
check() {
  # check <name> <expected exit> <grep pattern for the output or ""> <command...>
  local name=$1 want=$2 pattern=$3 out rc=0
  shift 3
  out=$(hz "$@" 2>&1) || rc=$?
  if [[ $rc != "$want" ]]; then
    echo "FAILED  $name: exit $rc, expected $want"; sed 's/^/    /' <<<"$out" | head -10; failed=1
  elif [[ -n $pattern ]] && ! grep -qE -- "$pattern" <<<"$out"; then
    echo "FAILED  $name: output lacks /$pattern/"; sed 's/^/    /' <<<"$out" | head -10; failed=1
  else
    echo "ok      $name"
  fi
}

check help 0 "theme" help
check version 0 "^HyprAzur [0-9]+\.[0-9]+\.[0-9]+$" --version
check unknown-command 1 "" no-such-command
check theme-list 0 "everforest" theme list
check theme-set 0 "" theme set nord
check theme-current 0 "^nord$" theme current
[[ -f $home/.local/state/hyprazur/current/theme/colors.json ]] || { echo "FAILED  theme-set wrote no colors.json"; failed=1; }
check theme-set-unknown 1 "" theme set no-such-theme
check theme-colors 0 '"accent"' theme colors
check settings-get 0 "" settings get
check settings-set 0 '"ok": ?true' settings set desktop.animations.style smooth
check settings-set-invalid 1 "" settings set desktop.animations.style no-such-style
check settings-effective 0 "smooth" settings effective
check hardware-plan 0 "" hardware plan
check bg-list 0 "" bg list
check migrate 0 "" migrate
# app2unit 1.5.2 reports every launch as an error unless the session sets its slice choices.
slices=$(env -i HOME="$home" /bin/sh -c '. "$1" && printf %s "${APP2UNIT_SLICES:-}"' sh "$REPO/default/uwsm/env")
if [[ $slices =~ ^[a-z]+=[A-Za-z0-9_.-]+\.slice( |$) ]]; then
  echo "ok      session-app2unit-slices"
else
  echo "FAILED  session-app2unit-slices: default/uwsm/env sets APP2UNIT_SLICES='$slices'"; failed=1
fi
exit "$failed"
