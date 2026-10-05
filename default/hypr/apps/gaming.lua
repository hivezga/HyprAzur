-- Games and launchers.

-- Steam: main window tiles, everything else (friends, dialogs, updates) floats.
az.window({ class = "steam", title = "negative:^Steam$" }, { float = true })
az.window({ class = "steam", title = "^(Friends List)$" }, { size = az.pct(20, 60) })

-- Games (Proton/Wine/native): tagged "game" so the screen never idles while
-- fullscreen, and Hyprland knows the content type (VRR mode 3 keys off it).
az.window({ class = "^(steam_app_.*|gamescope|.*\\.exe)$" }, { tag = "+game" })
az.window({ tag = "game" }, { idle_inhibit = "fullscreen", content = "game" })

-- Competitive shooters: allow tearing for the lowest input latency.
-- The list is in System Settings > Gaming (window classes or regexes).
local immediate = (az.settings.gaming or {}).immediate
  or { "cs2", "steam_app_730", "steam_app_1172470", "steam_app_2357570", "overwatch", "r5apex.*", "VALORANT.*" }
if #immediate > 0 then
  az.window({ class = "^(" .. table.concat(immediate, "|") .. ")$" }, { immediate = true })
end

-- Let games that are tagged "immediate" tear (lowest latency) when fullscreen,
-- and scan out fullscreen games directly (skips compositing: less latency, more FPS).
hl.config({
  general = { allow_tearing = true },
  render = { direct_scanout = 2 },
})
