-- Window & workspace management (SUPER = windows).

az.bind("SUPER + W", "Close window", hl.dsp.window.close())
az.bind("SUPER + Q", "Close window", hl.dsp.window.close())
az.bind("SUPER + J", "Toggle split direction", hl.dsp.layout("togglesplit"))
az.bind("SUPER + P", "Pseudo-tile window", hl.dsp.window.pseudo())
az.bind("SUPER + T", "Toggle floating", hl.dsp.window.float({ action = "toggle" }))
az.bind("SUPER + F", "Fullscreen", hl.dsp.window.fullscreen({ mode = "fullscreen" }))
az.bind("SUPER + ALT + F", "Maximize (keep bar & gaps)", hl.dsp.window.fullscreen({ mode = "maximized" }))
az.bind("SUPER + O", "Pin window (stay on every workspace)", hl.dsp.window.pin())

az.bind("SUPER + LEFT", "Focus left", hl.dsp.focus({ direction = "l" }))
az.bind("SUPER + RIGHT", "Focus right", hl.dsp.focus({ direction = "r" }))
az.bind("SUPER + UP", "Focus up", hl.dsp.focus({ direction = "u" }))
az.bind("SUPER + DOWN", "Focus down", hl.dsp.focus({ direction = "d" }))

az.bind("SUPER + SHIFT + LEFT", "Swap window left", hl.dsp.window.swap({ direction = "l" }))
az.bind("SUPER + SHIFT + RIGHT", "Swap window right", hl.dsp.window.swap({ direction = "r" }))
az.bind("SUPER + SHIFT + UP", "Swap window up", hl.dsp.window.swap({ direction = "u" }))
az.bind("SUPER + SHIFT + DOWN", "Swap window down", hl.dsp.window.swap({ direction = "d" }))

-- Keycodes 10-19 are the number row (1..0) on every keyboard layout.
for ws = 1, 10 do
  local key = "code:" .. tostring(ws + 9)
  az.bind("SUPER + " .. key, "Go to workspace " .. ws, hl.dsp.focus({ workspace = tostring(ws) }))
  az.bind("SUPER + SHIFT + " .. key, "Move window to workspace " .. ws, hl.dsp.window.move({ workspace = tostring(ws) }))
  az.bind("SUPER + SHIFT + ALT + " .. key, "Move window silently to workspace " .. ws, hl.dsp.window.move({ workspace = tostring(ws), follow = false }))
end

az.bind("SUPER + TAB", "Next workspace", hl.dsp.focus({ workspace = "e+1" }))
az.bind("SUPER + SHIFT + TAB", "Previous workspace", hl.dsp.focus({ workspace = "e-1" }))
az.bind("SUPER + CTRL + TAB", "Last used workspace", hl.dsp.focus({ workspace = "previous" }))
az.bind("SUPER + mouse_down", "Next workspace", hl.dsp.focus({ workspace = "e+1" }))
az.bind("SUPER + mouse_up", "Previous workspace", hl.dsp.focus({ workspace = "e-1" }))

az.bind("CTRL + ALT + TAB", "Focus next monitor", hl.dsp.focus({ monitor = "+1" }))
az.bind("SUPER + SHIFT + ALT + LEFT", "Move workspace to left monitor", hl.dsp.workspace.move({ monitor = "l" }))
az.bind("SUPER + SHIFT + ALT + RIGHT", "Move workspace to right monitor", hl.dsp.workspace.move({ monitor = "r" }))

az.bind("ALT + TAB", "Cycle windows", hl.dsp.window.cycle_next())
az.bind("ALT + SHIFT + TAB", "Cycle windows backwards", hl.dsp.window.cycle_next({ next = false }))

-- Scratchpad: a hidden workspace you can summon over anything.
az.bind("SUPER + S", "Toggle scratchpad", hl.dsp.workspace.toggle_special("scratchpad"))
az.bind("SUPER + ALT + S", "Send window to scratchpad", hl.dsp.window.move({ workspace = "special:scratchpad", follow = false }))

-- Resize with - and = (keycodes 20/21).
az.bind("SUPER + code:20", "Shrink window width", hl.dsp.window.resize({ x = -100, y = 0, relative = true }), { repeating = true })
az.bind("SUPER + code:21", "Grow window width", hl.dsp.window.resize({ x = 100, y = 0, relative = true }), { repeating = true })
az.bind("SUPER + SHIFT + code:20", "Shrink window height", hl.dsp.window.resize({ x = 0, y = -100, relative = true }), { repeating = true })
az.bind("SUPER + SHIFT + code:21", "Grow window height", hl.dsp.window.resize({ x = 0, y = 100, relative = true }), { repeating = true })

az.bind("SUPER + mouse:272", "Move window with mouse", hl.dsp.window.drag(), { mouse = true })
az.bind("SUPER + mouse:273", "Resize window with mouse", hl.dsp.window.resize(), { mouse = true })

-- Groups (tabbed windows).
az.bind("SUPER + G", "Toggle window group (tabs)", hl.dsp.group.toggle())
az.bind("SUPER + ALT + G", "Remove window from group", hl.dsp.window.move({ out_of_group = true }))
az.bind("SUPER + ALT + LEFT", "Move window into group on the left", hl.dsp.window.move({ into_group = "l" }))
az.bind("SUPER + ALT + RIGHT", "Move window into group on the right", hl.dsp.window.move({ into_group = "r" }))
az.bind("SUPER + ALT + TAB", "Next tab in group", hl.dsp.group.next())
az.bind("SUPER + ALT + SHIFT + TAB", "Previous tab in group", hl.dsp.group.prev())
