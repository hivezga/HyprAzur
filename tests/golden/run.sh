#!/usr/bin/env bash
# Golden tests for the HyprAzur backend: every case runs backend commands in a throwaway
# $HOME with an empty PATH, then compares what they print and write with the snapshots in
# tests/golden/snapshots/. The snapshots are the contract the shell (QML) and bin/hyprazur
# rely on, so a rewrite of the backend has to reproduce them.
#
#   tests/golden/run.sh                 compare with the snapshots
#   tests/golden/run.sh --update        rewrite the snapshots from the current backend
#   tests/golden/run.sh theme           only cases whose name starts with "theme"
#   HYPRAZUR_BACKEND=rust tests/golden/run.sh    test core/target/release/hyprazur-core
#                                       (modules it hasn't got yet still run in Python)
#
# JSON printed on stdout is compared by value (key order and spacing don't matter).
# Files a command writes are compared byte for byte.
set -euo pipefail

REPO=$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd)
HERE=$REPO/tests/golden
FIX=$HERE/fixtures
SNAP=$HERE/snapshots
BACKEND=${HYPRAZUR_BACKEND:-python}
CORE=${HYPRAZUR_CORE:-$REPO/core/target/release/hyprazur-core}
PYTHON=$(command -v python3 || true)
JQ=$(command -v jq) || { echo "golden: jq is needed" >&2; exit 2; }

update=0 filter=""
for arg in "$@"; do
  case $arg in
    --update) update=1 ;;
    -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) filter=$arg ;;
  esac
done
case $BACKEND in
  python) [[ -n $PYTHON ]] || { echo "golden: python3 not found" >&2; exit 2; } ;;
  rust) [[ -n $PYTHON && -x $CORE ]] || { echo "golden: $CORE not built (cargo build --release in core/)" >&2; exit 2; } ;;
  *) echo "golden: HYPRAZUR_BACKEND must be python or rust" >&2; exit 2 ;;
esac

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/nobin"

# Per case: $home (throwaway home), $out (what gets compared), $EXTRA (more environment).
home="" out="" EXTRA=()

# be <module> <args...>: run one backend command in the sealed environment.
be() {
  local mod=$1; shift
  local env=(HOME="$home" HYPRAZUR_PATH="$REPO" PATH="$WORK/nobin" LANG=C.UTF-8 TZ=UTC "${EXTRA[@]}")
  case $BACKEND in
    python) env -i "${env[@]}" "$PYTHON" -B "$REPO/lib/$mod.py" "$@" ;;
    rust)
      # Exit code 3: that module isn't ported yet, so the Python one answers.
      local rc=0
      env -i "${env[@]}" "$CORE" "$mod" "$@" 2>"$WORK/stderr" || rc=$?
      if ((rc == 3)); then
        env -i "${env[@]}" "$PYTHON" -B "$REPO/lib/$mod.py" "$@"
      else
        cat "$WORK/stderr" >&2; return "$rc"
      fi ;;
  esac
}

# rec <name> <module> <args...>: keep the command's stdout (and its exit code when not 0).
rec() {
  local name=$1 rc=0; shift
  be "$@" >"$out/$name.raw" 2>/dev/null || rc=$?
  if "$JQ" -S . "$out/$name.raw" >"$out/$name.json" 2>/dev/null && [[ -s $out/$name.json ]]; then
    rm "$out/$name.raw"
  else
    rm -f "$out/$name.json"; mv "$out/$name.raw" "$out/$name.txt"
  fi
  if ((rc)); then echo "$rc" >"$out/$name.exit"; fi
}

