-- Window rules shared by every app. App-specific rules live in apps/*.lua.
-- https://wiki.hypr.land/Configuring/Basics/Window-Rules/

-- Apps asking to maximize themselves shouldn't override the tiling layout.
az.window(".*", { suppress_event = "maximize" })

-- Fix dragging glitches with invisible XWayland helper windows.
az.window({ class = "^$", title = "^$", xwayland = true, float = true, fullscreen = false, pin = false }, { no_focus = true })

-- Tag terminals once; other rules (scroll speed, transparency, clipboard) key off the tag.
az.window("(kitty|Alacritty|foot|com.mitchellh.ghostty|org.wezfurlong.wezterm|org.kde.konsole|org.gnome.Terminal|XTerm)", { tag = "+terminal" })

-- Gentle translucency for terminals so the blur shows through (System Settings > Desktop & Windows).
local opacity = (az.settings.desktop or {}).opacity or {}
az.window({ tag = "terminal" }, {
  opacity = string.format("%.2f %.2f", opacity.terminalActive or 0.96, opacity.terminalInactive or 0.92),
})

for _, file in ipairs({ "dialogs", "media", "system", "gaming" }) do
  require("default.hypr.apps." .. file)
end

-- The island's own settings: it draws its corners and outline itself.
az.window("hyprazur-island-settings", { float = true, center = true, border_size = 0, rounding = 0, no_shadow = true, no_blur = true })
