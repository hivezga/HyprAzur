#!/usr/bin/env bash
# HyprAzur installer (user level; system steps live in system/apply.sh). The only thing it asks
# sudo for is Rust, to build the backend, when that is missing.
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
for arg in "$@"; do
  case $arg in
    --dev) MODE=dev ;;
    -h|--help) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "install.sh: unknown option $arg (try --help)" >&2; exit 2 ;;
  esac
done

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

UPDATED_STUBS=()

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
      UPDATED_STUBS+=("${src#"$REPO/config/"}")   # relative to config/ and ~/.config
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

hypr_accepts() {
  # hypr_accepts <hyprazur dir>: Hyprland accepts that HyprAzur with your config files.
  [[ -f $HOME/.config/hypr/hyprland.lua ]] && command -v Hyprland >/dev/null || return 0
  HYPRAZUR_PATH="$1" Hyprland --verify-config -c "$HOME/.config/hypr/hyprland.lua" >"$STATE/verify-config.log" 2>&1 \
    && grep -q "config ok" "$STATE/verify-config.log"
}

say "Installing HyprAzur ($MODE mode) from $REPO"
mkdir -p "$STATE"

# 0. The backend (core/, Rust): built in this clone before anything is replaced, so a
# build that fails leaves the installed HyprAzur as it was. Everything `hyprazur` does with
# settings, themes, hardware and web apps goes through it, so there is no install without it.
CORE_BIN="$REPO/core/target/release/hyprazur-core"
# Without Rust, the backend GitHub built from this very source is downloaded instead. Builds
# are published under the git tree hash of core/ (.github/workflows/backend-release.yml), so
# only a clone whose core/ is unchanged can ask for one, and it gets exactly its own code.
RELEASES="https://github.com/hivezga/HyprAzur/releases/download"
fetch_core() {
  local tree dir=$STATE/core-download name=hyprazur-core-x86_64
  [[ $(uname -m) == x86_64 ]] && command -v curl >/dev/null && command -v sha256sum >/dev/null || return 1
  git -C "$REPO" diff --quiet HEAD -- core 2>/dev/null || return 1
  [[ -z $(git -C "$REPO" status --porcelain -- core 2>/dev/null) ]] || return 1
  tree=$(git -C "$REPO" rev-parse --verify --quiet HEAD:core) || return 1
  rm -rf "$dir"; mkdir -p "$dir"
  curl -fsL --max-time 120 -o "$dir/$name" "$RELEASES/core-$tree/$name" || return 1
  curl -fsL --max-time 30 -o "$dir/$name.sha256" "$RELEASES/core-$tree/$name.sha256" || return 1
  (cd "$dir" && sha256sum --check --status "$name.sha256") || return 1
  chmod +x "$dir/$name"
  "$dir/$name" theme >/dev/null 2>&1 || (($? == 2)) || return 1   # it runs here (usage: exit 2)
}
FETCHED=0
if ! command -v cargo >/dev/null; then
  say "Downloading the backend (Rust isn't installed, so it isn't built here)"
  if fetch_core; then
    FETCHED=1
  else
    echo "    No ready-made backend for this version of the source."
  fi
fi
# Failing that, on a new machine (this runs before system/apply.sh installs the packages)
# Rust is the one package this installer offers to install itself.
if ((!FETCHED)) && ! command -v cargo >/dev/null && command -v pacman >/dev/null && [[ -t 0 ]]; then
  read -rp "    The backend is built with Rust, which isn't installed. Install it now (sudo pacman -S --needed rust)? [Y/n] " answer
  if [[ $answer != [nN]* ]]; then
    sudo pacman -S --needed rust || echo "    Rust wasn't installed." >&2
    hash -r
  fi
fi
if ((FETCHED)); then
  if [[ $MODE == dev ]]; then
    # A --dev install runs the backend from the clone, where a build would have put it.
    install -D "$STATE/core-download/hyprazur-core-x86_64" "$CORE_BIN"
  else
    CORE_BIN="$STATE/core-download/hyprazur-core-x86_64"
  fi
elif command -v cargo >/dev/null; then
  say "Building the backend (about a minute the first time)"
  # --locked: exactly the library versions recorded in core/Cargo.lock.
  if ! (cd "$REPO/core" && nice -n 19 cargo build --release --locked) >"$STATE/core-build.log" 2>&1; then
    tail -n 20 "$STATE/core-build.log" | sed 's/^/    /' >&2
    echo "The backend didn't build; nothing was changed. Full log: $STATE/core-build.log" >&2
    exit 1
  fi
else
  echo "HyprAzur needs its backend, and there is no ready-made one for this source and no Rust" >&2
  echo "to build it. Install Rust (sudo pacman -S --needed rust) and run this again." >&2
  echo "Nothing was changed." >&2
  exit 1
fi

# A first install has nothing for migrations to change (see step 7).
FRESH=0
[[ -d $STATE/migrations ]] || FRESH=1

