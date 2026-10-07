#!/usr/bin/env bash
# Web app icons and browser profiles moved out of ~/.local/share/hyprazur (HyprAzur's
# own code, replaced on update) to ~/.local/share/hyprazur-webapps. Move them and
# point the web apps' desktop entries at the new place.
set -euo pipefail
old="$HOME/.local/share/hyprazur/webapps"
new="$HOME/.local/share/hyprazur-webapps"
apps="$HOME/.local/share/applications"

[[ -d $old ]] || exit 0
# A running web app holds its profile open: try again on the next update.
if pgrep -f -- "--user-data-dir=$old/" >/dev/null; then
  echo "    close your web apps, then run: hyprazur migrate" >&2
  exit 1
fi

mkdir -p "$new"
for item in "$old"/*; do
  [[ -e $item ]] || continue
  name=${item##*/}
  if [[ -e $new/$name ]]; then
    cp -a --update=none "$item/." "$new/$name/"
    rm -rf "$item"
  else
    mv "$item" "$new/$name"
  fi
done
rmdir "$old" 2>/dev/null || true

shopt -s nullglob
for entry in "$apps"/hyprazur-webapp-*.desktop; do
  sed -i "s|$old/|$new/|g" "$entry"
done
command -v update-desktop-database >/dev/null && update-desktop-database "$apps" 2>/dev/null || true
