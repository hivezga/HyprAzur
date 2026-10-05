# Reference documentation (local mirrors)

Read-only reference material for HyprAzur. Refresh with `./update-docs.sh`.

| Mirror | Upstream | Snapshot | Where to look |
|---|---|---|---|
| `hyprland-wiki/` | github.com/hyprwm/hyprland-wiki | ede823b 2026-10-03 | `content/`: configuring (Lua API), nvidia, hypr-ecosystem, useful-utilities |
| `cachyos-wiki/` | github.com/CachyOS/wiki | 1803ac4 2026-10-03 | `src/content/docs/`: English is the top-level dirs; 2-letter dirs are translations |
| `omarchy-source/` | github.com/basecamp/omarchy (v4.0.0.alpha) | 81145eb 2026-10-05 | `manual/` (the Omarchy Manual), `docs/` (internals), `config/` + `default/` (dotfiles), `themes/`, `bin/` |
| `quickshell-docs/` | github.com/quickshell-mirror/quickshell-docs | 0d1b442 2026-06-18 | `content/`: guides (introduction, QML primer, positioning) |
| `quickshell-source/` | github.com/quickshell-mirror/quickshell | **tag v0.3.1** (pinned to installed version) | `src/`: the API reference lives in the doc comments of each module (`src/wayland`, `src/services`, `src/io`). Repo package is 0.3.1 |

Do not edit files in these directories; they are overwritten on refresh.