# keep <dir> <as>: copy the files under <dir> into the output (symlinks become "-> target").
# Settings backups are left out: they're named after the second they were made in.
keep() {
  local dir=$1 as=$2 f rel
  [[ -d $dir ]] || return 0
  while IFS= read -r -d '' f; do
    rel=${f#"$dir"/}
    mkdir -p "$out/$as/$(dirname "$rel")"
    if [[ -L $f ]]; then
      echo "-> $(readlink "$f")" >"$out/$as/$rel.symlink"
    else
      cp "$f" "$out/$as/$rel"
    fi
  done < <(find "$dir" \( -type f -o -type l \) ! -name .lock ! -name '*.lock' ! -path '*/backups/*' -print0 | sort -z)
}

# The throwaway paths differ on every run: write them as @HOME@ and @REPO@.
scrub() {
  local f text
  while IFS= read -r -d '' f; do
    text=$(<"$f")
    text=${text//"$home"/@HOME@}
    text=${text//"$REPO"/@REPO@}
    printf '%s\n' "$text" >"$f"
  done < <(grep -rlZF -e "$home" -e "$REPO" "$out" 2>/dev/null || true)
}

# ------------------------------------------------------------------ cases --

case_theme_colors() {
  local t
  for t in "$REPO"/themes/*/; do rec "$(basename "$t")" theme colors "${t%/}"; done
}

case_theme_render() {
  local t
  for t in everforest catppuccin-latte vantablack; do
    mkdir -p "$home/out/$t"
    be theme render "$REPO/themes/$t" "$home/out/$t" "$home/.config/hyprazur/themed" "$REPO/default/themed"
    keep "$home/out/$t" "$t"
  done
}

case_theme_render_settings() {
  # Fonts, accent and icons from System Settings end up in the rendered files.
  be settings patch '{"appearance.fonts.ui": "Inter", "appearance.fonts.mono": "Fira Code", "appearance.accent": "green", "gaming.mangohud.fontSize": 24}' >/dev/null
  mkdir -p "$home/out"
  be theme render "$REPO/themes/nord" "$home/out" "$REPO/default/themed"
  keep "$home/out" nord
}

case_theme_render_user_template() {
  # A template of the user's own wins over ours; a theme's own files need trust.
  mkdir -p "$home/.config/hyprazur/themed" "$home/out"
  printf 'accent={{ accent }} strip={{ accent_strip }} rgb={{ accent_rgb }}\nmix={{ mix accent background 35%% }} font={{ font_ui }} {{ font_ui_size }}\n' >"$home/.config/hyprazur/themed/kitty.conf.tpl"
  be theme render "$REPO/themes/gruvbox" "$home/out" "$home/.config/hyprazur/themed" "$REPO/default/themed"
  cp "$home/out/kitty.conf" "$out/kitty.conf"
  local t
  for t in "$REPO"/themes/*/; do
    rec "overrides-$(basename "$t")" theme overrides "${t%/}" "$REPO/default/themed"
  done
}

case_theme_list() {
  rec list theme list "$REPO/themes" "$home/.config/hyprazur/themes"
}

case_theme_save() {
  rec save theme save "$home/themes/mine" "$(<"$FIX/theme-save.json")" "$REPO/themes/everforest"
  rec colors theme colors "$home/themes/mine"
  rec bad-color theme save "$home/themes/bad" '{"accent": "red; rm -rf"}'
  keep "$home/themes" themes
}

case_theme_refuses_code() {
  # A palette value that isn't a color never reaches Hyprland's Lua config.
  mkdir -p "$home/out"
  rec colors theme colors "$FIX/theme-bad"
  be theme render "$FIX/theme-bad" "$home/out" "$REPO/default/themed" >/dev/null 2>&1 || echo "$?" >"$out/render.exit"
  [[ ! -f $home/out/hyprland.lua ]] || cp "$home/out/hyprland.lua" "$out/hyprland.lua"
}

case_settings_defaults() {
  EXTRA=(HYPRAZUR_HW_PROFILE="$FIX/hw-nvidia-desktop.json" HYPRAZUR_HW_VA=nvidia)
  rec get settings get
  rec get-one settings get bar.height
  rec effective settings effective
  rec effective-some settings effective bar.height desktop.gaps.inner
  rec check settings check
  rec apply settings apply --all
  keep "$home" home
}

case_settings_patch() {
  EXTRA=(HYPRAZUR_HW_PROFILE="$FIX/hw-nvidia-desktop.json" HYPRAZUR_HW_VA=nvidia)
  rec patch settings patch "$(<"$FIX/settings-patch.json")"
  rec get settings get
  rec effective settings effective
  rec set settings set bar.margin 8
  rec set-string settings set bar.clockFormat HH:mm
  rec reset settings reset desktop.gaps.inner
  keep "$home" home
}

# What each domain would write (no files, no reloads): the generators on their own.
case_settings_generate() {
  local conf="$home/.config/hyprazur" state="$home/.local/state/hyprazur"
  mkdir -p "$conf" "$state/current/theme"
  rec defaults settings generate
  cp "$FIX/settings-generate-rich.json" "$conf/settings.json"
  rec rich settings generate
  rec some settings generate kitty env
  # A light theme, a profile picture, a pre-blurred wallpaper.
  cp "$FIX/settings-generate-alt.json" "$conf/settings.json"
  echo '{"mode": "light"}' > "$state/current/theme/colors.json"
  : > "$home/.face"; : > "$state/current/lock-background.png"
  rec alt settings generate
  for style in smooth minimal; do
    echo "{\"desktop\": {\"animations\": {\"style\": \"$style\"}}, \"lock\": {\"avatar\": false}}" > "$conf/settings.json"
    rec "$style" settings generate hyprland lock
  done
}
case_settings_keybinds_displays() {
  rec keybinds settings patch '{"keybinds.overrides": {"app.terminal": {"keys": "SUPER + T"}, "win.pin": {"disabled": true}}, "keybinds.custom": [{"id": "custom.music", "keys": "SUPER + M", "desc": "Music", "action": {"type": "launch", "value": "spotify"}}], "power.powerButton": "suspend"}'
  rec displays settings patch '{"displays.managed": true, "displays.monitors": [{"name": "DP-1", "mode": "2560x1440@144", "position": "0x0", "scale": 1, "enabled": true}], "displays.workspaces": [{"workspace": "1", "monitor": "DP-1", "default": true}]}'
  rec confirm settings confirm
  keep "$home/.local/state/hyprazur" state
  keep "$home/.config/hyprazur" config
}

case_settings_invalid() {
  rec patch settings patch "$(<"$FIX/settings-invalid.json")"
  rec constraint settings patch '{"idle.lockAfter": 600, "idle.screenOffAfter": 300}'
  rec bad-rule settings patch '{"apps.rules": [{"match": "kitty", "opacity": "abc"}]}'
  rec bad-keys settings patch '{"keybinds.overrides": {"x": {"keys": "SUPER + ; rm -rf"}}}'
  rec bad-option settings patch '{"advanced.hyprland": {"bad name": 1}}'
  rec carriage-return settings patch '{"appearance.fonts.mono": "Mono\rfont_size 1"}'
  rec not-json settings patch '{nope'
  rec unknown-command settings frobnicate
  keep "$home/.config/hyprazur" config
}

case_settings_reset_all() {
  be settings patch '{"bar.height": 40, "desktop.gaps.inner": 9}' >/dev/null
  rec reset settings reset --all
  rec get settings get
  keep "$home/.config/hyprazur" config
}

hardware_case() {
  EXTRA=(HYPRAZUR_HW_PROFILE="$FIX/$1.json" HYPRAZUR_HW_VA="$2")
  rec detect hardware detect
  rec plan hardware plan
  rec apply hardware apply
  keep "$home" home
}
case_hardware_nvidia_desktop() { hardware_case hw-nvidia-desktop nvidia; }
case_hardware_nvidia_no_va() { hardware_case hw-nvidia-desktop ""; }
case_hardware_hybrid_laptop() { hardware_case hw-hybrid-laptop iHD,nvidia; }
case_hardware_amd_desktop() { hardware_case hw-amd-desktop radeonsi; }
case_hardware_options_off() {
  # The patch applies the hardware settings too: on the described machine, not on this PC.
  EXTRA=(HYPRAZUR_HW_PROFILE="$FIX/hw-nvidia-desktop.json" HYPRAZUR_HW_VA=nvidia)
  be settings patch '{"hardware.sessionEnv": false, "hardware.browserVideo": false}' >/dev/null
  hardware_case hw-nvidia-desktop nvidia
}

case_webapps_empty() {
  rec list webapps list
  rec browser webapps browser
  rec add-no-browser webapps add Mail https://mail.example.com
  rec remove-missing webapps remove nope
}

# A home with stand-in programs: <name>... become scripts that do nothing.
stand_ins() {
  local name
  mkdir -p "$home/bin"
  for name in "$@"; do
    printf '#!/bin/sh\nexit 0\n' >"$home/bin/$name"
    chmod +x "$home/bin/$name"
  done
}

case_webapps_add() {
  # Chromium is the only browser; nothing is fetched (HYPRAZUR_OFFLINE).
  stand_ins chromium
  EXTRA=(PATH="$home/bin" HYPRAZUR_OFFLINE=1)
  rec browser webapps browser
  rec add webapps add "WhatsApp" web.whatsapp.com --icon "$REPO/themes/nord/preview.png"
  rec add-profile webapps add " My Mail (Work) " "https://Mail.Example.com/u/0/?tab=1#inbox" --separate-profile --hidden
  rec add-odd webapps add 'Sale 50% $HOME "now"' 'https://user:pw@shop.example.com:8443/a/b?q=50%&x=$HOME'
  rec add-no-icon webapps add "Docs" "http://[::1]:8080"
  rec add-again webapps add "WhatsApp" https://web.whatsapp.com/new
  rec list webapps list
  keep "$home/.local/share/applications" applications
  (cd "$home/.local/share/hyprazur-webapps" && find . | sort) >"$out/data.txt"
  rec remove-keep webapps remove my-mail-work --keep-data
  rec remove webapps remove whatsapp
  rec remove-bad-id webapps remove "../x"
  rec list-after webapps list
  (cd "$home/.local/share/hyprazur-webapps" && find . | sort) >"$out/data-after.txt"
}

case_webapps_refused() {
  stand_ins chromium
  EXTRA=(PATH="$home/bin" HYPRAZUR_OFFLINE=1)
  rec javascript webapps add Evil 'javascript:alert(1)'
  rec file webapps add Evil file:///etc/passwd
  rec data webapps add Evil 'data:text/html,<h1>hi</h1>'
  rec space webapps add Evil 'https://a b.example.com'
  rec no-host webapps add Evil 'https://'
  rec port-only webapps add Local localhost:3000
  rec no-name webapps add "   " https://example.com
  rec slash webapps add "a/b" https://example.com
  rec long-name webapps add "$(printf 'x%.0s' {1..61})" https://example.com
  rec symbols-only webapps add "!!!" https://example.com
  rec too-few webapps add OnlyName
  rec list webapps list
}

case_webapps_default_browser() {
  # The default browser is used when it's Chromium-based; its command comes from its entry.
  stand_ins brave chromium
  printf '#!/bin/sh\necho brave-browser.desktop\n' >"$home/bin/xdg-settings"
  chmod +x "$home/bin/xdg-settings"
  mkdir -p "$home/.local/share/applications"
  printf '[Desktop Entry]\nName=Brave\nExec=brave %%U\n' >"$home/.local/share/applications/brave-browser.desktop"
  EXTRA=(PATH="$home/bin" HYPRAZUR_OFFLINE=1)
  rec browser webapps browser
  rec add webapps add "Music" https://music.example.com/
  keep "$home/.local/share/applications" applications
  # A default that isn't Chromium-based: the first installed one that is.
  printf '#!/bin/sh\necho firefox.desktop\n' >"$home/bin/xdg-settings"
  rec browser-firefox-default webapps browser
}

case_tools_keys() {
  rec keys tools keys <"$FIX/binds.json"
  rec empty tools keys <<<'[]'
  rec not-json tools keys <<<'nope'
  rec unknown tools frobnicate </dev/null
}

case_tools_lockout() {
  # 2026-12-04 10:00:10 UTC is 1796378410: the last of three failed logins.
  local last=1796378410
  EXTRA=(HYPRAZUR_FAILLOCK_CONF="$FIX/faillock.conf" HYPRAZUR_NOW=$((last + 20)))
  rec locked tools lockout <"$FIX/faillock.txt"
  EXTRA=(HYPRAZUR_FAILLOCK_CONF="$FIX/faillock.conf" HYPRAZUR_NOW=$((last + 270)))
  rec seconds-left tools lockout <"$FIX/faillock.txt"
  EXTRA=(HYPRAZUR_FAILLOCK_CONF="$FIX/faillock.conf" HYPRAZUR_NOW=$((last + 300)))
  rec over tools lockout <"$FIX/faillock.txt"
  EXTRA=(HYPRAZUR_FAILLOCK_CONF="$home/none.conf" HYPRAZUR_NOW=$((last + 400)))
  rec default-settings tools lockout <"$FIX/faillock.txt"
  EXTRA=(HYPRAZUR_FAILLOCK_CONF="$FIX/faillock.conf" HYPRAZUR_NOW=$((last + 20)))
  rec two-failures tools lockout < <(grep -v '10:00:05' "$FIX/faillock.txt")
  rec no-failures tools lockout </dev/null
}

case_tools_mute_window() {
  # A stand-in pactl that writes down what it's asked; a child of this script plays the
  # part of a browser's audio process.
  mkdir "$home/bin"
  printf '#!/bin/sh\necho "pactl $*" >>"%s/pactl.log"\n' "$home" >"$home/bin/pactl"
  chmod +x "$home/bin/pactl"
  EXTRA=(PATH="$home/bin")
  sleep 30 &
  local child=$! streams
  streams() {
    printf '[{"index": 5, "mute": %s, "properties": {"application.process.id": "%s"}},' "$1" "$child"
    printf ' {"index": 6, "mute": %s, "properties": {"application.process.id": %s}},' "$2" "$$"
    printf ' {"index": 7, "mute": false, "properties": {"application.process.id": "1"}},'
    printf ' {"index": 8, "mute": false, "properties": {}}]'
  }
  rec mute tools mute-window "$$" < <(streams false true)
  rec unmute tools mute-window "$$" < <(streams true true)
  rec child-only tools mute-window "$child" < <(streams false false)
  rec none tools mute-window 4194999 < <(streams false false)
  rec no-pid tools mute-window </dev/null
  kill "$child" 2>/dev/null || true
  cp "$home/pactl.log" "$out/pactl.log"
}

# ------------------------------------------------------------------- run --

fail=0 ran=0
for fn in $(declare -F | awk '$3 ~ /^case_/ {print $3}'); do
  name=${fn#case_}; name=${name//_/-}
  [[ -z $filter || $name == "$filter"* ]] || continue
  home=$WORK/$name/home out=$WORK/$name/out EXTRA=()
  mkdir -p "$home" "$out"
  "$fn"
  scrub
  ran=$((ran + 1))
  if ((update)); then
    rm -rf "${SNAP:?}/$name"; mkdir -p "$SNAP"; cp -r "$out" "$SNAP/$name"
    echo "updated  $name"
  elif diff -r "$SNAP/$name" "$out" >"$WORK/$name/diff" 2>&1; then
    echo "ok       $name"
  else
    echo "FAILED   $name"; sed 's/^/    /' "$WORK/$name/diff" | head -40; fail=1
  fi
done
((ran)) || { echo "golden: no case matches '$filter'" >&2; exit 2; }
exit $fail
