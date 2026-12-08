#!/usr/bin/env bash
# Changing settings: a sequence of patch/set/reset/apply/revert commands in a home full of
# stand-in programs that write down how they were called. usage: settings.sh <core> <work> <out>
set -u
CORE=$1; H=$2/home; OUTDIR=$3; REPO=$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd); cd "$REPO" || exit 1
mkdir -p "$H/bin" "$H/.local/bin" "$H/.config/hypr" "$OUTDIR"
cat > "$H/bin/stub" <<'STUB'
#!/bin/sh
name=${0##*/}
echo "$name $*" >> "$HOME/calls.log"
case "$name $*" in
  "systemctl --user is-active --quiet "*) [ -e "$HOME/active-$4" ]; exit ;;
  "systemd-run "*) [ ! -e "$HOME/no-timer" ]; exit ;;
  "pw-dump"*) [ -e "$HOME/no-sink" ] && { echo '[]'; exit; }
     echo '[{"id": 41, "info": {"props": {"node.name": "alsa_output.usb"}}}, {"id": 7}, {"id": 52, "info": {"props": {"node.name": "hyprazur_eq_sink"}}}]' ;;
  "Hyprland --verify-config"*) if [ -e "$HOME/reject" ]; then printf '==== x\nDEBUG y\n\033[31mConfig error in /tmp/hyprazur-verify-abc12/hyprazur/settings/hyprland.lua:3: bad value\033[0m\n'; else echo "config ok"; fi ;;
  "hyprazur theme refresh") [ -e "$HOME/theme-fails" ] && { echo "  no such theme " >&2; exit 1; } ;;
  "hyprazur lock-background") : > "$HOME/.local/state/hyprazur/current/lock-background.png" ;;