# 1. HyprAzur itself -> ~/.local/share/hyprazur
mkdir -p "$(dirname "$TARGET")"
# Where `hyprazur update` pulls from. (The commit it installed is written at the very end:
# an install that stops halfway must not look up to date to the next `hyprazur update`.)
printf '%s\n' "$REPO" >"$STATE/source"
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
  # Build the new copy next to the old one and swap them in one step: Hyprland and the
  # shell watch these files, so they must never see a half-copied tree.
  NEXT="$TARGET.next"
  rm -rf "${NEXT:?}"
  mkdir -p "$NEXT"
  # config/: the current stubs, to compare yours against.
  for dir in bin default config shell themes migrations packages system; do
    cp -r "$REPO/$dir" "$NEXT/$dir"
  done
  cp "$REPO/VERSION" "$NEXT/VERSION"
  # A copy has no git: keep which commit it is (`hyprazur --version`, System Settings > About).
  git -C "$REPO" describe --tags --match 'v[0-9]*' --always --dirty >"$NEXT/BUILD" 2>/dev/null || rm -f "$NEXT/BUILD"
  install -D "$CORE_BIN" "$NEXT/core/target/release/hyprazur-core"
  # Don't install defaults that Hyprland rejects together with your config files (also when
  # switching from a --dev link: the link stays until the new copy has passed).
  if [[ -e $TARGET ]] && ! hypr_accepts "$NEXT"; then
    rm -rf "${NEXT:?}"
    echo "Hyprland rejects the new HyprAzur defaults with your config; nothing was changed." >&2
    echo "Details: $STATE/verify-config.log" >&2
    exit 1
  fi
  # The old tree stays as $PREV until the next update: the way back if this one goes
  # wrong, and where old data (e.g. web apps before 0009) is still found by migrations.
  PREV="$TARGET.prev"
  [[ -L $TARGET ]] && rm "$TARGET"
  if [[ -d $TARGET ]]; then
    # One step, so Hyprland and the shell (they watch these files) never see a gap.
    mv --exchange "$NEXT" "$TARGET" 2>/dev/null || { rm -rf "${PREV:?}"; mv "$TARGET" "$PREV"; mv "$NEXT" "$TARGET"; }
    if [[ -d $NEXT ]]; then
      rm -rf "${PREV:?}"
      mv "$NEXT" "$PREV"
    fi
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

# The check above used your old stubs; some were just updated. Check the combination
# that's really installed now, and put the previous HyprAzur back if it's rejected.
if [[ $MODE == copy && ${#UPDATED_STUBS[@]} -gt 0 && -d ${PREV:-} ]] && ! hypr_accepts "$TARGET"; then
  echo "Hyprland rejects the new HyprAzur with your config files; putting the previous one back." >&2
  for rel in "${UPDATED_STUBS[@]}"; do
    [[ -f $PREV/config/$rel ]] && cp "$PREV/config/$rel" "$HOME/.config/$rel" \
      && record_stub "$HOME/.config/$rel" "$(sum "$PREV/config/$rel")"
  done
  rm -rf "${TARGET:?}.rejected"
  mv --exchange "$PREV" "$TARGET" 2>/dev/null || { mv "$TARGET" "$TARGET.rejected"; mv "$PREV" "$TARGET"; }
  [[ -d $PREV ]] && mv "$PREV" "$TARGET.rejected"
  rm -f "$STATE/source-rev"   # so the next update tries again
  echo "Details: $STATE/verify-config.log (the rejected version is in $TARGET.rejected)" >&2
  exit 1
fi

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
  dest="$HOME/.config/systemd/user/$(basename "$unit")"
  # ln -sfn onto a real folder (e.g. your own hyprsunset.service.d) would link inside it.
  [[ -d $dest && ! -L $dest ]] && backup "$dest"
  ln -sfn "$unit" "$dest"
done
prune_links() {
  # prune_links <dir>: remove links into HyprAzur that point at files it no longer ships.
  local link
  for link in "$1"/*; do
    [[ -L $link && ! -e $link && $(readlink "$link") == "$TARGET"/* ]] || continue
    rm -f "$link"
    echo "    removed ${link#"$HOME"/} (no longer part of HyprAzur)"
  done
}
prune_links "$HOME/.config/systemd/user"
# Enablement links of units that were just removed.
for link in "$HOME"/.config/systemd/user/*.wants/*; do
  [[ -L $link && ! -e $link && $(readlink "$link") == "$HOME/.config/systemd/user/"* ]] && rm -f "$link"
done
# Without a user session bus (an SSH or TTY login) the units load at the next login.
HAVE_BUS=1
systemctl --user daemon-reload 2>/dev/null || { HAVE_BUS=0; echo "    no user session here: services load at your next login"; }
# Started by graphical-session.target in the uwsm session.
if ((HAVE_BUS)); then
  # One at a time: systemctl enables none of a list when one unit is missing (on a new PC the
  # packages come later, from system/apply.sh), and HyprAzur's own units must not wait for those.
  for unit in hyprazur-shell.service hyprazur-update-check.path hyprpolkitagent.service hypridle.service cliphist.service; do
    if systemctl --user cat "$unit" >/dev/null 2>&1; then
      systemctl --user enable "$unit" 2>&1 | sed 's/^/    /' || true
    else
      echo "    $unit isn't installed yet (system/apply.sh installs the packages); enable it later: systemctl --user enable $unit"
    fi
  done
  # The shell draws the wallpaper now; hyprpaper stays installed as a fallback only.
  systemctl --user disable hyprpaper.service 2>/dev/null || true
fi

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
prune_links "$HOME/.local/share/applications"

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

# Only now is this commit fully installed: `hyprazur update` compares against it.
git -C "$REPO" rev-parse HEAD >"$STATE/source-rev" 2>/dev/null || rm -f "$STATE/source-rev"

say "Done."
[[ -d $BACKUP ]] && echo "    Replaced files were backed up to $BACKUP"
echo "    System-level steps (needs sudo, run once): $REPO/system/apply.sh"
echo "    Then log out and pick \"Hyprland (uwsm-managed)\" in SDDM."
