#!/usr/bin/env bash
# The Settings pages' data commands (updates, software, games, account, default apps, displays)
# against stand-in programs and a made-up games folder. usage: pages.sh <core> <work> <out>
set -u
CORE=$1; H=$2/home; OUTDIR=$3; REPO=$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd); cd "$REPO" || exit 1
mkdir -p "$H/bin" "$H/.local/bin" "$H/.config/hyprazur" "$H/.local/state/hyprazur/current/theme" "$OUTDIR"
cat > "$H/bin/stub" <<'STUB'
#!/bin/sh
name=${0##*/}
echo "$name $*" >> "$HOME/calls.log"
flag() { [ -e "$HOME/$1" ]; }
case "$name $*" in
  "checkupdates"*) flag upd-none && exit 2; flag upd-fail && { printf '==> ERROR: Cannot fetch updates\n  mirror down \n' >&2; exit 1; }; flag upd-fail-out && { echo "plain failure"; exit 1; }
     printf 'linux 6.1-1 -> 6.2-1\nkitty 0.40-1 -> 0.41-1\nsomething odd\n' ;;
  "yay -Qua"*) flag aur-fail && exit 1; printf 'hyprqt6engine 1 -> 2\n -> broken\n' ;;
  "pacman -Sp"*) flag sp-fail && exit 1; printf 'core linux\nextra kitty\nnospace\n' ;;
  "pacman -Qq"*) printf 'hyprland\nkitty\njq\n' ;;
  "pacman -Qi"*) printf 'Name            : kitty\nVersion         : 0.40-1\nDescription     : A terminal: fast\nDepends On      : qt6-base>=6.8  foo\nBuild Date      : Mon 01 Jan 2024\n\nName            : oldqt\nDepends On      : bar qt6-base\nBuild Date      : old\n\nVersion : 3\n'; exit 1 ;;
  "pacman -Si"*) printf 'Repository      : extra\nName            : foot\nVersion         : 1.2\nDescription     : Wayland terminal\n' ;;
  "pacman -Qm"*) printf 'kitty 0.40-1\noldqt 1-1\n\n' ;;
  "pacman -Ss"*) printf 'extra/kitty-terminfo 0.40-1\n    Terminfo\nextra/kitty 0.40-1 [Installed]\n    A terminal\ncore/a/b 1 (group)\nnot a hit\n' ;;
  "yay -Ssa"*) printf 'aur/kitty-git r1 (+5 0.1) (Installed: r0)\n    Git build\naur/kitty 9\n' ;;
  "date -d old"*) echo 100 ;;
  "date -d"*) echo 99999999999 ;;
  "qs --private-check-compat") flag qs-bad && exit 1 ;;
  "xdg-settings get"*) echo "firefox.desktop" ;;
  "xdg-mime query default text/plain") printf '\n' ;;
  "xdg-mime query"*) echo "  org.gnome.Loupe.desktop  " ;;
  "gio mime inode/directory") exit 1 ;;
  "gio mime"*) printf 'Default application for x: a.desktop\nRegistered applications:\n\tfirefox.desktop\n\torg.gnome.Loupe.desktop\n\tfirefox.desktop\n\tbad id.desktop\nRecommended applications:\n\tmine.desktop\n' ;;
  "hyprctl monitors all -j") flag no-hypr && exit 1; echo '[{"name": "DP-1", "description": "Dell", "width": 2560, "height": 1440, "refreshRate": 143.99899, "x": 0, "y": 0, "scale": 1.25, "transform": 0, "disabled": false, "currentFormat": "XRGB2101010", "colorManagementPreset": "hdr"}, {"name": "HDMI-A-1", "width": 1920, "height": 1080, "refreshRate": 60.0, "x": 2560, "y": 0, "scale": 1.0, "disabled": true}]' ;;
  "hyprctl workspacerules -j") echo '[{"workspaceString": "1", "monitor": "DP-1", "default": true}, {"workspaceString": "special:x", "monitor": "DP-1"}, {"workspaceString": "2", "monitor": "HDMI-A-1", "persistent": true}]' ;;
  "busctl --system -j get-property"*RealName) flag no-realname && exit 1; echo '{"type": "s", "data": "ada lovelace king"}' ;;
  "busctl --system -j get-property"*IconFile) echo "{\"type\": \"s\", \"data\": \"$HOME/icon.png\"}" ;;
  "busctl --system call"*) flag bus-fail && exit 1 ;;
  "fc-match"*) flag no-font || printf '/usr/share/fonts/Sans-Bold.ttf' ;;
  "magick"*) flag magick-fail && { echo "  magick: no decode delegate  " >&2; exit 1; }; for a; do last=$a; done; : > "${last#PNG:}" ;;
  "sqlite3"*) echo "[{\"name\": \"Battle.net\", \"slug\": \"battlenet\", \"runner\": \"wine\", \"directory\": \"$HOME/Games/bnet\", \"configpath\": \"battlenet-1\"}, {\"name\": null, \"slug\": \"native-game\", \"runner\": \"linux\", \"directory\": null, \"configpath\": null}]" ;;
  "hyprazur migrate --list") printf '0009-something\n\n  \n0010-other\n' ;;
  "hyprazur lock-background") : ;;
