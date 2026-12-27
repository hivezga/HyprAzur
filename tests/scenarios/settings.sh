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
  "systemctl --user is-enabled --quiet "*) [ -e "$HOME/enabled-$4" ]; exit ;;
  "systemd-run "*) [ ! -e "$HOME/no-timer" ]; exit ;;
  "pw-dump"*) [ -e "$HOME/no-sink" ] && { echo '[]'; exit; }
     echo '[{"id": 41, "info": {"props": {"node.name": "alsa_output.usb"}}}, {"id": 7}, {"id": 52, "info": {"props": {"node.name": "hyprazur_eq_sink"}}}]' ;;
  # "broken": a mistake in one of your own files, there with and without the change. "reject":
  # the change itself is wrong (nothing is staged when the running config is checked).
  "Hyprland --verify-config"*) bad=; staged=$HYPRAZUR_VERIFY_STATE/hyprazur/settings
     [ -e "$HOME/broken" ] && { bad=1; printf '======== Config parsing result:\n\n/x/looknfeel.lua:9: oops\n'; }
     if [ -e "$HOME/reject" ] && [ -e "$staged/hyprland.lua" ]; then bad=1; printf '==== x\nDEBUG y\n\033[31mConfig error in /tmp/hyprazur-verify-abc12/hyprazur/settings/hyprland.lua:3: bad value\033[0m\n'; fi
     [ -n "$bad" ] || echo "config ok" ;;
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
  local session=()
  # "session": inside Hyprland, as far as its socket is concerned (nothing answers on it).
  [[ -e $H/session ]] && session=(XDG_RUNTIME_DIR="$H/run" HYPRLAND_INSTANCE_SIGNATURE=test)
  local env=("${session[@]}" HOME="$H" HYPRAZUR_PATH="$REPO" PATH="$H/bin" LANG=C.UTF-8 TZ=UTC HYPRAZUR_HW_PROFILE="$REPO/tests/golden/fixtures/hw-hybrid-laptop.json" HYPRAZUR_HW_VA=iHD)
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
# The island: its own settings file keeps every line HyprAzur doesn't write.
mkdir -p "$H/.config/Skylight" "$H/.local/state/hyprazur/current/theme"
printf '# mine\ntheme = solid\nfavourite = spotify\n' > "$H/.config/Skylight/settings.txt"
echo '{"mode": "dark", "background": "#1B1A28", "dark_background": "#13121c", "darker_background": "#0d0c13", "foreground": "#d4d2e4", "accent": "#967fe6",
  "red": "#d59090", "orange": "#d5b090", "yellow": "#d5c790", "green": "#9cd590", "magenta": "#be87de"}' > "$H/.local/state/hyprazur/current/theme/colors.json"
# Outside a session it's only set to start at login; inside one it starts too.
s set bar.mode both
flag enabled-hyprazur-island.service
s apply island
mkdir -p "$H/run/hypr/test"; : > "$H/run/hypr/test/.socket.sock"; flag session
s apply island
flag active-hyprazur-island.service
s apply island
unflag session
s patch '{"bar.island.monitors": ["DP-1", "DP-3"], "bar.height": 46}'
s set bar.position left
s apply island
cp "$H/.config/Skylight/settings.txt" "$OUTDIR/island-on.txt"
s patch '{"bar.shared.media": "bar", "bar.shared.clock": "bar", "bar.island.open": "hover", "bar.island.notify": ["Mail", "Team Chat"], "bar.island.focusMinutes": 50}'
cp "$H/.config/Skylight/settings.txt" "$OUTDIR/island-shared.txt"
mkdir -p "$H/.config/systemd/user/graphical-session.target.wants"
ln -s ../hyprazur-island.service "$H/.config/systemd/user/graphical-session.target.wants/hyprazur-island.service"
s set bar.mode modules
# Off keeps the unit (a link into HyprAzur), so it can be turned on again.
[[ -L $H/.config/systemd/user/hyprazur-island.service && ! -L $H/.config/systemd/user/graphical-session.target.wants/hyprazur-island.service ]] \
  && echo "unit kept, not started at login" > "$OUTDIR/island-off.txt"
rm -f "$H/.config/systemd/user/hyprazur-island.service"
# Empty by now, and Git keeps no empty folders in the snapshots.
rmdir "$H/.config/systemd/user/graphical-session.target.wants"
# A mistake in one of your own Hyprland files: other settings still work, a wrong change doesn't.
flag broken
s set desktop.gaps.inner 7
flag reject; s set desktop.gaps.inner 8; s apply hyprland; unflag reject
unflag broken
s set apps.terminal alacritty
mv "$H/calls.log" "$OUTDIR/calls.log"; sed -i "s#$H#@HOME@#g" "$OUTDIR/calls.log"
# The files the commands wrote (backups are named after the second they were made in).
rm -rf "$H/.local/state/hyprazur/settings/backups" "$H/.local/state/hyprazur/settings/.lock"
mkdir -p "$OUTDIR/home/.local/state"; cp -R "$H/.config" "$OUTDIR/home/"; cp -R "$H/.local/state/hyprazur" "$OUTDIR/home/.local/state/"
grep -rl "$H" "$OUTDIR/home" | while read -r f; do sed -i "s#$H#@HOME@#g" "$f"; done
