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
check island-status 0 "^on$" island status
check island-not-built 1 "isn't on" island open
check island-usage 1 "usage: hyprazur island" island no-such-command
check island-ask-off 1 "isn't on" island ask '{"do":"look"}'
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
check hardware 0 '"profile"' hardware
check webapp 0 '^\[' webapp
check island-on 0 '"ok": ?true' island on
# On already (as after stopping its service): it's applied all the same.
: >"$home/calls.log"
check island-on-again 0 '"changed": ?\[\]' island on
grep -q "is-enabled --quiet hyprazur-island.service" "$home/calls.log" || { echo "FAILED  island-on-again: the island wasn't applied"; failed=1; }
check island-off 0 '"ok": ?true' island off
# A setting that can't be applied is a failure, for install.sh and the migrations.
mkdir -p "$home/.local/state/hyprazur/settings/kitty.conf.d" && rm -f "$home/.local/state/hyprazur/settings/kitty.conf" \
  && mv "$home/.local/state/hyprazur/settings/kitty.conf.d" "$home/.local/state/hyprazur/settings/kitty.conf"
check settings-apply-fails 1 '"ok": ?false' settings apply kitty
rmdir "$home/.local/state/hyprazur/settings/kitty.conf"
check settings-apply 0 '"ok": ?true' settings apply kitty
# The folder the theme came from is gone (a --dev clone that moved): found again by its name.
ln -sfn /nonexistent/themes/nord "$home/.local/state/hyprazur/current/theme/source"
ln -sfn "/nonexistent/themes/nord/backgrounds/$(ls "$REPO/themes/nord/backgrounds" | head -n1)" "$home/.local/state/hyprazur/current/background"
check theme-refresh-moved 0 "" theme refresh
[[ -e $home/.local/state/hyprazur/current/theme/source && -e $home/.local/state/hyprazur/current/background ]] \
  || { echo "FAILED  theme-refresh-moved: still linked to the old folder"; failed=1; }

# Stand-ins that say how they were asked (only for these cases).
tell() { printf '#!/bin/sh\necho "%s $*" >>"$HOME/calls.log"\n%s\n' "$1" "${2:-}" >"$stubs/$1"; chmod +x "$stubs/$1"; }
asked() {
  # asked <name> <call>: that program was called just so (then forget the calls).
  grep -qxF -- "$2" "$home/calls.log" || { echo "FAILED  $1: no call \"$2\""; sed 's/^/    /' "$home/calls.log" | tail -5; failed=1; }
  : >"$home/calls.log"
}
# A laptop's own screen, at 40%, and no external monitor.
tell ddcutil "exit 1"
tell brightnessctl "[ \"\$1\" = -m ] && echo 'intel_backlight,backlight,400,40%,1000'"
check brightness-up 0 "" brightness +10; asked brightness-up "brightnessctl -q -c backlight set 50%"
check brightness-down 0 "" brightness -10; asked brightness-down "brightnessctl -q -c backlight set 30%"
check brightness-never-off 0 "" brightness 0; asked brightness-never-off "brightnessctl -q -c backlight set 1%"
check brightness-most 0 "" brightness +90; asked brightness-most "brightnessctl -q -c backlight set 100%"
check brightness-usage 1 "usage" brightness lots
rm -f "$stubs/ddcutil" "$stubs/brightnessctl"
# AUR packages through paru, where that is the helper.
tell pacman; tell paru
check pkg-search-paru 0 '^\[' pkg search nothing; asked pkg-search-paru "paru -Ssa nothing"
rm -f "$stubs/pacman" "$stubs/paru"

# A clone that takes signed code only never downloads a ready-made island, and one whose source
# is gone says so instead of failing like a crash. (No cargo here: only these programs.)
few=$WORK/few; mkdir "$few"
for program in bash cat cut dirname env find git grep mkdir mktemp readlink rm sed sha256sum tar tr uname; do ln -s "$(command -v "$program")" "$few/$program"; done
for program in curl notify-send systemctl; do printf '#!/bin/sh\necho "%s $*" >>"$HOME/calls.log"\nexit 1\n' "$program" >"$few/$program"; chmod +x "$few/$program"; done
clone=$WORK/clone; mkdir -p "$clone/island" "$WORK/copy/shell"; touch "$clone/install.sh" "$clone/island/Cargo.toml"
git -C "$clone" init -q && git -C "$clone" add -A \
  && git -C "$clone" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm t
echo "$clone" >"$home/.local/state/hyprazur/source"
copy() { env -i HOME="$home" PATH="$few" HYPRAZUR_PATH="$WORK/copy" LANG=C.UTF-8 bash "$REPO/bin/hyprazur" "$@"; }
say() {
  # say <name> <expected exit> <pattern> <command...>, in a copy install without cargo
  local name=$1 want=$2 pattern=$3 out rc=0; shift 3
  : >"$home/calls.log"
  out=$(copy "$@" 2>&1) || rc=$?
  if [[ $rc != "$want" ]] || ! grep -qE -- "$pattern" <<<"$out$(cat "$home/calls.log")"; then
    echo "FAILED  $name: exit $rc (expected $want)"; sed 's/^/    /' <<<"$out" | head -10; failed=1
  else echo "ok      $name"; fi
}
say island-download-asked 1 "curl .*/island-[0-9a-f]+/" island build
git -C "$clone" config hyprazur.requireSigned yes
say island-download-signed-only 1 "takes signed code only" island build
! grep -q curl "$home/calls.log" || { echo "FAILED  island-download-signed-only: it asked for the download"; failed=1; }
rm -rf "$clone"
say island-source-gone 0 "The island couldn't be set up" island run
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
