#!/usr/bin/env bash
# HyprAzur system-level setup. Run as your user; it asks for sudo itself.
#
#   ~/HyprAzur/system/apply.sh            apply everything below
#   ~/HyprAzur/system/apply.sh --dry-run  only print what would change
#   --only scx,sleep,resolved,packages,faillock,sddm,plymouth,limine,gaming,android   just those steps
#   --theme <name>       login screen, splash and boot menu in that theme's colors
#   --wallpaper <file>   ... with this picture as the login/boot background
#   --sleep on|off|auto  allow sleep on an NVIDIA desktop (remembered; auto = off there)
#   --deny <n> --unlock-time <s> --fail-interval <s> --even-deny-root yes|no
#                        password-attempt rules for the faillock step (0 tries = never lock)
# (System Settings > Login & Boot runs this in a terminal for you.)
#
# Every step is idempotent and uses drop-in files (never edits package-owned
# files, except one line in Waydroid's seccomp template: see
# libexec/hyprazur-waydroid-helper). A Snapper snapshot of / is taken first, so `snapper undochange` or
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
step "sched-ext: scx_lavd (Auto mode, follows the power mode) via scx_loader"
scx_changed=0
cmp -s "$HERE/etc/scx_loader/config.toml" /etc/scx_loader/config.toml 2>/dev/null || scx_changed=1
install_file etc/scx_loader/config.toml /etc/scx_loader/config.toml
if systemctl is-enabled --quiet scx.service 2>/dev/null; then
  # The old scx.service and scx_loader must not run together (CachyOS wiki).
  run sudo systemctl disable --now scx.service
fi
run sudo systemctl enable --now scx_loader.service
# A running loader keeps its old config until restarted.
(( scx_changed )) && run sudo systemctl restart scx_loader.service
DONE+=(scx)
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
  sudo rm -rf "$dest"
  sudo cp -r --no-dereference "$src" "$dest"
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

