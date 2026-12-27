-- Shell, menus, capture and toggles (SUPER + CTRL = panels & menus).
-- { shell = "name" } fires the HyprAzur Shell global shortcut "hyprazur:name".
-- az.def(id, ...) ids are what System Settings > Shortcuts rebinds; keep them stable.

az.section("Menus & panels")
az.def("shell.launcher", "SUPER + SPACE", "App launcher", { shell = "launcher" })
az.def("shell.menu", "SUPER + ALT + SPACE", "HyprAzur menu", { shell = "menu" })
az.def("shell.settings", "SUPER + I", "System Settings", { shell = "settings" })
az.def("shell.power", "SUPER + ESCAPE", "Power menu", { shell = "power" })
az.def("sys.power-button", "XF86PowerOff", "Power menu", { shell = "power" }, { locked = true })
az.def("shell.cheatsheet", "SUPER + K", "Keybindings cheatsheet", { shell = "cheatsheet" })
az.def("shell.overview", "SUPER + D", "Workspace overview", { shell = "overview" })
az.def("shell.bar", "SUPER + SHIFT + SPACE", "Toggle bar", { shell = "bar" })
az.def("shell.wallpaper", "SUPER + CTRL + SPACE", "Wallpaper picker", { shell = "wallpaper" })
az.def("shell.theme", "SUPER + SHIFT + CTRL + SPACE", "Theme picker", { shell = "theme" })
az.def("shell.emoji", "SUPER + CTRL + E", "Emoji picker", { shell = "emoji" })
az.def("shell.clipboard", "SUPER + CTRL + V", "Clipboard history", { shell = "clipboard" })

az.def("panel.audio", "SUPER + CTRL + A", "Audio panel", { shell = "panel-audio" })
az.def("panel.audio-switch", "SUPER + CTRL + G", "Switch audio device (output / input)", { shell = "audio-switch" })
az.def("panel.bluetooth", "SUPER + CTRL + B", "Bluetooth panel", { shell = "panel-bluetooth" })
az.def("panel.network", "SUPER + CTRL + W", "Network panel", { shell = "panel-network" })
az.def("panel.power", "SUPER + CTRL + P", "Power profiles panel", { shell = "panel-power" })
az.def("panel.calendar", "SUPER + CTRL + D", "Calendar", { shell = "panel-calendar" })
az.def("panel.notifications", "SUPER + CTRL + N", "Notification center", { shell = "notifications" })

-- Only while the island is on (System Settings > Island), so apps keep these keys otherwise.
if az.settings.bar and (az.settings.bar.mode or "modules") ~= "modules" then
  az.section("Island")
  az.def("island.open", "CTRL + ALT + I", "Open or close the island", "hyprazur island open")
  az.def("island.next", "CTRL + ALT + M", "Island: show the next player", "hyprazur island next")
  az.def("island.play", "CTRL + ALT + P", "Island: play or pause", "hyprazur island play")
end

az.section("Notifications")
az.def("notif.dismiss", "SUPER + comma", "Dismiss notification", { shell = "notification-dismiss" })
az.def("notif.dismiss-all", "SUPER + SHIFT + comma", "Dismiss all notifications", { shell = "notification-dismiss-all" })
az.def("notif.dnd", "SUPER + CTRL + comma", "Toggle do-not-disturb", { shell = "dnd" })

az.section("System")
az.def("sys.lock", "SUPER + CTRL + L", "Lock screen", "hyprazur lock")
-- Works on the lock screen too: brings a crashed lock screen back (the session stays locked).
az.def("sys.relock", "SUPER + CTRL + ALT + L", "Lock screen (restart it if it crashed)", "hyprazur lock --now", { locked = true })
-- NVIDIA can leave the screen black after a VT switch or wake. This works even
-- on the lock screen (locked = true) and only forces a redraw.
az.def("sys.redraw", "SUPER + CTRL + ALT + R", "Redraw screens (black screen fix)", hl.dsp.force_renderer_reload(), { locked = true })
az.def("sys.idle", "SUPER + CTRL + I", "Toggle idle lock", "hyprazur toggle idle")
az.def("sys.nightlight", "SUPER + CTRL + U", "Toggle nightlight", "hyprazur toggle nightlight")
-- Per-window opacity toggle (forces the focused window fully opaque and back).
local opaque_windows = {}
az.def("win.opacity", "SUPER + BACKSPACE", "Toggle window transparency", function()
  local window = hl.get_active_window()
  if not window then
    return
  end
  local key = tostring(window.address)
  opaque_windows[key] = not opaque_windows[key]
  hl.dispatch(hl.dsp.window.set_prop({ prop = "opaque", value = opaque_windows[key] and "1" or "0" }))
end)
az.def("sys.gaps", "SUPER + SHIFT + BACKSPACE", "Toggle workspace gaps", "hyprazur toggle gaps")
-- No blur, shadows, animations, gaps or rounded corners (default/hypr/perf.lua). Games
-- that go fullscreen get the same automatically (System Settings > Gaming).
az.def("sys.perf", "SUPER + SHIFT + G", "Performance mode (more FPS)", function() az.perf_toggle() end)

az.section("Screenshots & recording")
az.def("cap.region", "PRINT", "Screenshot (region)", "hyprazur capture region")
az.def("cap.screen", "SHIFT + PRINT", "Screenshot (whole screen)", "hyprazur capture screen")
az.def("cap.window", "CTRL + PRINT", "Screenshot (window)", "hyprazur capture window")
az.def("cap.record", "ALT + PRINT", "Screen recording (start/stop)", "hyprazur capture record")
az.def("cap.color", "SUPER + PRINT", "Color picker", "hyprazur capture color")
az.def("cap.ocr", "SUPER + CTRL + PRINT", "Copy text from screen (OCR)", "hyprazur capture ocr")

az.section("System")
az.def("sys.zoom-in", "SUPER + CTRL + Z", "Zoom in", function()
  local zoom = hl.get_config("cursor.zoom_factor") or 1
  hl.config({ cursor = { zoom_factor = zoom + 1 } })
end)
az.def("sys.zoom-reset", "SUPER + CTRL + ALT + Z", "Reset zoom", function()
  hl.config({ cursor = { zoom_factor = 1 } })
end)