esac
exit 0
STUB
chmod +x "$H/bin/stub"
for p in systemctl systemd-run pw-dump pw-cli wpctl gsettings pkill Hyprland; do ln -s stub "$H/bin/$p"; done
ln -s ../../bin/stub "$H/.local/bin/hyprazur"
echo "-- user entry" > "$H/.config/hypr/hyprland.lua"
mkdir -p "$H/.local/state/hyprazur/current"
n=0
s() {
  n=$((n+1)); local out rc=0
  echo "## $n: $*" >> "$H/calls.log"
  local env=(HOME="$H" HYPRAZUR_PATH="$REPO" PATH="$H/bin" LANG=C.UTF-8 TZ=UTC HYPRAZUR_HW_PROFILE="$REPO/tests/golden/fixtures/hw-hybrid-laptop.json" HYPRAZUR_HW_VA=iHD)
  out=$(env -i "${env[@]}" "$CORE" settings "$@" 2>&1) || rc=$?
  printf '%s\nrc=%s\n' "$out" "$rc" | sed "s#$H#@HOME@#g" > "$OUTDIR/$(printf %02d $n).txt"
}
flag() { : > "$H/$1"; }; unflag() { rm -f "$H/$1"; }
s apply --all
s apply
s patch "$(<tests/golden/fixtures/settings-patch.json)"
s patch '{"displays.managed": true, "displays.monitors": [{"name": "DP-1", "mode": "2560x1440@144", "scale": 1.5}]}'
s patch '{"displays.monitors": [{"name": "DP-1"}, {"name": "DP-2", "enabled": false}], "displays.workspaces": [{"workspace": 1, "monitor": "DP-1"}]}'
s revert
s revert
flag no-timer; s patch '{"displays.managed": true}'; unflag no-timer
s confirm
s patch '{"nightlight.mode": "off"}'
flag active-hyprsunset.service; s patch '{"nightlight.mode": "always", "nightlight.temperature": 3500}'
s patch '{"nightlight.mode": "always"}'
s apply nightlight
flag active-hyprazur-eq.service; s patch '{"sound.eq.bands": [1, 2, 3, 4, 5, 6, 7, 8, 9, 10.5]}'
s patch '{"sound.eq.target": "alsa_output.usb"}'
flag no-sink; s patch '{"sound.eq.preamp": -1.5}'; unflag no-sink
s patch '{"sound.eq.enabled": false}'
unflag active-hyprazur-eq.service; s patch '{"sound.eq.enabled": true, "sound.eq.bands": null}'
s patch '{"privacy.clipboard.keep": "lock", "privacy.clipboard.enabled": false, "privacy.clipboard.maxItems": 99.6}'
s patch '{"privacy.clipboard.keep": "session", "privacy.clipboard.enabled": true}'
s patch '{"lock.engine": "shell", "lock.background": "screenshot"}'
s patch '{"lock.engine": "hyprlock", "lock.background": "wallpaper", "lock.blurSize": 9}'
flag reject; s patch '{"desktop.gaps.inner": 3, "terminal.kitty.padding": 2}'; s patch '{"displays.vrr": 1}'; unflag reject
s get desktop.gaps.inner
s set desktop.gaps.inner 4
s set appearance.fonts.ui 'Fuenté Sans'
s set apps.terminal foot
s set apps.editor nvim
s set terminal.fish.abbrs '{"g": "git", "é": "it'"'"'s"}'
s set privacy.screencopy.enforce true
s set privacy.screencopy.enforce false
mkdir -p "$H/.local/state/hyprazur/current/theme"; flag .local/state/hyprazur/current/theme/source
s patch '{"appearance.fonts.mono": "Iosevka", "appearance.cursor.size": 30, "appearance.iconTheme": "Tela"}'
flag theme-fails; s patch '{"appearance.accent": "red"}'; unflag theme-fails
s apply gtk cursor nosuchdomain
s set bar.height 40.5
s set bar.height 41.5
s set bar.height 40
s set desktop.opacity.active 1
s set desktop.opacity.active 1.0
s set desktop.opacity.active 0.123456
s set mouse.sensitivity 5
s patch '{"bar.height": "tall", "lock.avatar": 1, "apps.rules": {}, "env.extra": [], "apps.terminal": "x\"y", "appearance.fonts.ui": 3}'
s patch '{"keyboard.layouts": [{"layout": "USA"}, "us"], "env.extra": {"1A": "x"}, "keybinds.custom": [{"id": "music"}], "apps.rules": [{"match": " "}, {"match": "a", "name": "two\nlines", "workspace": "100", "size": "big", "monitor": "DP 1"}], "weather.location": {"lat": "1"}, "bar.layout": {"top": []}, "sound.eq.bands": [1], "sound.disabledCards": [""], "advanced.hyprland": {"misc.vrr": [1]}, "idle.suspendAfter": 30, "displays.managed": true, "displays.monitors": [{"enabled": false}]}'
s patch '{"apps.rules": [{"match": "a", "float": true, "size": "12x34", "opacity": "half"}]}'
s patch '{"advanced.hyprland": {"general.gaps_in.top": 1, "general.gaps_in": 2}}'
s patch '{"keybinds.overrides": {"app.terminal": {"keys": "SUPER + T"}}, "power.powerButton": "lock", "hardware.shaderCache": false, "hardware.browserVideo": false}'
s patch
s patch '{}'
s reset desktop.gaps.inner bar.height
s reset nope
s set nope 1
# A value an older version left behind: `reset --all` clears it, naming it alone is still an error.
jq '.old = {"gone": 1}' "$H/.config/hyprazur/settings.json" > "$H/s.json" && mv "$H/s.json" "$H/.config/hyprazur/settings.json"
s set old.gone 2
s reset --all
s reset old.gone
s apply --all
s check
mv "$H/calls.log" "$OUTDIR/calls.log"; sed -i "s#$H#@HOME@#g" "$OUTDIR/calls.log"
# The files the commands wrote (backups are named after the second they were made in).
rm -rf "$H/.local/state/hyprazur/settings/backups" "$H/.local/state/hyprazur/settings/.lock"
mkdir -p "$OUTDIR/home/.local/state"; cp -R "$H/.config" "$OUTDIR/home/"; cp -R "$H/.local/state/hyprazur" "$OUTDIR/home/.local/state/"
grep -rl "$H" "$OUTDIR/home" | while read -r f; do sed -i "s#$H#@HOME@#g" "$f"; done
