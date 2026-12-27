# Changelog

What changed in each HyprAzur version. The newest is first. Versions follow
[Semantic Versioning](https://semver.org): while HyprAzur is 0.x, a minor version (0.2, 0.3)
can change how things work, and a patch version (0.1.1) only fixes things.

How to make a release: [docs/releasing.md](docs/releasing.md).

## [Unreleased]

### Added
- The island, a module in the middle of the bar that opens into cards (`island/`, built on
  [Skylight](https://github.com/COPPSARY/skylight)). Music with a live waveform and synced lyrics, usage, questions and permissions of
  Claude Code and other AI tools, calls, Bluetooth and power alerts, build results (`sky <command>`),
  a focus timer, a to-do list, memory, pets and plugins. It has the shell's
  colors, font, corners, clock format and animations, opens with a click and closes when you click
  elsewhere, like the panels of the bar; its clock opens the calendar and scrolling over a song skips
  it. Its settings are in System Settings > Island. It follows you between displays, where the other
  bars show their own clock and music meanwhile, or stays on those you choose: on several at once it
  shows the same, with alerts on each of them, and opens where you click it. It makes way for
  fullscreen apps. System Settings > Bar > Use
  chooses modules (the default), the island, or both (`hyprazur island off|only|on`), and builds or
  downloads it the first time. With both, now playing, the clock and the microphone are each shown
  by the island or by the bar, never twice; apps whose notifications you pick for the island don't
  pop up as well. If the island stops, the bar shows everything again. `CTRL + ALT + I` opens it,
  `CTRL + ALT + M` shows the next player and `CTRL + ALT + P` plays or pauses.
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
- The brightness keys and `hyprazur brightness` also change a laptop's own screen (with
  brightnessctl, a new package; before, only external monitors over DDC/CI).
- `hyprazur update`, `hyprazur pkg` and System Settings > Software use paru when it's installed,
  else yay. Before, a computer with only paru got no AUR updates and no rebuilds after a Qt upgrade.
- `system/apply.sh` installs the packages first, and goes on with a note when there is no Snapper
  config or no scheduler service instead of stopping halfway. New packages: brightnessctl,
  scx-tools, xdg-utils and zenity.
- `hyprazur settings apply` ends with an error when something couldn't be applied, so the installer
  and the migrations notice it.

### Fixed
- System tray: the menu of a hidden icon stays open, so its options and "Show in the bar" work
  (it used to close at once, leaving no way to bring a hidden icon back).
- System Settings > Displays: a display starts on the first workspace assigned to it (the
  start workspace used to be whatever an imported config said, with no way to change it).
- The power button does what System Settings > Power says instead of shutting the computer down at
  once. **Run `system/apply.sh --only powerkey` once** (it needs your password) to turn this on.
- A mistake in one of your own `~/.config/hypr/*.lua` files no longer blocks System Settings and
  updates: only errors a change adds count, not the ones that were there.
- Updating keeps the default apps you picked for pictures, video, music and folders (every update
  used to set them back), and installing works without xdg-utils.
- System Settings > Gaming > Direct scanout works: a line in `~/.config/hypr/looknfeel.lua` always
  turned it off. It's now off by default only with NVIDIA's driver, where some games flicker. If you
  have edited that file, remove its `direct_scanout` line yourself.
- Editing one of your themes keeps the colors and comments the theme editor doesn't know.
- With Alacritty, Ghostty, WezTerm, Konsole or GNOME Terminal as the default terminal, apps that need
  a terminal open in it, not in kitty.
- System Settings > Software describes packages, and finds the ones a Qt upgrade breaks, on
  computers that aren't in English.
- Fonts, accent color and MangoHud settings still apply after the folder HyprAzur runs from moved.
- System Settings > Shortcuts no longer shows a shortcut that was refused, and changing a setting
  during a game no longer shows performance mode as off.
- Notifications: a popup goes away when its app withdraws it (it stayed as an empty card), and one
  that is updated, such as a finished download, shows again.
- Escape closes the lock screen preview, and a password check that can't start no longer leaves the
  lock screen without an answer.
- Wi-Fi: a wrong password is asked for again; right-click a known network to forget it.
- System Settings: the opacity slider in App Rules can be dragged, "Add web app" and the theme editor's
  Save work as soon as you've typed, unapplied display changes survive changing something else, the
  list of games shows added folders at once, and holding + or − stops when you let go.
- The control center has a brightness slider for a laptop's own screen and shows where a paused song
  is, the Bluetooth panel searches after you turn Bluetooth on, and the workspace overview fits
  rotated displays.
- The lock command works again after the shell crashed while the screen was locked: a hyprlock left behind
  made later locks through it do nothing. A single crash no longer starts a second lock screen, and a
  screen unlocked with hyprlock isn't locked again when the shell comes back.
- The login screen shows the HyprAzur logo when you have no picture (it stayed empty), and that no
  longer sets off "The login screen's theme no longer loads" after an update.
- `system/apply.sh` skips the boot splash and boot menu steps on a computer without Plymouth or
  CachyOS's Limine setup instead of stopping there.
- The login screen lets you pick another user when there is more than one.
- `hyprazur hardware` and `hyprazur webapp` work without anything after them.

### Security
- Window titles, songs, device names and notifications are shown as plain text, so an image tag in one
  can't make the desktop load a picture from the web. In a notification's text only bold, italic,
  underline and web links still work, and icons from the web follow the same privacy setting as
  pictures.
- A theme's `colors.toml` can't add lines to the fish and kitty configs any more: line breaks and
  other control characters are refused, and only the window border colors may be more than one color.
  A theme with anything else than plain colors in its other keys no longer loads.
- With `git config hyprazur.requireSigned true`, the ready-made backend and island aren't downloaded
  any more (they aren't signed): they are built on your computer.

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
