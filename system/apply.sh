#!/usr/bin/env bash
# HyprAzur system-level setup. Run as your user; it asks for sudo itself.
#
#   ~/HyprAzur/system/apply.sh            apply everything below
#   ~/HyprAzur/system/apply.sh --dry-run  only print what would change
#   --only scx,packages,faillock,sddm,plymouth,limine,gaming   just those steps
#   --theme <name>       login screen, splash and boot menu in that theme's colors
#   --wallpaper <file>   ... with this picture as the login/boot background
# (System Settings > Login & Boot runs this in a terminal for you.)
#
# Every step is idempotent and uses drop-in files (never edits package-owned
# files). A Snapper snapshot of / is taken first, so `snapper undochange` or
# booting the snapshot from the Limine menu rolls it all back.

set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(dirname "$HERE")
DRY=0
ONLY=""
THEME=""
WALLPAPER=""
while (($#)); do
  case $1 in
    --dry-run) DRY=1 ;;
    --only) ONLY=${2:?--only needs a list}; shift ;;
    --theme) THEME=${2:?--theme needs a name}; shift ;;
    --wallpaper) WALLPAPER=${2:?--wallpaper needs a file}; shift ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    *) echo "apply.sh: unknown option $1" >&2; exit 2 ;;
  esac
  shift
done
want() { [[ -z $ONLY || ,$ONLY, == *,$1,* ]]; }
DONE=()

# Login/boot look: the shipped Everforest assets, or a theme rendered for you
# (as your user, before any sudo) into ~/.local/state/hyprazur/system-assets.
SDDM_SRC="$HERE/sddm/hyprazur"
PLYMOUTH_SRC="$HERE/plymouth/hyprazur"
LIMINE_PNG="$HERE/assets/limine.png"
LIMINE_COLORS=""
if [[ -n $THEME ]]; then
  theme_dir="$HOME/.config/hyprazur/themes/$THEME"
  [[ -d $theme_dir ]] || theme_dir="$REPO/themes/$THEME"
  [[ -f $theme_dir/colors.toml ]] || { echo "apply.sh: no theme named $THEME" >&2; exit 2; }
  stage="$HOME/.local/state/hyprazur/system-assets/$THEME"
  printf '\n\033[1;36m==>\033[0m %s\n' "Rendering the $THEME look for login and boot"
  python3 "$HERE/render-system.py" "$theme_dir" "$stage" ${WALLPAPER:+--wallpaper "$WALLPAPER"}
  SDDM_SRC="$stage/sddm/hyprazur"
  PLYMOUTH_SRC="$stage/plymouth/hyprazur"
  LIMINE_PNG="$stage/limine.png"
  LIMINE_COLORS="$stage/limine-colors.json"
fi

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

# A pure preview needs no snapshot; neither does a run that only renders.
step "Snapshot of / before changes"
# (sched-ext, SDDM, Plymouth and package steps below are all reversible by this snapshot;
#  /boot is FAT and not snapshotted, so the Limine step keeps its own backup.)
run sudo snapper -c root create -d "HyprAzur system/apply.sh" --cleanup-algorithm number

# ---------------------------------------------------------------- Phase 1 --
if want scx; then
step "sched-ext: scx_lavd (Auto mode) via scx_loader"
install_file etc/scx_loader/config.toml /etc/scx_loader/config.toml
if systemctl is-enabled --quiet scx.service 2>/dev/null; then
  # The old scx.service and scx_loader must not run together (CachyOS wiki).
  run sudo systemctl disable --now scx.service
fi
run sudo systemctl enable --now scx_loader.service
DONE+=(scx)
fi

