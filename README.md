# HyprAzur

An Omarchy-style Hyprland desktop for CachyOS: CachyOS's speed, Hyprland's looks, Omarchy's ease of use.

- **Hyprland 0.56** with a modular Lua config, spring animations, blur and per-app rules
- **HyprAzur Shell** — a Quickshell (QML) desktop: bar, launcher & menu, notifications, OSD,
  a control center (quick toggles, volume/brightness, media, sound/network/Bluetooth/power views),
  calendar and weather panels, session menu, cheatsheet, a workspace overview with live window pictures,
  wallpaper, lock screen — with one calm motion language throughout (off or faster/slower with
  Desktop & Windows > Animations)
- **Colors from the wallpaper** (on by default) or any of the themes; rounded screen corners
- **Performance mode** for games: blur, shadows and animations go away while a game is fullscreen
- **Built for NVIDIA**: the right driver variables for your GPU, safe sleep handling, a redraw key for
  black screens, and a shell that recovers from crashes
- **22 themes** (Omarchy palettes) applied live everywhere with `hyprazur theme set <name>`
- **uwsm**-managed session, CachyOS kernel/scheduler/snapshots left in charge

See [PLAN.md](PLAN.md) for the design and decisions.

Current version: see [VERSION](VERSION); what changed in each one: [CHANGELOG.md](CHANGELOG.md).
Your installed version: `hyprazur --version`, or System Settings > About.

## Screenshots

![Desktop with the bar and a themed wallpaper](screenshots/desktop.png)

| | |
|---|---|
| ![Control center](screenshots/control-center.png) | ![App launcher](screenshots/launcher.png) |
| ![Workspace overview](screenshots/overview.png) | ![System Settings](screenshots/settings.png) |
| ![Lock screen](screenshots/lock.png) | ![Theme picker](screenshots/themes.png) |

## Requirements

- **CachyOS**: HyprAzur leaves CachyOS's kernel, schedulers, Snapper snapshots and Limine boot
  menu in charge
- **Hyprland 0.56** or newer (the config is Lua) and **Quickshell 0.3**
- An NVIDIA, AMD or Intel GPU; NVIDIA desktops get the most care (driver variables, safe sleep,
  a redraw key for black screens)

## Install

```sh
./install.sh --dev        # symlink to this repo (edit live); ./install.sh copies instead
./system/apply.sh         # once, with sudo: packages, sched-ext, power button, login theme, boot splash/menu, gaming (asks)
```

Then log out and pick **Hyprland (uwsm-managed)** in the login screen.

The backend (`core/`, Rust) is built by `install.sh` when Rust is installed. Without Rust it
downloads the build GitHub made from the same source, and only if there is none does it offer
to install Rust.

Packages: `packages/*.txt` (official repos) and `packages/aur.txt` (AUR); `system/apply.sh` installs
both (the AUR ones with paru or yay, after asking).

## Everyday keys

