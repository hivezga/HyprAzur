#!/usr/bin/env bash
# HyprAzur system-level setup. Run as your user; it asks for sudo itself.
#
#   ~/HyprAzur/system/apply.sh            apply everything below
#   ~/HyprAzur/system/apply.sh --dry-run  only print what would change
#   --only packages,scx,resolved,powerkey,sleep,faillock,sddm,plymouth,limine,gaming   just those steps
#   --theme <name>       login screen, splash and boot menu in that theme's colors
#   --wallpaper <file>   ... with this picture as the login/boot background
#   --sleep on|off|auto  allow sleep on an NVIDIA desktop (remembered; auto = off there)
#   --deny <n> --unlock-time <s> --fail-interval <s> --even-deny-root yes|no
#                        password-attempt rules for the faillock step (0 tries = never lock)
# (System Settings > Login & Boot runs this in a terminal for you.)
#
# Every step is idempotent and uses drop-in files (never edits package-owned
# files). A Snapper snapshot of / is taken first, so `snapper undochange` or
# booting the snapshot from the Limine menu rolls it all back.

set -euo pipefail

if ((EUID == 0)); then
  # Per-user parts (your groups, settings that name you) would be set up for root instead.
  echo "Run this as your user, without sudo: it asks for sudo itself." >&2
  exit 1
fi

HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(dirname "$HERE")
DRY=0
ONLY=""
THEME=""
WALLPAPER=""
FL_DENY="" FL_UNLOCK="" FL_INTERVAL="" FL_ROOT=""
SLEEP=""
while (($#)); do
  case $1 in
    --dry-run) DRY=1 ;;
    --only) ONLY=${2:?--only needs a list}; shift ;;
    --theme) THEME=${2:?--theme needs a name}; shift ;;
    --wallpaper) WALLPAPER=${2:?--wallpaper needs a file}; shift ;;
    --sleep) SLEEP=${2:?--sleep needs on, off or auto}; shift
      [[ $SLEEP == on || $SLEEP == off || $SLEEP == auto ]] || { echo "apply.sh: --sleep on|off|auto" >&2; exit 2; } ;;
    --deny) FL_DENY=${2:?--deny needs a number}; shift ;;
    --unlock-time) FL_UNLOCK=${2:?--unlock-time needs seconds}; shift ;;
    --fail-interval) FL_INTERVAL=${2:?--fail-interval needs seconds}; shift ;;
    --even-deny-root) FL_ROOT=${2:?--even-deny-root needs yes or no}; shift ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    *) echo "apply.sh: unknown option $1" >&2; exit 2 ;;
  esac
  shift
done
STEPS=(packages scx resolved powerkey sleep faillock sddm plymouth limine gaming)
IFS=, read -ra only_list <<<"$ONLY"
for name in "${only_list[@]}"; do
  [[ " ${STEPS[*]} " == *" $name "* ]] || { echo "apply.sh: no step named '$name' (steps: ${STEPS[*]})" >&2; exit 2; }
done
want() { [[ -z $ONLY || ,$ONLY, == *,$1,* ]]; }
DONE=()

# Login/boot look: the shipped Everforest assets, or a theme rendered for you
# (as your user, before any sudo) into ~/.local/state/hyprazur/system-assets.
# The compiled backend draws the images and edits limine.conf: the one install.sh built in
# this folder, or the one it installed (a download, when Rust isn't there).
CORE="$REPO/core/target/release/hyprazur-core"
[[ -x $CORE ]] || CORE="$HOME/.local/share/hyprazur/core/target/release/hyprazur-core"
[[ -x $CORE ]] || { echo "apply.sh: HyprAzur's backend isn't there yet; run ./install.sh first" >&2; exit 2; }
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
  HYPRAZUR_PATH="$REPO" "$CORE" system render "$theme_dir" "$stage" ${WALLPAPER:+--wallpaper "$WALLPAPER"}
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
if command -v snapper >/dev/null; then
  run sudo snapper -c root create -d "HyprAzur system/apply.sh" --cleanup-algorithm number \
    || echo "    !! no snapshot was made (is there a Snapper config named root?), so these changes have none to roll back to" >&2
else
  echo "    skipped: Snapper isn't installed, so these changes have no snapshot to roll back to"
fi

