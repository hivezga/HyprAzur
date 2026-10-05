#!/usr/bin/env bash
# Refresh the local documentation mirrors (shallow clones).
set -euo pipefail
cd "$(dirname "$0")"
for d in hyprland-wiki cachyos-wiki omarchy-source quickshell-docs; do
  echo "==> $d"
  git -C "$d" pull --ff-only --depth 1
  git -C "$d" log -1 --format='    %h  %cs  %s'
done

# quickshell-source is pinned to the installed quickshell version (API docs must match).
qs_ver="v$(pacman -Q quickshell | awk '{print $2}' | cut -d- -f1)"
echo "==> quickshell-source (pinned to $qs_ver)"
git -C quickshell-source fetch -q --depth 1 origin tag "$qs_ver"
git -C quickshell-source -c advice.detachedHead=false checkout -q "$qs_ver"
