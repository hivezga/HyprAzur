-- Games and launchers.

-- Steam: main window tiles, everything else (friends, dialogs, updates) floats.
az.window({ class = "steam", title = "negative:^Steam$" }, { float = true })
az.window({ class = "steam", title = "^(Friends List)$" }, { size = az.pct(20, 60) })

-- Games (Proton/Wine/native): tagged "game" so the screen never idles while
-- fullscreen, and Hyprland knows the content type (VRR mode 3 keys off it).
az.window({ class = "^(steam_app_.*|gamescope|.*\\.exe)$" }, { tag = "+game" })
az.window({ tag = "game" }, { idle_inhibit = "fullscreen", content = "game" })

-- Competitive shooters: allow tearing for the lowest input latency.
-- Add your own: az.window("^(steam_app_12345)$", { immediate = true }) in ~/.config/hypr/autostart.lua or bindings.lua.
az.window({ class = "^(cs2|steam_app_730|steam_app_1172470|steam_app_2357570|overwatch|r5apex.*|VALORANT.*)$" }, { immediate = true })

-- Let games that are tagged "immediate" tear (lowest latency) when fullscreen,
-- and scan out fullscreen games directly (skips compositing: less latency, more FPS).
hl.config({
  general = { allow_tearing = true },
  render = { direct_scanout = 2 },
})
