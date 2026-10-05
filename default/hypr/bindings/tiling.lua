-- Window & workspace management (SUPER = windows).

az.section("Windows")
az.def("win.close", "SUPER + W", "Close window", hl.dsp.window.close())
az.def("win.close-alt", "SUPER + Q", "Close window", hl.dsp.window.close())
az.def("win.toggle-split", "SUPER + J", "Toggle split direction", hl.dsp.layout("togglesplit"))
az.def("win.pseudo", "SUPER + P", "Pseudo-tile window", hl.dsp.window.pseudo())
az.def("win.float", "SUPER + T", "Toggle floating", hl.dsp.window.float({ action = "toggle" }))
az.def("win.fullscreen", "SUPER + F", "Fullscreen", hl.dsp.window.fullscreen({ mode = "fullscreen" }))
az.def("win.maximize", "SUPER + ALT + F", "Maximize (keep bar & gaps)", hl.dsp.window.fullscreen({ mode = "maximized" }))
az.def("win.pin", "SUPER + O", "Pin window (stay on every workspace)", hl.dsp.window.pin())

az.def("win.focus-left", "SUPER + LEFT", "Focus left", hl.dsp.focus({ direction = "l" }))
az.def("win.focus-right", "SUPER + RIGHT", "Focus right", hl.dsp.focus({ direction = "r" }))
az.def("win.focus-up", "SUPER + UP", "Focus up", hl.dsp.focus({ direction = "u" }))
az.def("win.focus-down", "SUPER + DOWN", "Focus down", hl.dsp.focus({ direction = "d" }))

az.def("win.swap-left", "SUPER + SHIFT + LEFT", "Swap window left", hl.dsp.window.swap({ direction = "l" }))
az.def("win.swap-right", "SUPER + SHIFT + RIGHT", "Swap window right", hl.dsp.window.swap({ direction = "r" }))
az.def("win.swap-up", "SUPER + SHIFT + UP", "Swap window up", hl.dsp.window.swap({ direction = "u" }))
az.def("win.swap-down", "SUPER + SHIFT + DOWN", "Swap window down", hl.dsp.window.swap({ direction = "d" }))

az.section("Workspaces")
-- Keycodes 10-19 are the number row (1..0) on every keyboard layout.
for ws = 1, 10 do
  local key = "code:" .. tostring(ws + 9)
  az.def("ws.goto." .. ws, "SUPER + " .. key, "Go to workspace " .. ws, hl.dsp.focus({ workspace = tostring(ws) }))
  az.def("ws.move." .. ws, "SUPER + SHIFT + " .. key, "Move window to workspace " .. ws, hl.dsp.window.move({ workspace = tostring(ws) }))
  az.def("ws.move-silent." .. ws, "SUPER + SHIFT + ALT + " .. key, "Move window silently to workspace " .. ws, hl.dsp.window.move({ workspace = tostring(ws), follow = false }))
end

az.def("ws.next", "SUPER + TAB", "Next workspace", hl.dsp.focus({ workspace = "e+1" }))
az.def("ws.prev", "SUPER + SHIFT + TAB", "Previous workspace", hl.dsp.focus({ workspace = "e-1" }))
az.def("ws.last", "SUPER + CTRL + TAB", "Last used workspace", hl.dsp.focus({ workspace = "previous" }))
az.def("ws.next-scroll", "SUPER + mouse_down", "Next workspace", hl.dsp.focus({ workspace = "e+1" }))
az.def("ws.prev-scroll", "SUPER + mouse_up", "Previous workspace", hl.dsp.focus({ workspace = "e-1" }))

az.def("mon.focus-next", "CTRL + ALT + TAB", "Focus next monitor", hl.dsp.focus({ monitor = "+1" }))
az.def("ws.to-monitor-left", "SUPER + SHIFT + ALT + LEFT", "Move workspace to left monitor", hl.dsp.workspace.move({ monitor = "l" }))
az.def("ws.to-monitor-right", "SUPER + SHIFT + ALT + RIGHT", "Move workspace to right monitor", hl.dsp.workspace.move({ monitor = "r" }))

az.section("Windows")
az.def("win.cycle", "ALT + TAB", "Cycle windows", hl.dsp.window.cycle_next())
az.def("win.cycle-back", "ALT + SHIFT + TAB", "Cycle windows backwards", hl.dsp.window.cycle_next({ next = false }))

az.section("Workspaces")
-- Scratchpad: a hidden workspace you can summon over anything.
az.def("scratch.toggle", "SUPER + S", "Toggle scratchpad", hl.dsp.workspace.toggle_special("scratchpad"))
az.def("scratch.send", "SUPER + ALT + S", "Send window to scratchpad", hl.dsp.window.move({ workspace = "special:scratchpad", follow = false }))

az.section("Windows")
-- Resize with - and = (keycodes 20/21).
az.def("win.shrink-width", "SUPER + code:20", "Shrink window width", hl.dsp.window.resize({ x = -100, y = 0, relative = true }), { repeating = true })
az.def("win.grow-width", "SUPER + code:21", "Grow window width", hl.dsp.window.resize({ x = 100, y = 0, relative = true }), { repeating = true })
az.def("win.shrink-height", "SUPER + SHIFT + code:20", "Shrink window height", hl.dsp.window.resize({ x = 0, y = -100, relative = true }), { repeating = true })
az.def("win.grow-height", "SUPER + SHIFT + code:21", "Grow window height", hl.dsp.window.resize({ x = 0, y = 100, relative = true }), { repeating = true })

az.def("win.mouse-move", "SUPER + mouse:272", "Move window with mouse", hl.dsp.window.drag(), { mouse = true })
az.def("win.mouse-resize", "SUPER + mouse:273", "Resize window with mouse", hl.dsp.window.resize(), { mouse = true })

az.section("Window groups")
-- Groups (tabbed windows).
az.def("group.toggle", "SUPER + G", "Toggle window group (tabs)", hl.dsp.group.toggle())
az.def("group.remove", "SUPER + ALT + G", "Remove window from group", hl.dsp.window.move({ out_of_group = true }))
az.def("group.into-left", "SUPER + ALT + LEFT", "Move window into group on the left", hl.dsp.window.move({ into_group = "l" }))
az.def("group.into-right", "SUPER + ALT + RIGHT", "Move window into group on the right", hl.dsp.window.move({ into_group = "r" }))
az.def("group.next", "SUPER + ALT + TAB", "Next tab in group", hl.dsp.group.next())
az.def("group.prev", "SUPER + ALT + SHIFT + TAB", "Previous tab in group", hl.dsp.group.prev())
