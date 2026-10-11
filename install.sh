#!/usr/bin/env bash
# HyprAzur installer (user level — never needs sudo; system steps live in system/apply.sh).
#
#   ./install.sh          copy HyprAzur into ~/.local/share/hyprazur, config stubs once
#   ./install.sh --dev    symlink everything to this repo (live editing; repo tracks your config)
#
# Safe to re-run: that's how HyprAzur updates (`hyprazur update` pulls this clone and
# re-runs it). Anything it replaces is backed up to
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

# One line per stub placed in copy mode: "<path>\t<sha256 of the version we last shipped>".
MANIFEST="$STATE/installed-stubs"

sum() { sha256sum "$1" | cut -d' ' -f1; }

shipped_hash() {
  # shipped_hash <dest>: the hash recorded for a stub (empty for old hash-less lines); fails if unlisted.
  awk -F'\t' -v d="$1" '$1 == d { found = 1; h = $2 } END { print h; exit !found }' "$MANIFEST" 2>/dev/null
}

record_stub() {
  # record_stub <dest> <hash>
  local tmp
  tmp=$(mktemp)
  awk -F'\t' -v d="$1" '$1 != d' "$MANIFEST" >"$tmp" 2>/dev/null || true
  printf '%s\t%s\n' "$1" "$2" >>"$tmp"
  mv "$tmp" "$MANIFEST"
}

place() {
  # place <src> <dest>: symlink (dev) or copy (copy) a user-facing stub.
  # Copy mode: a stub listed in $MANIFEST is the user's. When HyprAzur ships a new
  # version of it, an untouched stub (still what we shipped) is updated; an edited
  # one is kept, with a note. Anything else at that path (e.g. CachyOS's stock
  # hyprland.lua) is backed up and replaced once.
  local src=$1 dest=$2 shipped new rel
  mkdir -p "$(dirname "$dest")"
  if [[ $MODE == dev ]]; then
    [[ -L $dest && $(readlink "$dest") == "$src" ]] && return 0
    backup "$dest"
    ln -s "$src" "$dest"
    return 0
  fi
  new=$(sum "$src")
  if [[ -e $dest && ! -L $dest ]] && shipped=$(shipped_hash "$dest"); then
    [[ $new == "$shipped" ]] && return 0
    rel=${dest#"$HOME"/}
    if cmp -s "$src" "$dest"; then
      :
    elif [[ -n $shipped && $(sum "$dest") == "$shipped" ]]; then
      cp "$src" "$dest"
      echo "    updated ~/$rel"
    elif [[ -n $shipped ]]; then
      echo "    kept your ~/$rel; HyprAzur's version changed: diff ~/$rel $TARGET/config/${src#"$REPO/config/"}"
    fi
    record_stub "$dest" "$new"
    return 0
  fi
  backup "$dest"
  cp "$src" "$dest"
  record_stub "$dest" "$new"
}

say "Installing HyprAzur ($MODE mode) from $REPO"

# A first install has nothing for migrations to change (see step 7).
FRESH=0
[[ -d $STATE/migrations ]] || FRESH=1

# 1. HyprAzur itself -> ~/.local/share/hyprazur
mkdir -p "$(dirname "$TARGET")" "$STATE"
# Where `hyprazur update` pulls from, and the commit it last installed.
printf '%s\n' "$REPO" >"$STATE/source"
git -C "$REPO" rev-parse HEAD >"$STATE/source-rev" 2>/dev/null || rm -f "$STATE/source-rev"
# The remote it came from: `hyprazur update` asks before trusting a different one.
if url=$(git -C "$REPO" remote get-url origin 2>/dev/null) && [[ ! -s $STATE/source-remote ]]; then
  printf '%s\n' "$url" >"$STATE/source-remote"
fi
if [[ $MODE == dev ]]; then
  if [[ ! -L $TARGET || $(readlink "$TARGET") != "$REPO" ]]; then
    backup "$TARGET"
    ln -s "$REPO" "$TARGET"
  fi
else
  [[ -L $TARGET ]] && rm "$TARGET"
  # Build the new copy next to the old one and swap them in one step: Hyprland and the
  # shell watch these files, so they must never see a half-copied tree.
  NEXT="$TARGET.next"
  rm -rf "${NEXT:?}"
  mkdir -p "$NEXT"
  # config/: the current stubs, to compare yours against.
  for dir in bin lib default config shell themes migrations packages system; do
    cp -r "$REPO/$dir" "$NEXT/$dir"
  done
  # Don't install defaults that Hyprland rejects together with your config files.
  if [[ -d $TARGET && -f $HOME/.config/hypr/hyprland.lua ]] && command -v Hyprland >/dev/null; then
    if ! HYPRAZUR_PATH="$NEXT" Hyprland --verify-config -c "$HOME/.config/hypr/hyprland.lua" >"$STATE/verify-config.log" 2>&1 \
        || ! grep -q "config ok" "$STATE/verify-config.log"; then
      rm -rf "${NEXT:?}"
      echo "Hyprland rejects the new HyprAzur defaults with your config; nothing was changed." >&2
      echo "Details: $STATE/verify-config.log" >&2
      exit 1
    fi
  fi
  if [[ -d $TARGET ]]; then
    mv --exchange "$NEXT" "$TARGET" 2>/dev/null || { rm -rf "${TARGET:?}"; mv "$NEXT" "$TARGET"; }
    rm -rf "${NEXT:?}"
  else
    mv "$NEXT" "$TARGET"
  fi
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
  cliphist.service hyprazur-update-check.path 2>&1 | sed 's/^/    /' || true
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

# 7. Migrations: a fresh install already has everything they would change; a
# re-run (an update) runs the new ones.
if ((FRESH)); then
  mkdir -p "$STATE/migrations"
  for m in "$TARGET"/migrations/*.sh; do
    [[ -e $m ]] && touch "$STATE/migrations/$(basename "$m")"
  done
else
  say "Migrations"
  "$HOME/.local/bin/hyprazur" migrate || echo "    (a migration failed; it runs again on the next: hyprazur migrate)"
fi

# An installed copy doesn't hot-reload (only a --dev checkout does): pick up the new files.
if [[ $MODE == copy && -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]]; then
  hyprctl reload >/dev/null 2>&1 || true
  systemctl --user try-restart hyprazur-shell.service 2>/dev/null || true
fi

say "Done."
[[ -d $BACKUP ]] && echo "    Replaced files were backed up to $BACKUP"
echo "    System-level steps (needs sudo, run once): $REPO/system/apply.sh"
echo "    Then log out and pick \"Hyprland (uwsm-managed)\" in SDDM."
