#!/usr/bin/env bash
# Bar 2.0: the on/off switches under bar.widgets became a module layout (bar.layout).
# Modules you had turned off stay out of the bar.
set -euo pipefail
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
  {
    start: ["logo", "workspaces", "windowTitle"],
    center: ["media", "clock", "weather"],
    end: ["privacy", "recording", "keyboard", "updates", "tray", "stats", "caffeine",
          "audio", "network", "bluetooth", "notifications", "power"]
  } as $layout
  | if (.bar | type) == "object" and .bar.widgets != null then
      [.bar.widgets | objects | to_entries[] | select(.value == false) | .key] as $off
      | if (.bar | has("layout") | not) and ($off | length) > 0
        then .bar.layout = ($layout | map_values(. - $off)) else . end
      | del(.bar.widgets)
    else . end'
