# Changelog

What changed in each HyprAzur version. The newest is first. Versions follow
[Semantic Versioning](https://semver.org): while HyprAzur is 0.x, a minor version (0.2, 0.3)
can change how things work, and a patch version (0.1.1) only fixes things.

How to make a release: [docs/releasing.md](docs/releasing.md).

## [Unreleased]

### Added
- Bar module "EAC kernel": shows whether the anti-cheat kernel is running (on computers with
  an EAC firmware boot entry) and, on click, asks before restarting into it for one boot.
  `hyprazur kernel status|eac` does the same from a terminal.
- Bar module "Bluetooth devices": the connected headsets, controllers and mice, each with its
  battery when the device reports one. Click for Bluetooth, right-click to switch audio. Added
  to existing bars next to the control center (System Settings > Bar removes it).
- Audio device switcher (`SUPER + CTRL + G`, also in the HyprAzur menu): pick the output or
  input from the keyboard; the one in use is marked.
- A sound device that is plugged in but couldn't be opened is listed as "Connected, but failed to
  start" in the sound panel, the audio switcher and System Settings > Sound, instead of missing.
- Alacritty follows the theme: its config imports HyprAzur's defaults and the theme's colors,
  and it reloads by itself when the theme changes.

### Changed
- `tests/check.sh` runs everything CI runs, in one command, before pushing. Scripts pass the
  current shellcheck (0.12) again.

### Fixed
- System tray: the menu of a hidden icon stays open, so its options and "Show in the bar" work
  (it used to close at once, leaving no way to bring a hidden icon back).
- System Settings > Displays: a display starts on the first workspace assigned to it (the
  start workspace used to be whatever an imported config said, with no way to change it).

## [0.1.0] - 2026-12-05

The first numbered version: everything built from 2026-10-05 up to today.

### Desktop
- Hyprland 0.56 with a modular Lua config: spring animations, blur, per-app rules, and one
  motion language shared with the shell.
- HyprAzur Shell (Quickshell): bar, launcher and menu, notifications, OSD, control center,
  calendar and weather panels, session menu, cheatsheet, workspace overview, wallpaper and
  lock screen.
- System Settings: 28 pages for every setting, checked with `Hyprland --verify-config` before
  anything is written, with a timed undo for display changes.
- 22 themes applied live, or colors taken from the wallpaper.
- Performance mode for fullscreen games, NVIDIA driver variables and safe sleep handling.
- Web apps, a theme editor, and login, boot splash and boot menu themes.

### Backend
- One Rust binary (`core/`) for settings, themes, hardware, web apps and system assets. It
  replaced the Python backend, and `install.sh` downloads it when Rust isn't installed.
- Files are replaced in one step (temporary file, flush, rename), including `/boot/limine.conf`.
- Settings apply in about 60 ms: the backend waits for Hyprland's reload event, not 2 s.

### Install and updates
- `install.sh` (copy or `--dev` link) and `hyprazur update` with review, migrations and
  rollback. `system/apply.sh` handles the sudo steps, including AUR packages via paru or yay.

### Quality
- Golden, scenario, migration and command tests, run in CI with clippy, shellcheck and Lua and
  fish syntax checks. Backend downloads are published only after CI passes.

[Unreleased]: https://github.com/hivezga/HyprAzur/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/hivezga/HyprAzur/releases/tag/v0.1.0
