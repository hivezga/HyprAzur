-- Games and launchers.

-- Steam: main window tiles, everything else (friends, dialogs, updates) floats.
az.window({ class = "steam", title = "negative:^Steam$" }, { float = true })
az.window({ class = "steam", title = "^(Friends List)$" }, { size = az.pct(20, 60) })

-- Games (Proton/Wine/native): fullscreen-friendly, idle-inhibited, tearing allowed (see Phase 7).
az.window({ class = "^(steam_app_.*|gamescope|.*\\.exe)$" }, { tag = "+game" })
az.window({ tag = "game" }, { idle_inhibit = "fullscreen", content = "game", immediate = true })
