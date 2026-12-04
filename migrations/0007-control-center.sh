#!/usr/bin/env bash
# UI: volume, network and Bluetooth buttons in the bar became one control-center
# button. A layout that has them gets the control center where the first one was.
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
  | if ($layout | type) != "object" or any($layout[] | arrays | .[]; . == "controlCenter") then .
    else
      reduce ($layout | keys_unsorted[]) as $zone ({data: ., done: false};
        reduce ($layout[$zone] | arrays | .[]) as $module ((.data.bar.layout[$zone] |= (arrays |= [])) ;
          if [$module] | inside(["audio", "network", "bluetooth"]) then
            if .done then . else .data.bar.layout[$zone] += ["controlCenter"] | .done = true end
          else .data.bar.layout[$zone] += [$module] end))
      | .data
    end'