esac
exit 0
STUB
chmod +x "$H/bin/stub"
for p in checkupdates yay pacman date qs xdg-settings xdg-mime gio hyprctl busctl fc-match magick sqlite3 kitty foot; do ln -s stub "$H/bin/$p"; done
ln -s ../../bin/stub "$H/.local/bin/hyprazur"
# a games tree
G=$H/Games; mk() { mkdir -p "$(dirname "$1")"; head -c "${2:-10}" /dev/zero > "$1"; }
SR=$H/.local/share/Steam; mkdir -p "$SR/steamapps" "$G/lib2/steamapps" "$G/lib3/steamapps"
printf '"libraryfolders"\n{\n\t"0"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n\t"1"\n\t{\n\t\t"path"\t\t"%s//lib2/"\n\t}\n\t"2" { "path" "/nonexistent/lib" }\n}\n' "$SR" "$G" > "$SR/steamapps/libraryfolders.vdf"
acf() { printf '"AppState"\n{\n\t"appid"\t\t"%s"\n\t"name"\t\t"%s"\n\t"installdir"\t\t"%s"\n}\n' "$2" "$3" "$4" > "$1/steamapps/appmanifest_$2.acf"; }
acf "$SR" 730 "Counter-Strike 2" "Counter-Strike Global Offensive"; acf "$SR" 1493710 "Proton Experimental" "Proton - Experimental"; acf "$SR" 10 'zeta \"quoted\"' ""
acf "$G/lib2" 570 "Dota 2" "dota 2 beta"; acf "$G/lib2" 730 "Duplicate CS" "x"; acf "$G/lib3" 440 "Team Fortress 2" "tf"; : > "$G/lib2/steamapps/appmanifest_1.acf"
mk "$SR/appcache/librarycache/730/library_600x900.jpg"; mk "$SR/appcache/librarycache/570/abc/header.jpg"; mk "$SR/appcache/librarycache/570/aaa/header.jpg"
B="$G/bnet/drive_c/Program Files (x86)"
mk "$B/World of Warcraft/_retail_/Wow.exe"; mk "$B/World of Warcraft/_classic_era_/WowClassic.exe"; mk "$B/StarCraft II/Versions/Base90000/SC2_x64.exe"; mk "$B/StarCraft II/Versions/Base91000/SC2_x64.exe"
mk "$B/Battle.net/Battle.net.exe"; mk "$B/Common Files/x.exe"; mk "$B/Some Game/bin/SomeGame.exe" 5; mk "$B/Some Game/bin/Big Helper Tool.exe" 900; mk "$B/Some Game/other.exe" 500; mk "$B/Empty/readme.txt"
mk "$G/bnet/drive_c/Program Files/Path of Exile/PathOfExile_x64.exe" 50; mk "$G/bnet/drive_c/Program Files/Path of Exile/a/b/Deep (1).exe" 60; mk "$G/bnet/drive_c/Program Files/Path of Exile/a/b/c/TooDeep.exe" 999
mk "$G/plain/Hades/Hades.exe"; mk "$G/plain/Hades/UnityCrashHandler64.exe" 999; mk "$G/plain/Diablo IV/Diablo IV.exe"; mk "$G/plain/Tools/setup.exe"; mk "$G/plain/file.exe"
mkdir -p "$H/.local/share/lutris/games" "$H/.local/share/lutris/banners"; : > "$H/.local/share/lutris/pga.db"; mk "$H/.local/share/lutris/banners/battlenet.jpg"
printf 'game:\n  arch: win64\n  exe: "%s/Battle.net Launcher.exe"\n  prefix: x\n' "$B/Battle.net" > "$H/.local/share/lutris/games/battlenet-1.yml"
mkdir -p "$H/.local/share/applications"; printf '[Desktop Entry]\nType=Application\nName= My App \nName[es]=Mi\n' > "$H/.local/share/applications/mine.desktop"; printf '[Desktop Entry]\nExec=x\n' > "$H/.local/share/applications/firefox.desktop"
echo "{\"gaming\": {\"libraries\": [\"~/Games/lib3/\", \"~/Games/bnet\", \"$G//plain\", \"~/Games/missing\", \"$SR\"], \"classes\": {\"steam:570\": \"dota2\", \"exe:hades.exe\": \"\"}}}" > "$H/.config/hyprazur/settings.json"
echo '{"accent": "#ff0000"}' > "$H/.local/state/hyprazur/current/theme/colors.json"
# The system files the commands read (HYPRAZUR_SYSROOT), so no answer depends on this PC.
mkdir -p "$H/sys/var/log" "$H/sys/usr/share/applications"
printf '[2026-09-01T09:00:00+0000] [ALPM] upgraded qt6-base (6.11.2-1 -> 6.11.3-1)\n[2026-10-01T10:00:00+0000] [ALPM] upgraded qt6-base (6.11.3-1 -> 6.12.0-1)\n[2026-10-02T10:00:00+0000] [ALPM] upgraded kitty (0.39-1 -> 0.40-1)\n' > "$H/sys/var/log/pacman.log"
printf '[Desktop Entry]\nType=Application\nName=Firefox\nExec=firefox\n' > "$H/sys/usr/share/applications/firefox.desktop"
n=0
s() {
  n=$((n+1)); local out rc=0
  echo "## $n: $*" >> "$H/calls.log"
  local env=(HOME="$H" HYPRAZUR_PATH="$REPO" PATH="$H/bin" LANG=C.UTF-8 TZ=UTC HYPRAZUR_SYSROOT="$H/sys")
  out=$(env -i "${env[@]}" "$CORE" settings "$@" 2>&1) || rc=$?
  # The rest of an account (groups, login shell, uid) is this PC's, not the scenario's.
  if [[ $1 == account ]]; then out=$(jq -c '{realName: (.realName | if . == "ada lovelace king" then . else "@OWN NAME@" end), picture}' <<<"$out"); fi
  printf '%s\nrc=%s\n' "$out" "$rc" | sed -e "s#$H#@HOME@#g" -e "s#$(id -un)#@USER@#gI" > "$OUTDIR/$(printf %02d $n)-$1.txt"
}
flag() { : > "$H/$1"; }; unflag() { rm -f "$H/$1"; }
s games
s updates; flag upd-none; s updates; unflag upd-none; flag upd-fail; s updates; unflag upd-fail; flag upd-fail-out; flag aur-fail; s updates; unflag upd-fail-out; flag sp-fail; s updates; unflag sp-fail; unflag aur-fail
rm "$H/bin/yay"; s updates; s pkg-search kitty; ln -s stub "$H/bin/yay"; rm "$H/bin/checkupdates"; s updates; ln -s stub "$H/bin/checkupdates"
s pkg-search kitty; s pkg-search kitty term; s pkg-info kitty foot oldqt; s software; s qt-check; flag qs-bad; s qt-check; unflag qs-bad
s default-apps; s terminals; s set-default browser firefox.desktop; s set-default image org.gnome.Loupe.desktop
s account; : > "$H/icon.png"; s account; flag no-realname; s account; unflag no-realname
s account-name '  Ada   Lovelace '; s account-name Ada Lovelace; flag bus-fail; s account-name Ada; unflag bus-fail
s account-picture --initials; s account; flag no-font; flag no-realname; s account-picture --initials; unflag no-font; unflag no-realname
: > "$H/pic.jpg"
# shellcheck disable=SC2088 # the literal ~ is what is being tested
s account-picture '~/pic.jpg'
flag magick-fail; s account-picture "$H/pic.jpg"; unflag magick-fail; s account-picture --remove; s account-picture --remove
rm "$H/bin/magick"; s account-picture --initials; ln -s stub "$H/bin/magick"
s displays-import; s get displays.monitors; s get displays.workspaces; s displays-import
s import-legacy; echo '{nope' > "$H/.config/hyprazur/shell.json"; s import-legacy
echo '{"bar": {"height": 44}, "launcher": {"terminal": "foot"}, "unknown": {"key": 1}, "version": 3}' > "$H/.config/hyprazur/shell.json"; s import-legacy; s get apps.terminal; s import-legacy
echo '{"bar": {"height": 900}}' > "$H/.config/hyprazur/shell.json"; s import-legacy; : > "$H/.config/hyprazur/shell.json"; s import-legacy
# xkb, about and hypr-options read this PC (layout lists, kernel, Hyprland), so they are not here.
mv "$H/calls.log" "$OUTDIR/calls.log"; me=$(id -un); sed -i -E -e "s#Accounts/User[0-9]+#Accounts/User@UID@#g" -e "s#[^ ]*/hyprazur-picture-[0-9-]+/#@PICTURE LINK@/#g" -e "s#-annotate \\+0\\+0 $(tr a-z A-Z <<<"${me:0:1}") #-annotate +0+0 @OWN INITIAL@ #" -e "s#$H#@HOME@#g" -e "s#$(id -un)#@USER@#gI" "$OUTDIR/calls.log"
mkdir -p "$OUTDIR/home"; cp -r "$H/.config" "$OUTDIR/home/"
grep -rl "$H" "$OUTDIR/home" | while read -r f; do sed -i "s#$H#@HOME@#g" "$f"; done