ask() {
  # ask "question" -> 0 for yes. Dry runs answer no.
  (( DRY )) && { echo "    (dry run: would ask) $1"; return 1; }
  local reply
  read -r -p "    $1 [y/N] " reply
  [[ $reply == [yY]* ]]
}

# First: the steps below configure what these install.
if want packages; then
packages_ok=1
step "Packages HyprAzur needs that may still be missing"
mapfile -t pkgs < <(grep -hvE '^\s*(#|$)' "$REPO/packages/core.txt" "$REPO/packages/desktop.txt")
missing=()
for p in "${pkgs[@]}"; do pacman -Q "$p" >/dev/null 2>&1 || missing+=("$p"); done
if (( ${#missing[@]} )); then
  run sudo pacman -S --needed "${missing[@]}" || { packages_ok=0; echo "    !! the packages weren't installed; the other steps go on. Later: system/apply.sh --only packages" >&2; }
else
  echo "    all installed"
fi
# AUR packages (app2unit launches every app): with the AUR helper CachyOS ships (paru), or yay.
# The helper runs as you and asks for sudo itself.
mapfile -t aur < <(grep -hvE '^\s*(#|$)' "$REPO/packages/aur.txt")
aur_missing=()
for p in "${aur[@]}"; do pacman -Q "$p" >/dev/null 2>&1 || aur_missing+=("$p"); done
helper=$(command -v paru || command -v yay || true)
if (( ! ${#aur_missing[@]} )); then
  echo "    AUR packages: all installed"
elif [[ -z $helper ]]; then
  echo "    !! no AUR helper (paru or yay) to install: ${aur_missing[*]}. Install paru, then run this again." >&2
elif ask "Install from the AUR with $(basename "$helper"): ${aur_missing[*]}?"; then
  run "$helper" -S --needed "${aur_missing[@]}" || { packages_ok=0; echo "    !! the AUR packages weren't installed. Later: system/apply.sh --only packages" >&2; }
else
  echo "    skipped: HyprAzur can't launch apps without app2unit. Later: $(basename "$helper") -S --needed ${aur_missing[*]}"
fi
# install.sh couldn't enable the session services whose packages weren't installed yet.
if (( ! DRY )) && systemctl --user daemon-reload 2>/dev/null; then
  for unit in hyprpolkitagent.service hypridle.service cliphist.service; do
    if systemctl --user cat "$unit" >/dev/null 2>&1 && ! systemctl --user is-enabled -q "$unit" 2>/dev/null; then
      run systemctl --user enable "$unit" || true
    fi
  done
fi
(( packages_ok )) && DONE+=(packages)
fi

# ---------------------------------------------------------------- Phase 1 --
if want scx; then
step "sched-ext: scx_lavd (Auto mode, follows the power mode) via scx_loader"
if ! systemctl cat scx_loader.service >/dev/null 2>&1; then
  echo "    !! skipped: scx_loader isn't installed (the scx-tools package; the packages step installs it)" >&2
else
scx_changed=0
cmp -s "$HERE/etc/scx_loader/config.toml" /etc/scx_loader/config.toml 2>/dev/null || scx_changed=1
install_file etc/scx_loader/config.toml /etc/scx_loader/config.toml
if systemctl is-enabled --quiet scx.service 2>/dev/null; then
  # The old scx.service and scx_loader must not run together (CachyOS wiki).
  run sudo systemctl disable --now scx.service
fi
if run sudo systemctl enable --now scx_loader.service; then
  # A running loader keeps its old config until restarted.
  if (( scx_changed )); then run sudo systemctl restart scx_loader.service || true; fi
  DONE+=(scx)
else
  echo "    !! scx_loader didn't start (journalctl -u scx_loader); the other steps go on" >&2
fi
fi
fi

if want resolved; then
step "Name lookups: LLMNR off (it listens on every network and can be spoofed)"
if systemctl is-active --quiet systemd-resolved.service; then
  resolved_changed=0
  cmp -s "$HERE/etc/systemd/resolved.conf.d/10-hyprazur.conf" /etc/systemd/resolved.conf.d/10-hyprazur.conf 2>/dev/null || resolved_changed=1
  install_file etc/systemd/resolved.conf.d/10-hyprazur.conf /etc/systemd/resolved.conf.d/10-hyprazur.conf
  (( resolved_changed )) && run sudo systemctl restart systemd-resolved.service
else
  echo "    systemd-resolved isn't running: nothing to change"
fi
DONE+=(resolved)
fi

if want powerkey; then
step "Power button: leave it to HyprAzur (System Settings > Power > Power button)"
# logind shuts the computer down at once when it's pressed, before the desktop can ask.
powerkey_changed=0
cmp -s "$HERE/etc/systemd/logind.conf.d/10-hyprazur.conf" /etc/systemd/logind.conf.d/10-hyprazur.conf 2>/dev/null || powerkey_changed=1
install_file etc/systemd/logind.conf.d/10-hyprazur.conf /etc/systemd/logind.conf.d/10-hyprazur.conf
# Reloaded, never restarted: that can end the sessions it looks after.
(( powerkey_changed )) && { run sudo systemctl reload systemd-logind.service || echo "    it takes effect after a restart"; }
DONE+=(powerkey)
fi

if want sleep; then
# Sleep follows the hardware unless you chose (--sleep on|off, remembered in
# ~/.local/state/hyprazur/sleep-choice): off on desktops whose screens run on an
# NVIDIA GPU (resume there was never tested), allowed everywhere else. Laptops keep
# it: closing the lid without sleep drains the battery and heats up a bag.
sleep_conf=/etc/systemd/sleep.conf.d/10-hyprazur-nvidia.conf
choice_file="$HOME/.local/state/hyprazur/sleep-choice"
if [[ -n $SLEEP ]]; then
  if (( ! DRY )); then
    mkdir -p "$(dirname "$choice_file")"
    if [[ $SLEEP == auto ]]; then rm -f "$choice_file"; else echo "$SLEEP" >"$choice_file"; fi
  fi
else
  SLEEP=$(cat "$choice_file" 2>/dev/null || echo auto)
fi
nvidia=0 laptop=0
for d in /sys/bus/pci/devices/*; do
  [[ $(cat "$d/class" 2>/dev/null) == 0x03* ]] || continue
  # Only the GPU the screens start on counts: a second, compute-only NVIDIA card doesn't.
  if [[ $(cat "$d/vendor" 2>/dev/null) == 0x10de ]] && [[ ! -f $d/boot_vga || $(cat "$d/boot_vga") == 1 ]]; then
    nvidia=1
  fi
done
compgen -G "/sys/class/power_supply/BAT*" >/dev/null && laptop=1
off=0
case $SLEEP in
  off) off=1; why="your choice" ;;
  on) why="your choice" ;;
  *) (( nvidia && ! laptop )) && off=1
     why=$( (( nvidia && ! laptop )) && echo "NVIDIA GPU on a desktop" || { (( nvidia )) && echo "NVIDIA laptop" || echo "no NVIDIA GPU"; }) ;;
esac
if (( off )); then
  step "Sleep: off ($why; allow it with: apply.sh --only sleep --sleep on)"
  install_file etc/systemd/sleep.conf.d/10-hyprazur-nvidia.conf "$sleep_conf"
else
  step "Sleep: allowed ($why)"
  if [[ -f $sleep_conf ]]; then
    run sudo rm -f "$sleep_conf"
  else
    echo "    nothing to change"
  fi
  if (( nvidia )) && [[ $(grep -s PreserveVideoMemoryAllocations /proc/driver/nvidia/params | awk '{print $2}') != 1 ]]; then
    echo "    Note: the NVIDIA driver isn't preserving video memory across sleep"
    echo "    (NVreg_PreserveVideoMemoryAllocations=1); the screen may come back corrupted."
  fi
fi
DONE+=(sleep)
fi

# ---------------------------------------------------------------- Phase 2 --
if want faillock; then
# Without options: Omarchy's values (10 attempts, 2-minute lockout). System Settings >
# Login & Boot passes its own. Set in faillock.conf (pacman keeps local edits, .pacnew otherwise).
deny=${FL_DENY:-10} unlock=${FL_UNLOCK:-120}
for v in "$deny" "$unlock" ${FL_INTERVAL:+"$FL_INTERVAL"}; do
  [[ $v =~ ^[0-9]+$ ]] || { echo "apply.sh: not a number: $v" >&2; exit 2; }
done
[[ -z $FL_ROOT || $FL_ROOT == yes || $FL_ROOT == no ]] || { echo "apply.sh: --even-deny-root takes yes or no" >&2; exit 2; }
(( unlock >= 30 )) || { echo "apply.sh: a lockout shorter than 30 s isn't useful; unlock time must be >= 30" >&2; exit 2; }
summary=$( ((deny == 0)) && echo "never lock the account" || echo "$deny attempts, then a $((unlock / 60))m$((unlock % 60))s lockout")
[[ -n $FL_INTERVAL ]] && summary+=", failures counted over $((FL_INTERVAL / 60)) min"
[[ -n $FL_ROOT ]] && summary+=", root $([[ $FL_ROOT == yes ]] && echo "included" || echo "not included")"
step "Password attempts: $summary (CachyOS default: 3 attempts, 10 minutes)"
conf=/etc/security/faillock.conf
current() { grep -E "^\s*$1\s*=" "$conf" 2>/dev/null | tail -1 | sed -E 's/.*=\s*//'; }
has_root() { grep -qE '^\s*even_deny_root\b' "$conf" 2>/dev/null && echo yes || echo no; }
if [[ $(current deny) == "$deny" && $(current unlock_time) == "$unlock" ]] \
   && [[ -z $FL_INTERVAL || $(current fail_interval) == "$FL_INTERVAL" ]] \
   && [[ -z $FL_ROOT || $(has_root) == "$FL_ROOT" ]]; then
  echo "    already set"
elif ask "Change the password-attempt rules ($summary)?"; then
  set_key() {
    # set_key <name> <value>: uncomment/replace the line, or append it.
    if grep -qE "^#?\s*$1\s*=" "$conf"; then
      run sudo sed -i -E "s/^#?\s*$1\s*=.*/$1 = $2/" "$conf"
    else
      printf '    $ echo "%s = %s" >> %s\n' "$1" "$2" "$conf"
      (( DRY )) || echo "$1 = $2" | sudo tee -a "$conf" >/dev/null
    fi
  }
  set_key deny "$deny"
  set_key unlock_time "$unlock"
  [[ -n $FL_INTERVAL ]] && set_key fail_interval "$FL_INTERVAL"
  if [[ $FL_ROOT == yes ]]; then
    if grep -qE '^#\s*even_deny_root\b' "$conf"; then run sudo sed -i -E 's/^#\s*even_deny_root\b.*/even_deny_root/' "$conf"
    elif ! grep -qE '^\s*even_deny_root\b' "$conf"; then (( DRY )) || echo "even_deny_root" | sudo tee -a "$conf" >/dev/null; fi
  elif [[ $FL_ROOT == no ]]; then
    run sudo sed -i -E 's/^\s*even_deny_root\b.*/# even_deny_root/' "$conf"
  fi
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
  # Rendered in your home as your user: copy plain files only, never symlinks (a link
  # in a root-owned theme directory could point anywhere).
  if [[ -n $(find "$src" -type l -print -quit) ]]; then
    echo "    refusing $src: it contains symbolic links" >&2
    return 1
  fi
  # Copy next to the old theme, then swap: a failed copy leaves the old one in place
  # (SDDM silently falls back to its own theme when ours is missing).
  local next
  next="$(dirname "$dest")/.$(basename "$dest").new"
  sudo rm -rf "$next"
  sudo cp -r --no-dereference "$src" "$next" || { sudo rm -rf "$next"; echo "    !! couldn't copy $src" >&2; return 1; }
  if [[ -d $dest ]]; then
    sudo mv --exchange "$next" "$dest" 2>/dev/null || { sudo rm -rf "$dest"; sudo mv "$next" "$dest"; }
    sudo rm -rf "$next"
  else
    sudo mv "$next" "$dest"
  fi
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
if ! command -v plymouth-set-default-theme >/dev/null || ! command -v limine-mkinitcpio >/dev/null; then
  echo "    skipped: it needs Plymouth and limine-mkinitcpio, which CachyOS sets up with Limine"
else
changed=0
install_dir "$PLYMOUTH_SRC" /usr/share/plymouth/themes/hyprazur && changed=1
if [[ $(plymouth-set-default-theme 2>/dev/null) == hyprazur ]]; then
  if (( ! changed )); then
    echo "    already the default splash"
  elif ask "Rebuild the initramfs so the new splash shows at the next boot? (limine-mkinitcpio, ~1 min)"; then
    run sudo limine-mkinitcpio
  else
    echo "    not rebuilt: the new splash shows after the next initramfs rebuild (sudo limine-mkinitcpio)"
  fi
elif ask "Make it the boot splash? (rebuilds the initramfs with limine-mkinitcpio, ~1 min)"; then
  run sudo plymouth-set-default-theme hyprazur
  run sudo limine-mkinitcpio
else
  echo "    skipped (CachyOS's splash stays). Later: sudo plymouth-set-default-theme hyprazur && sudo limine-mkinitcpio"
fi
DONE+=(plymouth)
fi
fi

if want limine; then
step "Boot menu: Limine colors + wallpaper${THEME:+ ($THEME)}"
if ! command -v limine-enroll-config >/dev/null || { (( ! DRY )) && ! sudo test -f /boot/limine.conf; }; then
  echo "    skipped: this computer doesn't start with Limine as CachyOS sets it up"
else
limine_themed() { (( ! DRY )) && sudo grep -q '>>> HyprAzur theme >>>' /boot/limine.conf 2>/dev/null; }
if limine_themed && [[ -z $THEME ]] && ! ask "Limine is already themed. Refresh it?"; then
  echo "    unchanged"
elif limine_themed || ask "Theme the Limine boot menu? (edits /boot/limine.conf, backup kept, config re-enrolled)"; then
  backup="/boot/limine.conf.hyprazur-backup"   # the config right before this run
  original="/boot/limine.conf.hyprazur-original" # CachyOS's, before HyprAzur ever themed it
  if ! limine_themed && ! sudo test -e "$original"; then
    run sudo cp /boot/limine.conf "$original"
  fi
  run sudo cp /boot/limine.conf "$backup"
  # The backend runs as you on a copy (it lives in folders you can write to, so it never runs as
  # root); only the finished files are installed with sudo, the config in one rename.
  stage=$(mktemp -d)
  themed=0
  # shellcheck disable=SC2024 # the copy of limine.conf is meant to be yours
  if (( DRY )); then
    run "$CORE" system limine-theme "$LIMINE_PNG" ${LIMINE_COLORS:+"$LIMINE_COLORS"}
    themed=1
  elif sudo cat /boot/limine.conf >"$stage/limine.conf" \
    && HYPRAZUR_BOOT="$stage" "$CORE" system limine-theme "$LIMINE_PNG" ${LIMINE_COLORS:+"$LIMINE_COLORS"} \
    && run sudo install -m644 "$stage/hyprazur-limine.png" /boot/hyprazur-limine.png \
    && run sudo install -m"$(sudo stat -c %a /boot/limine.conf)" "$stage/limine.conf" /boot/limine.conf.hyprazur-new \
    && run sudo mv /boot/limine.conf.hyprazur-new /boot/limine.conf; then
    themed=1
  fi
  rm -rf "$stage"
  if (( ! themed )); then
    echo "    !! theming failed — restoring the previous limine.conf"
    run sudo rm -f /boot/limine.conf.hyprazur-new
    run sudo cp "$backup" /boot/limine.conf
  elif ! run sudo limine-enroll-config; then
    echo "    !! enrolling failed — restoring the previous limine.conf"
    run sudo cp "$backup" /boot/limine.conf
    run sudo limine-enroll-config
  fi
else
  echo "    skipped"
fi
DONE+=(limine)
fi
fi

# ---------------------------------------------------------------- Phase 7 --
if want gaming; then
step "Gaming (optional): Steam, Proton-CachyOS, Lutris, Heroic, gamescope, MangoHud"
mapfile -t gaming < <(grep -hvE '^\s*(#|$)' "$REPO/packages/gaming.txt")
if pacman -Q "${gaming[@]}" >/dev/null 2>&1; then
  echo "    already installed"
  DONE+=(gaming)
elif ask "Install the CachyOS gaming packages?"; then
  if run sudo pacman -S --needed "${gaming[@]}"; then
    DONE+=(gaming)
  else
    echo "    !! the gaming packages weren't installed. Later: system/apply.sh --only gaming" >&2
  fi
else
  echo "    skipped"
fi
fi

# What was applied and in which look, for System Settings > Login & Boot (world-readable).
if (( ! DRY )) && (( ${#DONE[@]} )); then
  status=$(cat /var/lib/hyprazur/system.json 2>/dev/null || echo '{}')
  status=$("$CORE" system status "$status" "${THEME:-everforest}" "${DONE[@]}")
  printf '%s\n' "$status" | sudo install -Dm644 /dev/stdin /var/lib/hyprazur/system.json
fi

step "Done"
echo "    Log out and choose \"Hyprland (uwsm-managed)\" in SDDM (it is remembered after that)."
