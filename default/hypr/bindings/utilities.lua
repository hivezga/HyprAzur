-- Shell, menus, capture and toggles (SUPER + CTRL = panels & menus).
-- { shell = "name" } fires the HyprAzur Shell global shortcut "hyprazur:name".

az.bind("SUPER + SPACE", "App launcher", { shell = "launcher" })
az.bind("SUPER + ALT + SPACE", "HyprAzur menu", { shell = "menu" })
az.bind("SUPER + I", "System Settings", { shell = "settings" })
az.bind("SUPER + ESCAPE", "Power menu", { shell = "power" })
az.bind("XF86PowerOff", "Power menu", { shell = "power" }, { locked = true })
az.bind("SUPER + K", "Keybindings cheatsheet", { shell = "cheatsheet" })
az.bind("SUPER + SHIFT + SPACE", "Toggle bar", { shell = "bar" })
az.bind("SUPER + CTRL + SPACE", "Wallpaper picker", { shell = "wallpaper" })
az.bind("SUPER + SHIFT + CTRL + SPACE", "Theme picker", { shell = "theme" })
az.bind("SUPER + CTRL + E", "Emoji picker", { shell = "emoji" })
az.bind("SUPER + CTRL + V", "Clipboard history", { shell = "clipboard" })

az.bind("SUPER + CTRL + A", "Audio panel", { shell = "panel-audio" })
az.bind("SUPER + CTRL + B", "Bluetooth panel", { shell = "panel-bluetooth" })
az.bind("SUPER + CTRL + W", "Network panel", { shell = "panel-network" })
az.bind("SUPER + CTRL + P", "Power profiles panel", { shell = "panel-power" })
az.bind("SUPER + CTRL + D", "Calendar", { shell = "panel-calendar" })
az.bind("SUPER + CTRL + N", "Notification center", { shell = "notifications" })

az.bind("SUPER + comma", "Dismiss notification", { shell = "notification-dismiss" })
az.bind("SUPER + SHIFT + comma", "Dismiss all notifications", { shell = "notification-dismiss-all" })
az.bind("SUPER + CTRL + comma", "Toggle do-not-disturb", { shell = "dnd" })

az.bind("SUPER + CTRL + L", "Lock screen", "hyprazur lock")
-- NVIDIA can leave the screen black after a VT switch or wake. This works even
-- on the lock screen (locked = true) and only forces a redraw.
az.bind("SUPER + CTRL + ALT + R", "Redraw screens (black screen fix)", hl.dsp.force_renderer_reload(), { locked = true })
az.bind("SUPER + CTRL + I", "Toggle idle lock", "hyprazur toggle idle")
az.bind("SUPER + CTRL + U", "Toggle nightlight", "hyprazur toggle nightlight")
-- Per-window opacity toggle (forces the focused window fully opaque and back).
local opaque_windows = {}
az.bind("SUPER + BACKSPACE", "Toggle window transparency", function()
  local window = hl.get_active_window()
  if not window then
    return
  end
  local key = tostring(window.address)
  opaque_windows[key] = not opaque_windows[key]
  hl.dispatch(hl.dsp.window.set_prop({ prop = "opaque", value = opaque_windows[key] and "1" or "0" }))
end)
az.bind("SUPER + SHIFT + BACKSPACE", "Toggle workspace gaps", "hyprazur toggle gaps")

az.bind("PRINT", "Screenshot (region)", "hyprazur capture region")
az.bind("SHIFT + PRINT", "Screenshot (whole screen)", "hyprazur capture screen")
az.bind("CTRL + PRINT", "Screenshot (window)", "hyprazur capture window")
az.bind("ALT + PRINT", "Screen recording (start/stop)", "hyprazur capture record")
az.bind("SUPER + PRINT", "Color picker", "hyprazur capture color")
az.bind("SUPER + CTRL + PRINT", "Copy text from screen (OCR)", "hyprazur capture ocr")

az.bind("SUPER + CTRL + Z", "Zoom in", function()
  local zoom = hl.get_config("cursor.zoom_factor") or 1
  hl.config({ cursor = { zoom_factor = zoom + 1 } })
end)
az.bind("SUPER + CTRL + ALT + Z", "Reset zoom", function()
  hl.config({ cursor = { zoom_factor = 1 } })
end)
