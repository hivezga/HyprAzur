#!/usr/bin/env bash
# System Settings P4: the terminal moved from launcher.terminal to apps.terminal,
# and fish, kitty, MangoHud and the tearing list now read generated settings.
set -euo pipefail
export HYPRAZUR_PATH="${HYPRAZUR_PATH:-$HOME/.local/share/hyprazur}"
# edit_json <file> <jq filter>: rewrite a JSON file through jq, only when that changes it.
edit_json() {
  local file=$1 filter=$2 next
  [[ -s $file ]] || return 0
  next=$(mktemp "$file.XXXXXX")
  # An empty result is a mistake in the filter, never the new file.
  if jq --indent 2 "$filter" "$file" >"$next" && [[ -s $next ]] && ! cmp -s "$file" "$next"; then
    mv "$next" "$file"
  else
    rm -f "$next"
  fi
}
edit_json "$HOME/.config/hyprazur/settings.json" '
  (.launcher // {}).terminal as $term
  | if ($term | type) == "string" and $term != "" then
      del(.launcher.terminal)
      | .apps.terminal //= $term
      | if .launcher == {} then del(.launcher) else . end
    else . end'
# apps.terminal also sets $TERMINAL (the "env" domain).
"$HYPRAZUR_PATH/bin/hyprazur" settings apply vars env fish apps kitty themed >/dev/null
