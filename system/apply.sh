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
  if (( DRY )); then
    cmp -s "$src" "$dest" 2>/dev/null && echo "    unchanged $dest" || echo "    would install $dest"
    return
  fi
  if sudo test -f "$dest" && sudo cmp -s "$src" "$dest"; then
    echo "    unchanged $dest"
    return
  fi
  run sudo install -Dm"$mode" "$src" "$dest"
}

if (( ! DRY )); then
  # sudo without a terminal counts as a failed login and 3 of those lock the
  # account (pam_faillock), so refuse to run unattended.
  [[ -t 0 ]] || { echo "Run this in a terminal: it needs your sudo password." >&2; exit 1; }
  sudo -v
fi

step "Snapshot of / before changes"
# (sched-ext, SDDM, Plymouth and package steps below are all reversible by this snapshot;
#  /boot is FAT and not snapshotted, so the Limine step keeps its own backup.)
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

ask() {
  # ask "question" -> 0 for yes. Dry runs answer no.
  (( DRY )) && { echo "    (dry run: would ask) $1"; return 1; }
  local reply
  read -r -p "    $1 [y/N] " reply
  [[ $reply == [yY]* ]]
}

step "Login lockout: 10 attempts, 2-minute lockout (CachyOS default: 3 attempts, 10 minutes)"
# Same values Omarchy uses. Set in faillock.conf (pacman keeps local edits).
if grep -qE '^\s*deny\s*=\s*10\b' /etc/security/faillock.conf && grep -qE '^\s*unlock_time\s*=\s*120\b' /etc/security/faillock.conf; then
  echo "    already set"
elif ask "Allow 10 password attempts before a 2-minute lockout?"; then
  run sudo sed -i -E 's/^#?\s*deny\s*=.*/deny = 10/; s/^#?\s*unlock_time\s*=.*/unlock_time = 120/' /etc/security/faillock.conf
else
  echo "    skipped"
fi

# ---------------------------------------------------------------- Phase 6 --
step "Login screen: HyprAzur SDDM theme"
if (( DRY )); then
  echo "    would install $HERE/sddm/hyprazur -> /usr/share/sddm/themes/hyprazur"
else
  sudo rm -rf /usr/share/sddm/themes/hyprazur
  sudo cp -r "$HERE/sddm/hyprazur" /usr/share/sddm/themes/hyprazur
fi
install_file etc/sddm.conf.d/10-hyprazur.conf /etc/sddm.conf.d/10-hyprazur.conf

step "Boot splash: HyprAzur Plymouth theme"
if (( DRY )); then
  echo "    would install $HERE/plymouth/hyprazur -> /usr/share/plymouth/themes/hyprazur"
else
  sudo rm -rf /usr/share/plymouth/themes/hyprazur
  sudo cp -r "$HERE/plymouth/hyprazur" /usr/share/plymouth/themes/hyprazur
fi
if [[ $(plymouth-set-default-theme 2>/dev/null) == hyprazur ]]; then
  echo "    already the default splash"
elif ask "Make it the boot splash? (rebuilds the initramfs with limine-mkinitcpio, ~1 min)"; then
  run sudo plymouth-set-default-theme hyprazur
  run sudo limine-mkinitcpio
else
  echo "    skipped (CachyOS's splash stays). Later: sudo plymouth-set-default-theme hyprazur && sudo limine-mkinitcpio"
fi

step "Boot menu: Limine colors + wallpaper"
limine_themed() { (( ! DRY )) && sudo grep -q '>>> HyprAzur theme >>>' /boot/limine.conf 2>/dev/null; }
if limine_themed && ! ask "Limine is already themed. Refresh it?"; then
  echo "    unchanged"
elif limine_themed || ask "Theme the Limine boot menu? (edits /boot/limine.conf, backup kept, config re-enrolled)"; then
  backup="/boot/limine.conf.hyprazur-backup"
  run sudo cp /boot/limine.conf "$backup"
  run sudo python3 "$HERE/limine-theme.py" "$HERE/assets/limine.png"
  if ! run sudo limine-enroll-config; then
    echo "    !! enrolling failed — restoring the previous limine.conf"
    run sudo cp "$backup" /boot/limine.conf
    run sudo limine-enroll-config
  fi
else
  echo "    skipped"
fi

# ---------------------------------------------------------------- Phase 7 --
step "Gaming (optional): Steam, Proton-CachyOS, Lutris, Heroic, gamescope, MangoHud"
mapfile -t gaming < <(grep -hvE '^\s*(#|$)' "$REPO/packages/gaming.txt")
if pacman -Q "${gaming[@]}" >/dev/null 2>&1; then
  echo "    already installed"
elif ask "Install the CachyOS gaming packages?"; then
  run sudo pacman -S --needed "${gaming[@]}"
else
  echo "    skipped"
fi

step "Done"
echo "    Log out and choose \"Hyprland (uwsm-managed)\" in SDDM (it is remembered after that)."
