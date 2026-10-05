#!/usr/bin/env bash
# HyprAzur system-level setup. Run as your user; it asks for sudo itself.
#
#   ~/HyprAzur/system/apply.sh            apply everything below
#   ~/HyprAzur/system/apply.sh --dry-run  only print what would change
#
# Every step is idempotent and uses drop-in files (never edits package-owned
# files). A Snapper snapshot of / is taken first, so `snapper undochange` or
# booting the snapshot from the Limine menu rolls it all back.

set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(dirname "$HERE")
DRY=0
[[ ${1:-} == --dry-run ]] && DRY=1

step() { printf '\n\033[1;36m==>\033[0m %s\n' "$*"; }
run() {
  printf '    $ %s\n' "$*"
  (( DRY )) || "$@"
}
install_file() {
  # install_file <repo-relative src> <dest> [mode]
  local src="$HERE/$1" dest=$2 mode=${3:-644}
  if sudo test -f "$dest" && sudo cmp -s "$src" "$dest"; then
    echo "    unchanged $dest"
    return
  fi
  run sudo install -Dm"$mode" "$src" "$dest"
}

(( DRY )) || sudo -v

step "Snapshot of / before changes"
run sudo snapper -c root create -d "HyprAzur system/apply.sh" --cleanup-algorithm number

# ---------------------------------------------------------------- Phase 1 --
step "sched-ext: scx_lavd (Auto mode) via scx_loader"
install_file etc/scx_loader/config.toml /etc/scx_loader/config.toml
if systemctl is-enabled --quiet scx.service 2>/dev/null; then
  # The old scx.service and scx_loader must not run together (CachyOS wiki).
  run sudo systemctl disable --now scx.service
fi
run sudo systemctl enable --now scx_loader.service

# ---------------------------------------------------------------- Phase 2 --
step "Packages HyprAzur needs that may still be missing"
mapfile -t pkgs < <(grep -hvE '^\s*(#|$)' "$REPO/packages/core.txt" "$REPO/packages/desktop.txt")
missing=()
for p in "${pkgs[@]}"; do pacman -Q "$p" >/dev/null 2>&1 || missing+=("$p"); done
if (( ${#missing[@]} )); then
  run sudo pacman -S --needed "${missing[@]}"
else
  echo "    all installed"
fi

step "Done"
echo "    Log out and choose \"Hyprland (uwsm-managed)\" in SDDM (it is remembered after that)."
