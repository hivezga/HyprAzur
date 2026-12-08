#!/usr/bin/env bash
# Alacritty follows the theme: its config imports HyprAzur's defaults, which import the theme's colors.
set -euo pipefail
HYPRAZUR_PATH="${HYPRAZUR_PATH:-$HOME/.local/share/hyprazur}"
conf="$HOME/.config/alacritty/alacritty.toml"
if [[ -e $conf || -L $conf ]]; then
  grep -qs "hyprazur" "$conf" || echo "    kept your ~/.config/alacritty/alacritty.toml; for the theme's colors, add to it: [general] import = [\"~/.local/share/hyprazur/default/alacritty/alacritty.toml\"]"
else
  mkdir -p "$(dirname "$conf")"
  cp "$HYPRAZUR_PATH/config/alacritty/alacritty.toml" "$conf"
fi
# The colors file for the theme in use (later theme changes write it themselves).
[[ -x $HOME/.local/bin/hyprazur ]] && "$HOME/.local/bin/hyprazur" theme refresh >/dev/null 2>&1 || true
