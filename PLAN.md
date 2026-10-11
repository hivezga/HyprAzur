# HyprAzur — Project Plan

> CachyOS's speed + Hyprland's looks + Omarchy's ease of use.
> Status: **all phases built 2026-10-05** — see "Build status" at the end. Remaining steps need you: `system/apply.sh` (sudo) and logging into the uwsm session.
> References: `docs/` (local mirrors of the Hyprland, CachyOS, Omarchy and Quickshell docs; see `docs/README.md`).

## 1. Starting point (surveyed 2026-10-05)

| Area | Current state | Note |
|---|---|---|
| Hardware | Ryzen 7 5800X3D, RTX 4070 Ti, 32 GB | Zen 3 → stay on **x86-64-v3** repos (no AVX-512) |
| Kernel / GPU | `linux-cachyos` + `-lts`, both with `-nvidia-open`, driver 615.71; `nvidia_drm modeset=Y fbdev=Y` | Already correct. Do **not** re-add the `kms` mkinitcpio hook |
| Boot / FS | Limine, btrfs, Snapper + snap-pac + `limine-snapper-sync`, Plymouth | ⚠ Snapper covers **`/` only**. `@home` has no snapshots, so our dotfiles need their own undo (D8) |
| Suspend | `nvidia-suspend/resume/hibernate` services disabled; the driver uses kernel suspend notifiers, `PreserveVideoMemoryAllocations=1`, `TemporaryFilePath=/var/tmp` | Ready for sleep but untested: off on NVIDIA desktops until you allow it (`apply.sh --sleep on`) |
| Session | SDDM → Hyprland **0.56.2**, stock `~/.config/hypr/hyprland.lua`; SDDM PAM already unlocks gnome-keyring | |
| Monitors | DP-1 Xiaomi 3440×1440 **running at 60 Hz (supports 180)**; DP-3 LG 2560×1440 @165 | VRR is off on both. Quick win |
| Services | ananicy-cpp ✔, power-profiles-daemon ✔, NetworkManager ✔, bluetooth ✔, scx_loader ✘ (installed, disabled) | |
| Shell / term | fish (cachyos-fish-config + fish-pure-prompt), kitty; yay; Brave browser | |
| Installed for us | uwsm, quickshell 0.3.1, hypr* tools, nautilus, cliphist, grim/slurp/satty, gpu-screen-recorder, starship, Bibata, Papirus, adw-gtk-theme, app2unit, hyprqt6engine | `hyprshutdown` and `xdg-terminal-exec` still to install (added to `install-deps.sh`) |

## 2. What we take from each world

**CachyOS (keep it intact; build on top):** the kernel (BORE, LTO/AutoFDO), v3 repos, cachyos-settings (sysctl/udev/zram), ananicy-cpp, snapper/limine integration, `game-performance`, sched-ext via `scx_loader`, proton-cachyos-native.
- Override settings in `/etc/...`. Never edit `/usr/lib/...`.
- Never replace `pacman.conf`. Never install gamemode, because it conflicts with ananicy-cpp.

**Hyprland 0.56:**
- Lua config split into modules (`require`).
- Spring animations, blur on the bar and launcher layers (`ignore_alpha`), shadows/glow, special-workspace scratchpad, groups.
- `direct_scanout = 2` for games, per-monitor VRR, tearing rules for competitive games.
- Hypr ecosystem tools (hyprlock/idle/paper/sunset/picker/polkitagent/qt6engine), which still use `.conf`.

**Omarchy 4.0 (borrow ideas and assets, not its installer):**
- **Layered config.** Defaults we own live in `~/.local/share/hyprazur/default/`. Thin user stubs in `~/.config/` load the defaults and then the user's overrides. Updates never clobber user edits.
- **Keybinding grammar:**
  - SUPER = windows; SUPER+SHIFT = apps; SUPER+CTRL = panels/menus; SUPER+ALT = variants.
  - Every bind gets a description, which feeds a **SUPER+K cheatsheet**.