| Keys | Action |
|---|---|
| `SUPER + SPACE` | App launcher (`>cmd` runs a command, `2*(3+4)` calculates) |
| `SUPER + D` | Workspace overview: live windows; click to go, drag to move |
| `SUPER + ALT + SPACE` | HyprAzur menu: themes, wallpapers, clipboard, emoji, capture, toggles, update, power |
| `SUPER + K` | Every keybinding, searchable |
| `SUPER + RETURN` / `SUPER + SHIFT + B` / `SUPER + SHIFT + F` | Terminal / browser / files |
| `SUPER + W` | Close window |
| `SUPER + 1…0`, `SUPER + SHIFT + 1…0` | Go to / move window to workspace (1–5 main monitor, 6–10 right) |
| `SUPER + T` / `F` / `G` | Float / fullscreen / group (tabs) |
| `SUPER + S`, `` SUPER + ` `` | Scratchpad, drop-down terminal |
| `SUPER + C / V / X / A` | Copy / paste / cut / select all — also in terminals |
| `SUPER + CTRL + V` / `E` | Clipboard history (Delete forgets an entry) / emoji |
| `PRINT` (+`SHIFT`/`CTRL`/`ALT`) | Screenshot region, on a frozen screen (screen / window / record) |
| `SUPER + CTRL + PRINT` | Copy text from the screen (OCR) |
| `SUPER + SHIFT + G` | Performance mode (no blur, shadows, animations, gaps) |
| `SUPER + CTRL + G` | Switch the audio device (speakers, headset, microphone) |
| `SUPER + ALT + M` | Mute just the focused window |
| `SUPER + ESCAPE` | Session menu (lock, sleep, log out, restart, shut down; log out/restart/shut down ask for a second press) |
| `SUPER + CTRL + L` | Lock (`SUPER + CTRL + ALT + L` on the lock screen brings a crashed one back) |

## The island

System Settings > Bar > **Use** chooses what's at the top of the screen: **Modules** (the bar),
**Island** ([Skylight](island/README.md): music and lyrics, Claude Code, calls, alerts, a focus timer
and more) or **Both**. With both, what they have in common appears once: **Shown by** says whether
the island or the bar has now playing, the clock and the microphone.

Click the island to open it and scroll sideways for its other cards; right-click it for its settings
(System Settings > Island). It goes to the display you're using, or **Show it on** there keeps it on
one, several or every display. It asks before it connects to an AI tool; `hyprazur island disconnect`
undoes that. Lyrics are looked up on lrclib.net by title and artist, which its settings can turn off.

## The `hyprazur` command

```
hyprazur settings [page]                hyprazur settings get|set|reset|apply ...
hyprazur theme list | set <name>        hyprazur bg next | set <file>
hyprazur theme save|delete|colors|from-image|add-wallpaper|trust ...   (your own themes)
hyprazur toggle idle|nightlight|gaps|perf|mute-window
hyprazur capture region|screen|window|record|color|ocr
hyprazur power lock|suspend|logout|reboot|poweroff
hyprazur update                         hyprazur pkg search|install|remove ...
hyprazur term [-- cmd]                  hyprazur keys [--json]
hyprazur webapp list|add|remove|open    (websites as apps: Settings > Web Apps)
hyprazur hardware detect|plan|apply      (settings that suit this CPU/GPU)
```

## System Settings

**`SUPER + I`** (or the first entry in the HyprAzur menu, or `hyprazur settings [page]`) opens
System Settings: your account (picture, name, password), appearance and themes, desktop and windows,
the bar (any screen edge, drag-and-drop modules: weather, privacy, tray, media, updates, recording…),
displays and night light, app rules (always open an app on a workspace), sound (device names, hiding,
balance, card profiles, volume boost, equalizer), keyboard, mouse, shortcuts, lock screen and idle,
power (what each mode really does, every CPU scheduler explained), default apps, terminal and shell,
gaming (your Steam/Lutris/Battle.net library with per-game low latency and workspace, performance mode),
privacy & security (clipboard history, which programs may read the screen, recording consent,
notification images), software and updates, login and boot (password-attempt rules), and every Hyprland
option under Advanced.
Graphics & Hardware detects your CPU and GPUs and applies what suits them: the right video/GL
drivers for NVIDIA, AMD or Intel (and hybrid laptops), GPU video decoding in Chromium browsers
and web apps, a bigger shader cache, dedicated-GPU offload on laptops, and game launch options.
Hover the ⓘ next to a setting to see what it does.

- Your changes are saved in `~/.config/hyprazur/settings.json` (only what you changed; reset any row
  with its ↺ button). The backend (`core/`) turns them into files under `~/.local/state/hyprazur/settings/`
  and reloads only what changed. Scripts can do the same: `hyprazur settings set desktop.gaps.inner 8`.
- Your own config files below still load **after** Settings and win; Settings marks rows that one of
  them overrides. (Displays are the exception: once Settings manages them, `monitors.lua` isn't used.)
- Display changes ask "Keep these display settings?" and undo themselves after 20 s if you don't answer.
- Anything that needs your password (updates, packages, login/boot themes) opens a terminal for you —
  Settings never runs `sudo` in the background.

## Customizing by hand

Your files load **after** HyprAzur's defaults and System Settings, so they win and updates never overwrite them:

| File | For |
|---|---|
| `~/.config/hypr/{monitors,input,looknfeel,bindings,autostart}.lua` | Hyprland (use `az.bind(keys, "description", action)`; defaults are `az.def(id, …)` and can be rebound in Settings) |
| `~/.config/uwsm/env` | Session environment variables |
| `~/.config/hyprazur/settings.json` | Everything System Settings changes (`hyprazur settings get/set/reset`) |
| `~/.config/hyprazur/themes/<name>/colors.toml` | Your own theme (Omarchy `colors.toml` format) — or make one in Settings > Appearance > Create a theme |
| `~/.config/hyprazur/themed/*.tpl` | Override a theme template (e.g. `starship.toml.tpl`: your prompt, still in theme colors) |
| `~/.config/kitty/kitty.conf`, `~/.config/fish/` | Terminal and shell |
| `~/.config/starship.toml` | Your own prompt instead of HyprAzur's (no theme colors) |

`hyprazur update` updates your packages first (and offers to rebuild Qt plugins after a Qt upgrade),
then HyprAzur: it fetches the clone you installed from, shows what's new and asks before installing it
(and refuses if the source changed, until you confirm; `git config hyprazur.requireSigned true` in the
clone also requires every new commit to be signed by a key you trust, and builds the backend and the
island here instead of downloading them; the check needs a remote to pull from). A new HyprAzur is checked with `Hyprland --verify-config`, first with your config files and again
after updating the ones you haven't edited, and swapped in at once, never half-copied. If Hyprland
rejects it, the previous version comes back. The replaced version stays in `~/.local/share/hyprazur.prev`
until the next update.
That replaces only HyprAzur's own files in `~/.local/share/hyprazur/`. The config files above are
copied once. If HyprAzur later improves one you haven't touched, it's updated; if you've edited it,
it stays as you left it and the update tells you where to compare it with the new version. Web apps
live in `~/.local/share/hyprazur-webapps/`.

## Layout

```
bin/hyprazur     CLI            default/   HyprAzur-owned configs (Hyprland Lua, uwsm env, templates)
core/            backend (Rust): settings, themes, hardware   shell/     Quickshell desktop
config/          one-time user stubs   default/settings/schema.json: every setting System Settings knows
themes/          22 palettes    system/    sudo-level setup        packages/  package lists
```

## If something breaks

- Black screen after switching TTYs or waking (NVIDIA): press `SUPER + CTRL + ALT + R` — it works on the
  lock screen too and only forces a redraw. From another TTY: `hyprctl --instance 0 dispatch 'hl.dsp.force_renderer_reload()'`.
- The lock screen shows a blurred copy of your wallpaper made ahead of time (`hyprazur lock-background`,
  redone when the wallpaper or the lock settings change), so hyprlock never blurs live.
- Lock screen crashed ("lock screen died"): press `SUPER + CTRL + ALT + L`, or wait: hyprlock runs as
  `hyprazur-lock.service` and is started again by itself (the session stays locked). From another TTY:
  `systemctl --user restart hyprazur-lock`.
- A mistake in one of your `~/.config/hypr/*.lua` files is shown on screen and skips only that file.
  System Settings never writes a file Hyprland rejects (it checks with `Hyprland --verify-config` first).
- The power button shuts the computer down at once: run `system/apply.sh --only powerkey`, which leaves
  it to HyprAzur (System Settings > Power > Power button).
- Shell crashed: it restarts by itself; if it keeps crashing, hyprpaper puts the wallpaper back, a notice
  says so, and pressing any shell key (`SUPER + SPACE`) starts it again (wofi opens meanwhile).
  By hand: `systemctl --user restart hyprazur-shell` · logs: `journalctl --user -u hyprazur-shell`.
- After a Qt upgrade the shell may crash until Quickshell is rebuilt for it: `hyprazur update` checks
  (`qs --private-check-compat`) and tells you.
- The login screen still offers the plain **Hyprland** session as a fallback; a TTY login always works.
- After an update with a new NVIDIA driver or kernel, restart (a notice says so, and the session menu
  too): until then the kernel runs the old driver and every new program that uses the graphics card
  aborts. Restart and Shut down still work then (without the closing-apps screen); logging out asks
  first, since a new session can't start. The login screen draws without the GPU, so it always comes
  up, and after a new SDDM or Qt it's test-loaded and you're told if it no longer works.
  Check by hand: `hyprazur restart-needed`.
- Sleep on an NVIDIA desktop is off until you allow it (Lock Screen & Idle > Allow sleep, or
  `system/apply.sh --only sleep --sleep on`); if the screen stays black after waking, `SUPER + CTRL + ALT + R`.
- System changes: boot a Snapper snapshot from the Limine menu. Dotfiles: `git log` in this repo;
  files replaced at install are in `~/.local/state/hyprazur/backups/`.

## Credits

HyprAzur grew out of [Omarchy](https://github.com/basecamp/omarchy) by David Heinemeier Hansson:
its layered config, keybinding grammar, theme engine design and update flow, and all 22 themes
with their wallpapers, come from there. The wallpapers belong to their artists; see
[CREDITS.md](CREDITS.md) for what was taken, Omarchy's license, and the projects HyprAzur is built on.

## License

[MIT](LICENSE). The themes and wallpapers in `themes/` come from Omarchy and keep its MIT license
and their artists' rights; see [CREDITS.md](CREDITS.md).
