#!/usr/bin/env bash
# HyprAzur installer (user level — never needs sudo; system steps live in system/apply.sh).
#
#   ./install.sh          copy HyprAzur into ~/.local/share/hyprazur, config stubs once
#   ./install.sh --dev    symlink everything to this repo (live editing; repo tracks your config)
#
# Safe to re-run. Anything it replaces is backed up to
# ~/.local/state/hyprazur/backups/<timestamp>/ first.

set -euo pipefail

REPO=$(cd "$(dirname "$0")" && pwd)
MODE=copy
[[ ${1:-} == --dev ]] && MODE=dev

TARGET="$HOME/.local/share/hyprazur"
STATE="$HOME/.local/state/hyprazur"
BACKUP="$STATE/backups/$(date +%Y%m%d-%H%M%S)"

say() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }

backup() {
  # backup <path>: move an existing file aside, keeping its path under $BACKUP.
  local path=$1 rel
  [[ -e $path || -L $path ]] || return 0
  rel=${path#"$HOME"/}
  mkdir -p "$BACKUP/$(dirname "$rel")"
  mv "$path" "$BACKUP/$rel"
  echo "    backed up ~/$rel"
}

MANIFEST="$STATE/installed-stubs"

place() {
  # place <src> <dest>: symlink (dev) or copy-once (copy) a user-facing file.
  # Copy mode records every stub it places in $MANIFEST; a file listed there is
  # the user's from then on and is never overwritten. Anything else at that path
  # (e.g. CachyOS's stock hyprland.lua) is backed up and replaced once.
  local src=$1 dest=$2
  mkdir -p "$(dirname "$dest")"
  if [[ $MODE == dev ]]; then
    [[ -L $dest && $(readlink "$dest") == "$src" ]] && return 0
    backup "$dest"
    ln -s "$src" "$dest"
  else
    if [[ -e $dest ]] && grep -qxF "$dest" "$MANIFEST" 2>/dev/null && [[ ! -L $dest ]]; then
      return 0
    fi
    backup "$dest"
    cp "$src" "$dest"
    grep -qxF "$dest" "$MANIFEST" 2>/dev/null || echo "$dest" >>"$MANIFEST"
  fi
}

say "Installing HyprAzur ($MODE mode) from $REPO"

# 1. HyprAzur itself -> ~/.local/share/hyprazur
mkdir -p "$(dirname "$TARGET")" "$STATE"
if [[ $MODE == dev ]]; then
  if [[ ! -L $TARGET || $(readlink "$TARGET") != "$REPO" ]]; then
    backup "$TARGET"
    ln -s "$REPO" "$TARGET"
  fi
else
  [[ -L $TARGET ]] && rm "$TARGET"
  mkdir -p "$TARGET"
  for dir in bin lib default shell themes migrations packages system; do
    rm -rf "${TARGET:?}/$dir"
    cp -r "$REPO/$dir" "$TARGET/$dir"
  done
fi

# 2. The hyprazur command
mkdir -p "$HOME/.local/bin"
ln -sfn "$TARGET/bin/hyprazur" "$HOME/.local/bin/hyprazur"

# 3. User config stubs -> ~/.config
say "Config files"
# Hyprland live-reloads when hyprland.lua changes, so every module it requires
# must already be in place: the entry file goes last.
while IFS= read -r -d '' file; do
  rel=${file#"$REPO/config/"}
  [[ $rel == hypr/hyprland.lua ]] && continue
  place "$file" "$HOME/.config/$rel"
done < <(find "$REPO/config" -type f -print0 | sort -z)
place "$REPO/config/hypr/hyprland.lua" "$HOME/.config/hypr/hyprland.lua"

# GTK 3/4 (libadwaita) read colors from the active theme. CSS needs an absolute path.
for gtk in gtk-3.0 gtk-4.0; do
  css="$HOME/.config/$gtk/gtk.css"
  if [[ ! -f $css ]] || ! grep -q hyprazur "$css"; then
    mkdir -p "$(dirname "$css")"
    backup "$css"
    printf '/* HyprAzur: theme colors (hyprazur theme set). Your rules below. */\n@import url("file://%s/.local/state/hyprazur/current/theme/gtk.css");\n' "$HOME" >"$css"
  fi
done

# MangoHud reads only ~/.config/MangoHud/MangoHud.conf: point it at the themed one.
mkdir -p "$HOME/.config/MangoHud"
if [[ ! -e $HOME/.config/MangoHud/MangoHud.conf || -L $HOME/.config/MangoHud/MangoHud.conf ]]; then
  ln -sfn "$STATE/current/theme/MangoHud.conf" "$HOME/.config/MangoHud/MangoHud.conf"
fi

# 4. systemd user units
say "Session services"
mkdir -p "$HOME/.config/systemd/user"
for unit in "$TARGET"/default/systemd/user/*; do
  ln -sfn "$unit" "$HOME/.config/systemd/user/$(basename "$unit")"
done
systemctl --user daemon-reload
# Started by graphical-session.target in the uwsm session.
systemctl --user enable hyprazur-shell.service hyprpolkitagent.service hypridle.service \
  cliphist.service 2>&1 | sed 's/^/    /' || true
# The shell draws the wallpaper now; hyprpaper stays installed as a fallback only.
systemctl --user disable hyprpaper.service 2>/dev/null || true

# 5. Default applications
say "Default applications"
xdg-mime default org.gnome.Nautilus.desktop inode/directory
for type in image/png image/jpeg image/webp image/gif image/bmp image/tiff image/avif image/jxl image/svg+xml; do
  xdg-mime default imv.desktop "$type"
done
for type in video/mp4 video/x-matroska video/webm video/quicktime video/x-msvideo audio/mpeg audio/flac audio/ogg audio/x-wav; do
  xdg-mime default mpv.desktop "$type"
done
mkdir -p "$HOME/.config"
printf 'kitty.desktop\n' >"$HOME/.config/xdg-terminals.list"
# App entries (System Settings shows up in the launcher).
mkdir -p "$HOME/.local/share/applications"
for entry in "$TARGET"/default/applications/*.desktop; do
  ln -sfn "$entry" "$HOME/.local/share/applications/$(basename "$entry")"
done

# 6. Theme (first install only) and toggles
if [[ ! -d $STATE/current/theme ]]; then
  say "Theme"
  "$HOME/.local/bin/hyprazur" theme set everforest
fi
[[ -f $STATE/toggles.lua ]] || echo "-- Generated by hyprazur toggle — edits are overwritten." >"$STATE/toggles.lua"

# System Settings: adopt an old shell.json, then generate every file the configs include.
say "System Settings"
"$HOME/.local/bin/hyprazur" settings import-legacy >/dev/null || true
"$HOME/.local/bin/hyprazur" settings apply --all >/dev/null || echo "    (couldn't apply settings; run: hyprazur settings apply)"

# 7. Migrations: a fresh install already has everything they would change.
mkdir -p "$STATE/migrations"
for m in "$TARGET"/migrations/*.sh; do
  [[ -e $m ]] && touch "$STATE/migrations/$(basename "$m")"
done

say "Done."
[[ -d $BACKUP ]] && echo "    Replaced files were backed up to $BACKUP"
echo "    System-level steps (needs sudo, run once): $REPO/system/apply.sh"
echo "    Then log out and pick \"Hyprland (uwsm-managed)\" in SDDM."