- **Theme engine:**
  - Each theme has a `colors.toml` palette plus backgrounds.
  - `*.tpl` templates are rendered into the configs of non-shell apps; the shell reads the palette directly.
  - The theme is applied live.
  - We port all 22 Omarchy palettes (MIT licensed; check each background's provenance before redistributing).
- **One menu for everything** (SUPER+SPACE): apps, theme, background, power, toggles, install/remove, update.
- **Safe update command:** snapshot, then update, then run migrations.
- Universal clipboard (SUPER+C/V), drop-down scratch terminal, screenshot/record/OCR/color-picker binds.

**Omarchy pieces we explicitly do *not* take:**
- its pacman repos and update-guard hook
- `linux-omarchy`
- its limine/snapper/mkinitcpio/plymouth drop-ins
- its bash-only shell setup
- the 482-script `bin/` as a whole

## 3. Architecture

```
HyprAzur/                      project source of truth (no GitHub until the rice is ready; local history per D8)
├── docs/                      reference mirrors (read-only)
├── packages/                  package lists: core.txt, desktop.txt, gaming.txt, optional.txt (replaces install-deps.sh)
├── default/                   HyprAzur-owned defaults → ~/.local/share/hyprazur/default
│   ├── hypr/                  bootstrap.lua (package.path), looknfeel.lua, bindings/*.lua, windows.lua, apps/*.lua, autostart.lua
│   ├── uwsm/                  env, env-hyprland (toolkit, cursor, NVIDIA vars)
│   ├── themed/                *.tpl templates for non-shell apps (hyprland borders, kitty, hyprlock, gtk.css, hyprqt6engine, btop, starship, fish)
│   ├── systemd/user/          hyprazur-shell.service (only unit we write; the others ship with their packages)
│   └── <app>/                 base configs for each component
├── config/                    thin user stubs → ~/.config (copied once, never overwritten)
├── shell/                     HyprAzur Shell: our Quickshell (QML) desktop → ~/.local/share/hyprazur/shell
│   ├── shell.qml              entry point (`quickshell -p …/shell`)
│   ├── Commons/               Theme singleton (from colors.toml), Config singleton (shell.json), shared widgets
│   ├── services/              wrappers around native Quickshell services (Pipewire, Networking, Bluetooth, Notifications, Mpris, Tray, Hyprland IPC)
│   └── modules/               bar, launcher, menu, notifications, osd, lock, idle, panels, clipboard, wallpaper, polkit, cheatsheet
├── themes/<name>/             colors.toml, backgrounds/, optional per-app overrides
├── bin/hyprazur               a single CLI with subcommands (theme, bg, menu, update, toggle, keys) — not 482 scripts
├── system/                    /etc drop-ins (applied with sudo via a reviewed script): scx_loader, sddm, udev
├── migrations/                numbered, idempotent upgrade steps
└── install.sh                 idempotent bootstrap: snapshot → packages → links → services
```

Principles:
- **Idempotent.** Re-running `install.sh` is always safe.
- **Two safety nets.** Snapper snapshots `/` before system-level steps. D8 covers `~` (dotfiles), which Snapper doesn't.
- **Reversible.** Back up the existing `~/.config/hypr`, `kitty`, `fish` etc. the first time; document how to roll back.
- **No surprises in /etc.** System changes are drop-ins, never edits to package-owned files. Everything that needs sudo goes in one reviewed script for you to run.
- **Never break the running session.** Validate before applying (see Testing).

### Testing workflow
- **Hyprland config:** `Hyprland --verify-config -c <file>` before every reload. Hyprland's emergency binds (SUPER+Q terminal, SUPER+M exit) are the last resort.
- **Shell:** develop by running `quickshell -p ~/HyprAzur/shell` next to the session (hot reload), and lint with `qmllint`. It only becomes the systemd-managed shell once a milestone works.
- **Scripts and Lua:** `shellcheck` for scripts, `lua-language-server --check` for Lua (stubs in `/usr/share/hypr/stubs/`).
- **Session-level changes** (uwsm, SDDM): keep the plain `Hyprland` SDDM entry and a TTY login as fallbacks.

## 4. Phased roadmap

Each phase ends with a checkpoint: Snapper snapshot (`/`) + D8 checkpoint (`~`) + a manual test pass.

**Phase 0: Foundations**
- Repo skeleton, `packages/*.txt` (absorbing `install-deps.sh`), D8 safety net, and a backup of the current dotfiles.
- **Theme format first:** define the `colors.toml` schema and ship **Everforest**, so everything after this is themed from day one.
- `install.sh --dev`: symlink HyprAzur and the user config stubs to the repo for live editing (D8).

**Phase 1: System baseline (CachyOS layer)**
- Monitors: DP-1 → 3440×1440@180, DP-3 → 2560×1440@165, layout per D9.
- VRR: try `misc.vrr = 3` (fullscreen + game/video content type); fall back to `2` if Proton games don't report content type. Watch for flicker on NVIDIA.
- sched-ext:
  - Set `scx_loader` to a default scheduler (e.g. `scx_lavd`, Auto mode) and enable it.
  - **A/B test against plain BORE:** compare a MangoHud frametime log in the same game scene, plus desktop responsiveness during a big compile. Keep the winner.
- Suspend/resume test (with the 615 driver, the disabled `nvidia-suspend` services may no longer be needed). Enable them only if resume breaks.

**Phase 2: Session and Hyprland core**
- **uwsm-managed Hyprland session**:
  - The `hyprland` package already ships the `hyprland-uwsm.desktop` session ("Hyprland (uwsm-managed)", `uwsm start -e -D Hyprland hyprland.desktop`). Make it SDDM's default; keep plain `hyprland.desktop` as a fallback entry.
  - Environment variables go in `~/.config/uwsm/env`, not in `hyprland.lua`:
    - toolkit: `QT_QPA_PLATFORMTHEME=hyprqt6engine`, GTK
    - cursor: Bibata
    - NVIDIA: `LIBVA_DRIVER_NAME=nvidia`, `__GLX_VENDOR_LIBRARY_NAME=nvidia`, `NVD_BACKEND=direct`, shader-cache size
  - `HYPR*`/`AQ_*` variables go in `~/.config/uwsm/env-hyprland`.
  - Launch apps with `app2unit` (fast `uwsm app --`), so each app runs as its own systemd scope.
  - Enable the user units that ship with their packages: `hyprpolkitagent`, `hyprsunset`, `hyprpaper`, `hypridle`, `cliphist` (gnome-keyring is socket-activated and unlocked by SDDM). Crashes restart automatically; logs are in `journalctl --user`.
  - Log out with `uwsm stop`; `hyprshutdown` if SDDM shows a black screen after logout on NVIDIA.
- Modular Lua config with the Omarchy-style layering and bind helper (`bind(key, desc, action)`); `bootstrap.lua` sets `package.path` to the layered dirs.
- Look and feel (Everforest from Phase 0): gaps, rounding, borders, springs, blur, shadows.
- Window rules (float dialogs, PiP, Steam, file pickers, etc.).
- Input: keyboard layout, repeat rate, mouse acceleration.
- Desktop plumbing:
  - default apps in `mimeapps.list`: Nautilus, imv, mpv, Brave; kitty via `xdg-terminal-exec`
  - `xdg-desktop-portal` config (Hyprland portal for screen sharing, GTK portal for file pickers)
  - GTK: adw-gtk3 + dark mode via gsettings
  - icons: Papirus
- Interim launcher: wofi (already installed) until S2.

**Phase 3: HyprAzur Shell (Quickshell / QML)**

Decided in D1: we build our own unified shell, like Omarchy 4.0. Omarchy's shell (`docs/omarchy-source/shell/`, ~40k lines of QML across 119 files, MIT licensed) is our reference. We don't copy it, because it calls ~100 `omarchy-*` scripts.

**Design rule:** use Quickshell's native services (`Services.Pipewire`, `Networking`, `Bluetooth`, `Services.Notifications`, `Services.Polkit`, `Services.Pam`, `Mpris`, `SystemTray`, `Quickshell.Hyprland`) instead of shelling out. That keeps the shell self-contained and fast.

The shell is built in milestones, and each one must be usable on its own. All these modules exist in the installed 0.3.1 (verified against `docs/quickshell-source` @ v0.3.1).

| M | Module | Replaces | Notes |
|---|---|---|---|
| S0 | Skeleton | — | `shell.qml`, Theme singleton fed by `colors.toml`, Config singleton, hot reload, IPC (`qs ipc call …`) for keybinds, `hyprazur-shell.service` |
| S1 | Bar + notification server | waybar, mako | Per-monitor bar: Hyprland workspaces, active window, clock/calendar, tray, audio, network, bluetooth, media, CPU/GPU/temp, power profile. Layer blur via `hl.layer_rule`. **A minimal notification server with popups comes in this milestone, because apps can hang when no notification daemon is running** |
| S2 | Launcher + menu | wofi, walker | App search (desktop entries), the HyprAzur menu tree (system, theme, background, power, toggles), run commands |
| S3 | Notification center + OSD | swaync, swayosd | History center, do-not-disturb; volume/brightness (ddcutil)/caps OSD |
| S4 | Lock + idle | hyprlock, hypridle | `WlSessionLock` + PAM auth; `IdleMonitor` timeouts; idle-inhibit toggle. **Until S4 is solid we run hyprlock + hypridle, so the screen is never left unlocked by a buggy shell lock.** Opt in: `touch ~/.local/state/hyprazur/shell-lock` (preview first: `hyprazur lock --preview`) |
| S5 | Panels | pavucontrol, blueman, nm-applet | Audio (devices, per-app volume), Bluetooth, Wi-Fi/network, power, display |
| S6 | Extras | cliphist UI, emoji picker, wallpaper | Clipboard history, emoji picker, wallpaper picker + `Background` layer (retires hyprpaper), polkit agent (or keep hyprpolkitagent), SUPER+K cheatsheet |

Kept outside the shell (proven tools):

| Role | Pick |
|---|---|
| Wallpaper rendering | `hyprpaper` until S6 |
| Night light | hyprsunset |
| Screenshots | grim + slurp + satty |
| Recording | gpu-screen-recorder |
| Clipboard backend | wl-clipboard + cliphist |
| OCR | tesseract |
| Fonts | JetBrains Mono Nerd |
| Cursor | Bibata Modern (XCursor) |
| Icons | Papirus (folder colors follow the theme) |
| GTK / Qt theming | adw-gtk3 + generated `gtk.css`; hyprqt6engine |
| File manager | **Nautilus** (+ sushi previews, file-roller, gvfs) |

**Phase 4: Theme engine**
- `hyprazur theme set <name>` renders the `default/themed/*.tpl` templates. It then reloads Hyprland, the terminal, the lock screen and GTK/Qt, and pushes the palette to the shell over IPC, so no restart is needed.
- Port the other 21 Omarchy palettes as switchable themes (Everforest already exists from Phase 0); a signature "Azur" theme can come later.
- Background cycling.

**Phase 5: Ease of use**
- A `hyprazur` menu (system, theme, background, power, toggles, package install/remove through yay, update).
- SUPER+K cheatsheet, a first-run welcome, and `hyprazur update` (snapshot → `pacman -Syu` → yay → migrations).
- fish integration: our own `conf.d` file switches the prompt from fish-pure-prompt to starship (CachyOS's files stay untouched), plus aliases and eza/zoxide/fzf/bat.

**Phase 6: Polish**
- Themed SDDM greeter (QML), Plymouth theme, Limine menu theme (wallpaper and colors in limine.conf only), GTK/Qt app consistency.

**Phase 7: Gaming (optional)**
- `cachyos-gaming-meta`, Steam launch options with `game-performance`, tearing rules, `direct_scanout = 2`, gamescope, MangoHud themed.

## 5. Decisions

| # | Decision | Status |
|---|---|---|
| D1 | Desktop shell | ✅ **Our own Quickshell shell** (HyprAzur Shell), Omarchy 4.0 style |
| D2 | Session manager | ✅ **uwsm-managed Hyprland** (`hyprland-uwsm.desktop` via SDDM) |
| D3 | Terminal | ✅ **kitty** |
| D4 | Login shell | ✅ **fish** (CachyOS default) + starship |
| D5 | File manager | ✅ **Nautilus** |
| D6 | Deploy method | ✅ Copy `default/` + one-time user stubs (Omarchy model); symlinks to the repo during development |
| D7 | Default theme | ✅ **Everforest** (all Omarchy palettes switchable) |
| D8 | Undo history for `~` (Snapper doesn't cover it) | ✅ **Local-only git** in this repo (dev install symlinks configs here), no GitHub until the rice is ready |
| D9 | Monitor layout | ✅ **DP-1 main** (3440×1440@180, workspaces 1–5), **DP-3 right** (2560×1440@165, workspaces 6–10) |
| D10 | Android games (Waydroid; the emulator as fallback) | ✅ Opt-in. Each game is a profile in `~/.config/hyprazur/android/<id>.json` with optional companions (bots) that run only while it does. `hyprazur-android.target` holds the `lib/android.py` watchdog, which starts Android, opens the game, restarts Android when it hangs (SurfaceFlinger dump times out, System UI not responding), crashes or loses internet, rate-limited, and restarts the game when its own "not responding" dialog stays up; closing Android's window stops everything. The watchdog is the only restarter: no `Restart=` on Android's unit (a crash while the watchdog stopped the emulator had systemd and the watchdog each start one, and both quit). With companions it starts them first and opens the game only if they haven't within 45 s (opened under ALAS, the game sat on a loading screen ALAS didn't know and ALAS stopped for good). **Backend `android.backend`, default Waydroid** (2026-10-11): on NVIDIA its only GPU path (waydroid-nvidia, Venus) hung SurfaceFlinger on about half of boots (2026-10-07), and the emulator's GPU paths failed too: its default host path (GLES to OpenGL, GLX under XWayland) segfaulted inside NVIDIA's driver every 2–4 minutes; through Vulkan only (`-feature GuestAngle,VulkanNativeSwapchain`) it leaked a VkFence per frame (an open `/dev/nvidia0`, ~58/s, until the game exits; hence `LimitNOFILE` and a game restart past 200k) and Android froze mid-battle twice in a day. So Waydroid draws on the CPU (SwiftShader, Waydroid's own choice on NVIDIA). `system/apply.sh --only android` installs it (Android 13 VANILLA, libndk for ARM games; libhoudini locks up Unity on AMD), the ufw rules and a root helper with fixed verbs (polkit lets the user start them and restart the container). **Waydroid can stop the host's filesystem** (waydroid#2438): Android's init sends `FS_IOC_SHUTDOWN` to `/data`, a bind mount of a host filesystem, and btrfs honours it since 7.1. Two layers: a seccomp rule making that ioctl a no-op (template + live profile, re-added by a pacman hook and before every container start) and Android's data on its own ext4 image (`/var/lib/hyprazur/waydroid-data.img`); Waydroid refuses to start without both. adb is let in by putting the user's key in Android's list (Waydroid's adb asks on screen); the screen size comes from `persist.waydroid.width/height`, suspend is off (a freeze drops Android's network). The emulator (SDK and AVD in the user's home, cold boot every time, `-crash-report-mode never`) stays as `android.backend = emulator`. No root at runtime beyond those fixed verbs |

## 6. Risks & guardrails
- **NVIDIA + Wayland:**
  - Keep `cursor.use_cpu_buffer` and `nvidia_anti_flicker` at their defaults.
  - Hyprland's Lua config reloads with a fresh Lua state: anything that must survive a reload (performance
    mode, the shell lock) lives in files, and generated files are checked with `--verify-config` first.
  - After every Qt minor upgrade, Quickshell and AUR Qt plugins need a rebuild (`hyprazur update` checks).
  - Test VRR per monitor.
  - Test suspend/resume.
  - Use hyprshutdown if SDDM shows a black screen after logout.
  - An update that replaces the NVIDIA driver breaks every new GPU program until a reboot (`NVRM: API
    mismatch`; 2026-10-11 it crashed hyprshutdown after it had closed the shell, so Restart stranded the
    session). So: the SDDM greeter renders in software (`GreeterEnvironment`, pre-blurred background, no
    effects in Main.qml); `power` leaves directly when hyprshutdown crashes or can't start, and brings the
    shell back if it's cancelled; `hyprazur-update-check.path` watches pacman's database and, whatever
    ran the update, says when a restart is needed and test-loads the login theme after a new SDDM/Qt
    (SDDM silently falls back to its plain theme when ours fails).
- **Broken config lockout:** validate with `--verify-config` first. Hyprland adds emergency binds on config errors (SUPER+Q terminal, SUPER+M exit). Keep a TTY login, the plain-Hyprland SDDM entry and the Limine snapshot boot as fallbacks.
- **Snapper rollbacks don't span kernel updates and don't cover `~`.** Snapshot right before each phase, not days earlier; D8 covers `~`.
- **Omarchy is alpha (4.0.0.alpha).** Pin the mirror commit we borrow from; re-diff when updating `docs/`.
- **Quickshell shell is the biggest workload.**
  - Mitigations: build in milestones; keep proven fallbacks (hyprlock/hypridle, hyprpaper, wofi) until each module replaces them; never let the lock screen depend on unfinished code.
  - The docs are pinned to the installed version: `docs/quickshell-source` is checked out at `v0.3.1`, and `update-docs.sh` keeps it matched to the installed package. Re-check the API whenever the quickshell package updates.
- **AUR packages** (app2unit, hyprqt6engine, bibata-cursor-theme): review PKGBUILD diffs on update; prefer repo packages when they exist.

## 7. Build status (2026-10-05)

| Phase | State | Verified how |
|---|---|---|
| 0 Foundations | ✅ | repo, packages, local git, backups in `~/.local/state/hyprazur/backups/` |
| 1 System baseline | ✅ monitors (180/165 Hz, VRR mode 3) live · ✅ scx_lavd via scx_loader · ✅ sleep off on NVIDIA desktops (`apply.sh` step `sleep`; not tested, by choice) | `hyprctl monitors`, `systemctl is-active scx_loader` |
| 2 Session & Hyprland | ✅ live in the current session · ⏳ uwsm session needs a re-login | `Hyprland --verify-config`, `hyprctl configerrors` |
| 3 Shell S0–S6 | ✅ bar, notifications, launcher/menu/pickers, panels, OSD, cheatsheet, wallpaper · ✅ lock preview · ⏳ lock authentication (opt-in) | screenshots of every surface, `journalctl --user -u hyprazur-shell` |
| 4 Theme engine | ✅ 22 themes; Hyprland, kitty, GTK/libadwaita, Qt, btop, fish, starship, hyprlock, MangoHud, shell | live switch to Tokyo Night and back (0.15 s) |
| 5 Ease of use | ✅ menu, cheatsheet, `hyprazur update`/`migrate`, first-run welcome, fish integration | |
| 6 Polish | ✅ SDDM theme (previewed in test mode) · ⏳ Plymouth + Limine themes applied by `system/apply.sh` (asks) | |
| 7 Gaming | ✅ tearing for competitive titles, direct scanout, MangoHud theme · ⏳ packages via `system/apply.sh` (asks) | |

| 8 System Settings | ✅ P1–P5: engine (`lib/settings.py`, schema, rollback on Hyprland errors), floating window with search, 22 pages, shortcut editor, display confirm/revert, login/boot theming via `apply.sh --theme` · ⏳ display import and the key recorder need a hands-on test | `python3 -m unittest discover -s lib/tests`, offscreen renders of every page, live `hyprctl getoption`/`configerrors` checks |
| 9 Tune-up (P6–P9) | ✅ help tooltips everywhere, honest Power page (boost/EPP readout, scheduler guide, lavd --autopower), package lists, faillock editor · ✅ Bar 2.0 (any edge, module layout editor, working themed tray, weather/privacy/recording/updates/keyboard modules) · ✅ App Rules, game library, Sound 2.0 (rename/hide/balance/profiles/cards off/boost/EQ) · ✅ Your Account (picture, name, password; lock + login screen) · ⏳ SDDM avatar and faillock rules need `apply.sh` | offscreen renders of every new page, live bar on all four edges, live EQ/WirePlumber round-trips, `hyprctl configerrors` |
| 10 Android games | ✅ watchdog/repair state machine (unit tests), units, CLI, web-app `--hidden`, ALAS env (Python 3.7 + av/mxnet fixes) and its GUI via the companion unit · ✅ SDK/AVD on this machine, emulator window rules (float, render unfocused), App Rules match the emulator (`StartupWMClass=Emulator`), reopening right after closing starts over · ✅ GPU via Vulkan only (guest ANGLE + Vulkan swapchain; host GLX crashed on NVIDIA), `android.gpu` software fallback · ✅ Waydroid backend (default): apply.sh step, filesystem-shutdown guards, adb key, props, window watch · ⏳ Waydroid on this machine: boot cycles, shutdown-guard check, ALAS soak, CPU cost · ⏳ chaos tests | `python3 -m unittest discover -s lib/tests`, companion unit start/stop, Azur Lane launched onto its App Rules workspace |
| 11 Review vs ML4W / end-4 / HyDE (2026-10-08) | ✅ A safety: reload/crash-safe shell lock, hyprlock as its own unit, shell crash fallback + keybind revive, per-file user config isolation, verify-before-write settings, ordered/atomic/reviewed updates with a Qt-rebuild check, Lua/theme injection fixes, Privacy & Security page, sleep as a choice, NVIDIA detection fixes · ✅ B polish: ScriptModel lists, overlays pinned to their screen, no double layer animations, contrast tokens, exit animations, geometry follows Hyprland · ✅ C features: one motion language (default/motion.json for Hyprland + shell; Speed direction fixed), performance mode (auto for fullscreen games), pre-blurred hyprlock wallpaper, colors from the wallpaper, workspace overview, screen corners, notification groups/timestamps, launcher calculator + clipboard pictures, frozen-screen capture + better OCR, update-in-progress guard, media player picker/tint, grow-from-pointer wallpaper transition, per-window mute · ⏳ needs you: permission enforcement after a relogin, one sleep test, the shell lock after a reload | `python3 -m unittest discover -s lib/tests`, offscreen renders of every Settings page, `Hyprland --verify-config`, live screenshots |

Not verifiable from inside this session (need your hands): PAM unlock in the shell lock,
Plymouth splash at boot, Limine menu at boot, scx_lavd vs BORE in a real game.
