#!/usr/bin/env bash
# UI: new bar module "Bluetooth devices" (connected headsets etc. with battery). A custom
# bar layout gets it just before the control center (or at the end of the bar without one).
# A layout that already has it, anywhere, is left alone.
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
  ((.bar | objects | .layout) // null) as $layout
  | if ($layout | type) != "object" or any($layout[] | arrays | .[]; . == "btDevices") then .
    else
      (first($layout | to_entries[] | select(.value | arrays | index("controlCenter") != null) | .key) // "end") as $zone
      | .bar.layout[$zone] |= ((arrays // []) as $l | ($l | index("controlCenter")) as $i
          | if $i == null then $l + ["btDevices"] else $l[:$i] + ["btDevices"] + $l[$i:] end)
    end'