# ---------------------------------------------------------------- Android --
if want android; then
step "Android games (optional): what the Android emulator needs"
mapfile -t android < <(grep -hvE '^\s*(#|$)' "$REPO/packages/android.txt")
missing=()
for p in "${android[@]}"; do pacman -Q "$p" >/dev/null 2>&1 || missing+=("$p"); done
# Google's SDK tools (sdkmanager, avdmanager) need Java; any installed Java will do.
command -v java >/dev/null || missing+=(jre-openjdk-headless)
(( ${#missing[@]} )) && run sudo pacman -S --needed "${missing[@]}"
# The emulator needs hardware virtualization (/dev/kvm, normally the kvm group).
if [[ ! -e /dev/kvm ]]; then
  echo "    /dev/kvm is missing: turn on SVM (AMD) or VT-x (Intel) in the firmware settings"
elif [[ ! -r /dev/kvm || ! -w /dev/kvm ]]; then
  run sudo usermod -aG kvm "$USER"
  echo "    added you to the kvm group: log out and back in before starting Android"
else
  echo "    /dev/kvm usable"
fi

step "Android games: Waydroid (Android in a container; on NVIDIA it renders on the CPU)"
# Copies a repo file with @USER@/@DATA@ filled in, like install_file.
WD_DATA="$HOME/.local/share/waydroid/data"
render_file() {
  local src="$HERE/$1" dest=$2 mode=${3:-644} body
  body=$(sed -e "s|@USER@|$USER|g" -e "s|@DATA@|$WD_DATA|g" "$src")
  if (( DRY )); then echo "    would install $dest (rendered)"; return; fi
  if sudo test -f "$dest" && [[ $(sudo cat "$dest") == "$body" ]]; then
    echo "    unchanged $dest"
    return
  fi
  printf '    $ sudo install -Dm%s <%s rendered> %s\n' "$mode" "$1" "$dest"
  printf '%s\n' "$body" | sudo install -Dm"$mode" /dev/stdin "$dest"
}
# The helper and its pacman hook go in before Waydroid itself, so the hook
# patches the seccomp template as the package lands.
render_file libexec/hyprazur-waydroid-helper /usr/local/libexec/hyprazur-waydroid-helper 755
install_file etc/pacman.d/hooks/hyprazur-waydroid-seccomp.hook /etc/pacman.d/hooks/hyprazur-waydroid-seccomp.hook
install_file etc/systemd/system/hyprazur-waydroid@.service /etc/systemd/system/hyprazur-waydroid@.service
render_file etc/systemd/system/waydroid-container.service.d/10-hyprazur.conf \
  /etc/systemd/system/waydroid-container.service.d/10-hyprazur.conf
render_file etc/polkit-1/rules.d/50-hyprazur-waydroid.rules /etc/polkit-1/rules.d/50-hyprazur-waydroid.rules

# Android's data on a filesystem of its own (an ext4 image), so nothing Android
# does to /data can reach the host's btrfs (waydroid#2438; the seccomp rule is
# the first line of defence, this the second).
WD_IMG=/var/lib/hyprazur/waydroid-data.img
WD_MOUNT=$(systemd-escape --path --suffix=mount "$WD_DATA")
run mkdir -p "$WD_DATA"   # yours, before the mount (systemd would create it as root)
if [[ ! -f $WD_IMG ]]; then
  if [[ -n $(ls -A "$WD_DATA" 2>/dev/null) ]]; then
    echo "    $WD_DATA already has files: move them away first" >&2; exit 1
  fi
  run sudo install -d -m755 /var/lib/hyprazur
  run sudo touch "$WD_IMG"
  run sudo chattr +C "$WD_IMG"   # no copy-on-write for a disk image on btrfs
  run sudo truncate -s 64G "$WD_IMG"
  run sudo mkfs.ext4 -q -L waydroid-data -E "root_owner=$(id -u):$(id -g)" "$WD_IMG"
fi
mount_unit=$(printf '[Unit]\nDescription=Waydroid data on its own filesystem (HyprAzur)\n\n[Mount]\nWhat=%s\nWhere=%s\nType=ext4\nOptions=loop,noatime\n\n[Install]\nWantedBy=local-fs.target\n' "$WD_IMG" "$WD_DATA")
if (( DRY )); then
  echo "    would install /etc/systemd/system/$WD_MOUNT"
elif [[ $(sudo cat "/etc/systemd/system/$WD_MOUNT" 2>/dev/null) != "$mount_unit" ]]; then
  printf '    $ sudo install /etc/systemd/system/%s\n' "$WD_MOUNT"
  printf '%s\n' "$mount_unit" | sudo install -Dm644 /dev/stdin "/etc/systemd/system/$WD_MOUNT"
fi
run sudo systemctl daemon-reload
run sudo systemctl enable --now "$WD_MOUNT"

if ! pacman -Q waydroid >/dev/null 2>&1; then
  # A removed Waydroid (e.g. waydroid-nvidia-bin) leaves its compiled Python behind, which no
  # package owns and pacman refuses to overwrite. Only ever .pyc files: anything else stays.
  if [[ -d /usr/lib/waydroid ]] && ! pacman -Qo /usr/lib/waydroid >/dev/null 2>&1 \
     && [[ -z $(find /usr/lib/waydroid -type f ! -name '*.pyc' -print -quit) ]]; then
    run sudo rm -rf /usr/lib/waydroid
  fi
  run sudo pacman -S --needed waydroid
fi
# waydroid_script (waydroid-extras) installs the ARM translation Azur Lane needs.
command -v waydroid-extras >/dev/null || run yay -S --needed waydroid-script-git
if (( ! DRY )) && systemctl is-active --quiet ufw; then
  # ufw's FORWARD DROP otherwise leaves Android without DNS, DHCP or internet.
  run sudo ufw allow in on waydroid0 to any port 53 proto udp
  run sudo ufw allow in on waydroid0 to any port 53 proto tcp
  run sudo ufw allow in on waydroid0 to any port 67 proto udp
  run sudo ufw route allow in on waydroid0
  run sudo ufw route allow out on waydroid0
fi
# Android 13 without Google apps (Azur Lane EN doesn't need them). On NVIDIA
# Waydroid picks SwiftShader (CPU) rendering by itself.
[[ -f /var/lib/waydroid/waydroid.cfg ]] || run sudo waydroid init -s VANILLA
run sudo /usr/local/libexec/hyprazur-waydroid-helper seccomp
# libndk, not libhoudini: houdini locks up Unity games on AMD CPUs.
if ! grep -q 'native.bridge' /var/lib/waydroid/waydroid.cfg 2>/dev/null; then
  run sudo systemctl stop waydroid-container.service
  run sudo waydroid-extras -a 13 install libndk
fi
run sudo waydroid upgrade -o
run sudo /usr/local/libexec/hyprazur-waydroid-helper seccomp
run sudo systemctl enable waydroid-container.service
run sudo systemctl restart waydroid-container.service
if (( ! DRY )); then
  grep -qF '0x8004587d' /var/lib/waydroid/lxc/waydroid/waydroid.seccomp \
    && echo "    filesystem-shutdown rule: in place" \
    || { echo "    filesystem-shutdown rule MISSING: don't start Waydroid" >&2; exit 1; }
  findmnt -n "$WD_DATA" >/dev/null && echo "    Android data: on its own filesystem" \
    || { echo "    $WD_DATA is not mounted: don't start Waydroid" >&2; exit 1; }
fi
DONE+=(android)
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
