# Changelog

What changed in each HyprAzur version. The newest is first. Versions follow
[Semantic Versioning](https://semver.org): while HyprAzur is 0.x, a minor version (0.2, 0.3)
can change how things work, and a patch version (0.1.1) only fixes things.

How to make a release: [docs/releasing.md](docs/releasing.md).

## [Unreleased]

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
