# The island

[Skylight](https://github.com/COPPSARY/skylight) 0.8.9 by the Skylight authors (MIT, see
[LICENSE](LICENSE)), ported to Hyprland and made part of HyprAzur's bar and settings. System Settings > Island turns it on,
or `hyprazur island on` (in the bar) and `hyprazur island only` (instead of it).

What it can do is in [docs/guide.md](docs/guide.md), [docs/ai-tools.md](docs/ai-tools.md),
[docs/calls.md](docs/calls.md) and [docs/plugins.md](docs/plugins.md). Those are Skylight's
own guides, so what they say about Windows, macOS, GNOME, installing, its themes and its settings
window doesn't apply.

## What is different here

| | Skylight on Linux | Here |
|---|---|---|
| Window | An X11 window through XWayland | A Wayland layer over the bar (`linux/window.rs`, `linux/wire.rs`) |
| Closed | A pill of its own | A module of the bar, without a body of its own and as high as the others. Where there is no bar, a pill |
| Opening | The pointer | A click, and a click elsewhere closes it (Hyprland's focus grab, `protocols/`), or the pointer |
| Monitor | The main one | The one you're using, or those you choose. On several it is still one island: it is used on one, and the others show the same picture (`Twin` in `linux/window.rs`) |
| Windows and fullscreen | A GNOME extension or a KWin script | Hyprland's own sockets (`linux/desk.rs`) |
| Glass | Blurred on GNOME only | Blurred by Hyprland (`default/hypr/layers.lua`); the screen is never read |
| Shortcuts | GNOME's or KDE's | Hyprland's, in System Settings > Shortcuts |
| Music, clock, microphone | Always, or a switch of its own | Here or in the bar, never both (`bar.shared.*`); its switches and System Settings change the same thing |
| Notifications | Beside the desktop's own | Instead of HyprAzur's popup, and quiet with do not disturb |
| Look | Its own themes, font and movement | The shell's colors, font, corners, clock format and animations. Its themes can't be chosen |
| Settings | A window and a menu | System Settings > Island (`linux/panel.rs` tells it about AI tools, Discord and plugins) |
| Starting and updating | Autostart entry, own updater | A systemd service; updated with HyprAzur, and the updater is removed |
| Three themes with film and game art | The art is included | Left out |

The Windows and macOS parts were left out.

## Where things are

- `crates/skylight/src/linux/`: everything that talks to the desktop. The rest is shared with Skylight.
- `crates/skylight-compose`: draws, in software. `crates/skylight-model`: the turning devices.
- `crates/skylight-hook`: what Claude Code and other tools call, and the `sky` command.
- Settings: `bar.island.*` in HyprAzur's own settings. `core/src/island.rs` writes them, the look of
  the shell and what the bar shows itself to `~/.config/Skylight/settings.txt`, which the island watches.
  Everything else in that file stays as it is. A line it doesn't understand makes it refuse the whole file:
  the test `what_hyprazur_writes_is_understood` checks what HyprAzur writes.
- Skylight's settings window and menu are still in the shared code, so newer versions stay easy to bring
  over, but nothing opens them.

`cargo test --workspace` runs the tests; `hyprazur island build` builds it and restarts it.
