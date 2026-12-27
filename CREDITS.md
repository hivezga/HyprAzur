# Credits

HyprAzur stands on other people's work. This file says what came from where.

## Omarchy

[Omarchy](https://github.com/basecamp/omarchy) by David Heinemeier Hansson and contributors
is where HyprAzur started: the layered config (defaults HyprAzur owns, thin user files that
load last), the keybinding grammar and searchable cheatsheet, the one-menu-for-everything idea,
the theme engine's `colors.toml` + templates design, and the safe update-then-migrate flow
are all Omarchy's ideas, rebuilt here for CachyOS and a Quickshell desktop.

Taken directly from Omarchy (snapshot `81145eb`, v4.0.0.alpha):

- **All 22 themes in `themes/`**: each theme's `colors.toml` palette, its `preview.png`, and the
  per-theme `btop.theme` and `hyprland.lua` files (one of them, `kanagawa/hyprland.lua`, was changed here).
- **All 71 wallpapers in `themes/*/backgrounds/`**, unchanged.

Omarchy is released under the MIT License:

```
Copyright (c) David Heinemeier Hansson

Permission is hereby granted, free of charge, to any person obtaining
a copy of this software and associated documentation files (the
"Software"), to deal in the Software without restriction, including
without limitation the rights to use, copy, modify, merge, publish,
distribute, sublicense, and/or sell copies of the Software, and to
permit persons to whom the Software is furnished to do so, subject to
the following conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE
LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```

### Wallpapers and palettes

The wallpapers are the work of their respective artists and are redistributed here as Omarchy
ships them. Omarchy does not record who made each one, so they can't be credited individually
yet. **If you made one of these images** and want to be credited by name, or want it removed,
please [open an issue](https://github.com/hivezga/HyprAzur/issues) and it will be done.

Many palettes are Omarchy's versions of well-known color schemes, which belong to their own
projects: Catppuccin, Everforest, Flexoki, Gruvbox, Kanagawa, Nord, Rosé Pine, Tokyo Night and others.

## Skylight

The island in `island/` is [Skylight](https://github.com/COPPSARY/skylight) 0.8.9 by the Skylight
authors, changed to run on Hyprland. What differs is listed in [island/README.md](island/README.md).
It is released under the MIT License, kept in [island/LICENSE](island/LICENSE); its fonts have their
own licenses in `island/crates/skylight/assets/`. `island/crates/skylight/protocols/` has Hyprland's
focus-grab protocol by outfoxxed, with its license (BSD 3-Clause) in the file. The pictures of its Edgerunners, Spider-Man and
Hunter x Hunter themes belong to others and are not included: plain gradients made for HyprAzur
stand in for them. Lyrics come from [LRCLIB](https://lrclib.net).

## Built on

HyprAzur is a set of configs, scripts and a shell on top of these projects. Except for Skylight
(above), none of their code is included in this repository; they're installed from your distribution's packages.

- [Hyprland](https://hyprland.org) and the Hypr ecosystem (hyprlock, hypridle, hyprpaper,
  hyprsunset, hyprpicker, hyprpolkitagent, hyprqt6engine)
- [Quickshell](https://quickshell.org), which HyprAzur Shell is written for
- [CachyOS](https://cachyos.org) and its kernel, schedulers and gaming packages
- [uwsm](https://github.com/Vladimir-csp/uwsm), [Limine](https://limine-bootloader.org),
  [SDDM](https://github.com/sddm/sddm), [Plymouth](https://www.freedesktop.org/wiki/Software/Plymouth/),
  [kitty](https://sw.kovidgoyal.net/kitty/), [fish](https://fishshell.com),
  [Starship](https://starship.rs), [btop](https://github.com/aristocratos/btop),
  [MangoHud](https://github.com/flightlessmango/MangoHud)
- Weather and city search from [Open-Meteo](https://open-meteo.com); the automatic location
  comes from [ipinfo.io](https://ipinfo.io)

Everything else (the `hyprazur` command, the backend in `core/`, HyprAzur Shell in
`shell/`, the installer and the system setup) is HyprAzur's own, under the [MIT License](LICENSE).