# ---------------------------------------------------------------- Phase 2 --
if want packages; then
step "Packages HyprAzur needs that may still be missing"
mapfile -t pkgs < <(grep -hvE '^\s*(#|$)' "$REPO/packages/core.txt" "$REPO/packages/desktop.txt")
missing=()
for p in "${pkgs[@]}"; do pacman -Q "$p" >/dev/null 2>&1 || missing+=("$p"); done
if (( ${#missing[@]} )); then
  run sudo pacman -S --needed "${missing[@]}"
else
  echo "    all installed"
fi
DONE+=(packages)
fi

ask() {
  # ask "question" -> 0 for yes. Dry runs answer no.
  (( DRY )) && { echo "    (dry run: would ask) $1"; return 1; }
  local reply
  read -r -p "    $1 [y/N] " reply
  [[ $reply == [yY]* ]]
}

if want faillock; then
step "Login lockout: 10 attempts, 2-minute lockout (CachyOS default: 3 attempts, 10 minutes)"
# Same values Omarchy uses. Set in faillock.conf (pacman keeps local edits).
if grep -qE '^\s*deny\s*=\s*10\b' /etc/security/faillock.conf && grep -qE '^\s*unlock_time\s*=\s*120\b' /etc/security/faillock.conf; then
  echo "    already set"
elif ask "Allow 10 password attempts before a 2-minute lockout?"; then
  run sudo sed -i -E 's/^#?\s*deny\s*=.*/deny = 10/; s/^#?\s*unlock_time\s*=.*/unlock_time = 120/' /etc/security/faillock.conf
else
  echo "    skipped"
fi
DONE+=(faillock)
fi

# ---------------------------------------------------------------- Phase 6 --
install_dir() {
  # install_dir <src dir> <dest dir>: replace dest with src; returns 1 if nothing changed.
  # The comparison needs no sudo (theme dirs are world-readable): a dry run must
  # never call sudo, because a sudo without a terminal counts as a failed login.
  local src=$1 dest=$2
  if [[ -d $dest ]] && diff -rq "$src" "$dest" >/dev/null 2>&1; then
    echo "    unchanged $dest"
    return 1
  fi
  if (( DRY )); then
    echo "    would install $src -> $dest"
    return 0
  fi
  sudo rm -rf "$dest"
  sudo cp -r "$src" "$dest"
  echo "    installed $dest"
}

if want sddm; then
step "Login screen: HyprAzur SDDM theme${THEME:+ ($THEME)}"
install_dir "$SDDM_SRC" /usr/share/sddm/themes/hyprazur || true
install_file etc/sddm.conf.d/10-hyprazur.conf /etc/sddm.conf.d/10-hyprazur.conf
DONE+=(sddm)
fi

if want plymouth; then
step "Boot splash: HyprAzur Plymouth theme${THEME:+ ($THEME)}"
changed=0
install_dir "$PLYMOUTH_SRC" /usr/share/plymouth/themes/hyprazur && changed=1
if [[ $(plymouth-set-default-theme 2>/dev/null) == hyprazur ]]; then
  if (( changed )) && ask "Rebuild the initramfs so the new splash shows at the next boot? (limine-mkinitcpio, ~1 min)"; then
    run sudo limine-mkinitcpio
  else
    echo "    already the default splash"
  fi
elif ask "Make it the boot splash? (rebuilds the initramfs with limine-mkinitcpio, ~1 min)"; then
  run sudo plymouth-set-default-theme hyprazur
  run sudo limine-mkinitcpio
else
  echo "    skipped (CachyOS's splash stays). Later: sudo plymouth-set-default-theme hyprazur && sudo limine-mkinitcpio"
fi
DONE+=(plymouth)
fi

if want limine; then
step "Boot menu: Limine colors + wallpaper${THEME:+ ($THEME)}"
limine_themed() { (( ! DRY )) && sudo grep -q '>>> HyprAzur theme >>>' /boot/limine.conf 2>/dev/null; }
if limine_themed && [[ -z $THEME ]] && ! ask "Limine is already themed. Refresh it?"; then
  echo "    unchanged"
elif limine_themed || ask "Theme the Limine boot menu? (edits /boot/limine.conf, backup kept, config re-enrolled)"; then
  backup="/boot/limine.conf.hyprazur-backup"
  run sudo cp /boot/limine.conf "$backup"
  run sudo python3 "$HERE/limine-theme.py" "$LIMINE_PNG" ${LIMINE_COLORS:+"$LIMINE_COLORS"}
  if ! run sudo limine-enroll-config; then
    echo "    !! enrolling failed — restoring the previous limine.conf"
    run sudo cp "$backup" /boot/limine.conf
    run sudo limine-enroll-config
  fi
else
  echo "    skipped"
fi
DONE+=(limine)
fi

# ---------------------------------------------------------------- Phase 7 --
if want gaming; then
step "Gaming (optional): Steam, Proton-CachyOS, Lutris, Heroic, gamescope, MangoHud"
mapfile -t gaming < <(grep -hvE '^\s*(#|$)' "$REPO/packages/gaming.txt")
if pacman -Q "${gaming[@]}" >/dev/null 2>&1; then
  echo "    already installed"
elif ask "Install the CachyOS gaming packages?"; then
  run sudo pacman -S --needed "${gaming[@]}"
else
  echo "    skipped"
fi
DONE+=(gaming)
fi

# What was applied and in which look, for System Settings > Login & Boot (world-readable).
if (( ! DRY )) && (( ${#DONE[@]} )); then
  status=$(cat /var/lib/hyprazur/system.json 2>/dev/null || echo '{}')
  status=$(python3 - "$status" "${THEME:-everforest}" "${DONE[@]}" <<'PY'
import json, sys, time
data = json.loads(sys.argv[1] or "{}")
theme, steps = sys.argv[2], sys.argv[3:]
for step in steps:
    entry = {"applied": time.strftime("%Y-%m-%d %H:%M")}
    if step in ("sddm", "plymouth", "limine"):
        entry["theme"] = theme
    data[step] = entry
print(json.dumps(data, indent=2))
PY
)
  printf '%s\n' "$status" | sudo install -Dm644 /dev/stdin /var/lib/hyprazur/system.json
fi

step "Done"
echo "    Log out and choose \"Hyprland (uwsm-managed)\" in SDDM (it is remembered after that)."
